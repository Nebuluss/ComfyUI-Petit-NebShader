"""Separate desktop GL from other ComfyUI backends. Exchange one frame in mapped memory."""

import json, mmap, os, sys, subprocess, tempfile
from pathlib import Path
import numpy as np


def planes(buf, w, h):
    return (
        np.ndarray((h, w, 3), np.uint16, buffer=buf),
        np.ndarray((h, w), np.float32, buffer=buf, offset=w * h * 6),
    )


class Worker:
    def __init__(self, **opts):
        self.opts = opts
        self.kind = opts["name"].split(" / ")[0].lower()
        if self.kind == "multipass":
            self.kind = "multi"

    def __enter__(self):
        self.tmp = tempfile.TemporaryDirectory()
        path = Path(self.tmp.name) / "frame"
        w, h = self.opts["w"], self.opts["h"]
        self.log = tempfile.TemporaryFile()
        self.proc = self.buf = None
        try:
            with path.open("w+b") as f:
                f.truncate(w * h * 10)
                self.buf = mmap.mmap(f.fileno(), 0)
            self.rgb, self.mask = planes(self.buf, w, h)
            env = os.environ.copy()
            env.pop("PYOPENGL_PLATFORM", None)
            env["PYTHONIOENCODING"] = "utf-8"
            self.proc = subprocess.Popen(
                [sys.executable, "-u", str(Path(__file__).resolve()), str(path)],
                stdin=subprocess.PIPE,
                stdout=subprocess.PIPE,
                stderr=self.log,
                env=env,
                creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0),
            )
            self.gpu = self.exchange(self.opts)
            return self
        except BaseException:
            self.__exit__()
            raise

    def exchange(self, msg):
        try:
            self.proc.stdin.write(json.dumps(msg).encode() + b"\n")
            self.proc.stdin.flush()
            line = self.proc.stdout.readline()
            if line:
                return line.decode().strip()
        except BrokenPipeError:
            pass
        self.log.seek(0)
        raise RuntimeError(
            "GL worker stopped. Check glfw, PyOpenGL and desktop GL 4.5.\n"
            + self.log.read(5000).decode(errors="replace")
        )

    def frame(self, rgb, mask, index, total, download=True):
        self.rgb[:] = rgb
        if mask is not None:
            self.mask[:] = mask
        self.exchange([index, total, download, mask is not None])
        if download:
            return self.rgb.copy()

    def __exit__(self, *args):
        if self.proc:
            self.proc.stdin.close()
            try:
                self.proc.wait(timeout=5)
            except subprocess.TimeoutExpired:
                self.proc.kill()
                self.proc.wait()
            self.proc.stdout.close()
        self.log.close()
        self.rgb = self.mask = None
        if self.buf:
            self.buf.close()
        self.tmp.cleanup()


if __name__ == "__main__":
    sys.path.insert(0, str(Path(__file__).resolve().parent))
    from renderer import Renderer

    opts = json.loads(sys.stdin.readline())
    with (
        open(sys.argv[1], "r+b") as file,
        mmap.mmap(file.fileno(), 0) as buf,
        Renderer(**opts) as engine,
    ):
        rgb, mask = planes(buf, opts["w"], opts["h"])
        print(engine.gpu, flush=True)
        for line in sys.stdin:
            index, total, get, masked = json.loads(line)
            out = engine.frame(rgb, mask if masked else None, index, total, get)
            if get:
                rgb[:] = out
            print("ok", flush=True)
