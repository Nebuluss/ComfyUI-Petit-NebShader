"""ComfyUI catalog, source lookup, temporal previews and HEVC export."""

from pathlib import Path
import tempfile, subprocess, uuid, time, json, math
from fractions import Fraction
import numpy as np
import av, torch, cv2
import folder_paths
import comfy.model_management as mm
from comfy.utils import ProgressBar
from comfy_api.latest import InputImpl
from . import catalog as cat
from . import studio
from . import probe, path_of

CAT = "Neb/Shader V3"


class Node:
    CATEGORY = CAT
    FUNCTION = "run"


class Gallery(Node):
    RETURN_TYPES = ("NEB_PRESET", "STRING")
    RETURN_NAMES = ("preset", "source")

    @classmethod
    def INPUT_TYPES(cls):
        return {
            "required": {
                "shader": (list(cat.TITLES),),
                "strength": (
                    "FLOAT",
                    {"min": 0.0, "max": 1.0, "default": 1.0, "step": 0.01},
                ),
                "blend": (["Mix", "Screen", "Multiply", "Add"],),
                "speed": (
                    "FLOAT",
                    {
                        "min": 0.0,
                        "max": 8.0,
                        "default": 1.0,
                        "step": 0.01,
                        "tooltip": "Animation clock multiplier. Feedback steps have their own rate.",
                    },
                ),
                "start_seconds": (
                    "FLOAT",
                    {"min": 0.0, "max": 3600.0, "default": 0.0, "step": 0.1},
                ),
                "simulation_steps": (
                    "INT",
                    {
                        "min": 1,
                        "max": 32,
                        "default": 4,
                        "tooltip": "Solver steps per output frame in reaction diffusion, grass, duct and tidal inlet.",
                    },
                ),
            }
        }

    def run(self, shader, strength, blend, speed, start_seconds, simulation_steps):
        kind, key = cat.TITLES[shader]
        code = (f"#define STYLE {key}\n" if kind == "style" else "") + "\n".join(
            "// " + p.name + "\n" + cat.read(p) for p in cat.paths(shader)
        )
        return (
            dict(
                name=shader,
                strength=strength,
                mode=blend,
                speed=speed,
                start=start_seconds,
                steps=simulation_steps,
            ),
            code,
        )


class Functions(Node):
    RETURN_TYPES = ("STRING", "STRING")
    RETURN_NAMES = ("source_with_dependencies", "signatures")

    @classmethod
    def INPUT_TYPES(cls):
        db = cat.lib()
        names = sorted({i.name for i in db.items if i.kind == "fn"})
        return {
            "required": {
                "function": (names,),
                "more": (
                    "STRING",
                    {
                        "default": "",
                        "tooltip": "Optional additional GLSL function names separated by commas.",
                    },
                ),
            }
        }

    def run(self, function, more):
        src = cat.context("", function + " " + more)
        return src, "\n".join(
            i.signature for i in cat.lib().by_name[function] if i.kind == "fn"
        )


def renderer(preset, w, h, fps, finish):
    try:
        from .gl_worker import Worker as Renderer
    except ImportError as e:
        raise RuntimeError(
            "Install glfw and PyOpenGL in the ComfyUI Python environment."
        ) from e
    return Renderer(
        **preset,
        w=w,
        h=h,
        fps=float(fps),
        finish=studio.check(finish) if finish.strip() else "",
    )


def mask_frame(mask, i, n, w, h):
    if mask is None:
        return
    if mask.ndim != 3 or len(mask) not in (1, n):
        raise ValueError(f"Expected 1 or {n} mask frames")
    if abs(mask.shape[2] * h / mask.shape[1] / w - 1) > 0.02:
        raise ValueError("Mask has a different aspect ratio")
    return cv2.resize(
        mask[i % len(mask)].detach().float().cpu().numpy(),
        (w, h),
        interpolation=cv2.INTER_LINEAR,
    ).clip(0, 1)


optional = {
    "mask": ("MASK",),
    "finish": (
        "STRING",
        {
            "forceInput": True,
            "tooltip": "Optional GLSL body from Editor, Validator or Generator. Applied after the selected pass.",
        },
    ),
}


class Preview(Node):
    RETURN_TYPES = ("IMAGE",)

    @classmethod
    def INPUT_TYPES(cls):
        return {
            "required": {
                "preset": ("NEB_PRESET",),
                "fps": ("FLOAT", {"default": 24.0, "min": 1.0, "max": 240.0}),
                "count": ("INT", {"default": 3, "min": 1, "max": 120}),
                "stride": ("INT", {"default": 6, "min": 1, "max": 60}),
                "width": ("INT", {"default": 640, "min": 128, "max": 1920, "step": 16}),
                "height": ("INT", {"default": 360, "min": 72, "max": 1080, "step": 2}),
            },
            "optional": {"images": ("IMAGE",), **optional},
        }

    def run(
        self,
        preset,
        fps,
        count,
        stride,
        width,
        height,
        images=None,
        mask=None,
        finish="",
    ):
        if images is None and cat.TITLES[preset["name"]][0] in ("style", "local"):
            raise ValueError("Connect IMAGE frames for a video operator")
        total = 1 + (count - 1) * stride
        if images is not None:
            n, h, w, _ = images.shape
            ratio = min(1.0, width / w, height / h)
            width, height = max(2, round(w * ratio)), max(2, round(h * ratio))
            total = min(total, n)
        else:
            n = total
        a = np.zeros((height, width, 3), np.uint16)
        bar = ProgressBar(total)
        results = []
        with renderer(preset, width, height, fps, finish) as engine:
            for i in range(total):
                mm.throw_exception_if_processing_interrupted()
                take = i % stride == 0
                if images is not None and (take or engine.kind == "local"):
                    v = images[i, :, :, :3].detach().float().cpu().numpy()
                    a = (
                        cv2.resize(
                            v, (width, height), interpolation=cv2.INTER_AREA
                        ).clip(0, 1)
                        * 65535
                        + 0.5
                    ).astype(np.uint16)
                if take or engine.kind in ("local", "multi"):
                    out = engine.frame(
                        a, mask_frame(mask, i, n, width, height), i, n, take
                    )
                    if take:
                        results.append(out)
                bar.update(1)
        return (torch.from_numpy(np.stack(results)).float() / 65535.0,)


class Export(Node):
    OUTPUT_NODE = True
    RETURN_TYPES = ("VIDEO", "STRING")
    RETURN_NAMES = ("video", "report")

    @classmethod
    def INPUT_TYPES(cls):
        return {
            "required": {
                "preset": ("NEB_PRESET",),
                "video": ("VIDEO",),
                "cq": ("INT", {"min": 1, "max": 40, "default": 18}),
                "filename_prefix": ("STRING", {"default": "NebShader/V3"}),
            },
            "optional": optional,
        }

    def run(self, preset, video, cq, filename_prefix, mask=None, finish=""):
        src = path_of(video)
        v, t, audio = probe(src)
        w, h = v["width"], v["height"]
        if (
            w % 2
            or h % 2
            or v.get("sample_aspect_ratio", "1:1") not in ("1:1", "0:1")
            or any(d.get("rotation") for d in v.get("side_data_list", []))
        ):
            raise ValueError("Use even dimensions, square pixels, no rotation")
        if v.get("color_transfer") in ("smpte2084", "arib-std-b67"):
            raise ValueError("SDR only")
        fps = Fraction(v["avg_frame_rate"])
        if fps <= 0 or np.max(abs(t - np.arange(len(t)) / float(fps))) > 0.0011:
            raise ValueError("Expected constant rate video starting at zero")
        folder, base, num, sub, _ = folder_paths.get_save_image_path(
            filename_prefix, folder_paths.get_output_directory(), w, h
        )
        dest = Path(folder) / f"{base}_{num:05}_{uuid.uuid4().hex[:6]}.mp4"
        tmp = dest.with_suffix(".partial.mp4")
        cmd = [
            "ffmpeg",
            "-nostdin",
            "-v",
            "error",
            "-xerror",
            "-f",
            "rawvideo",
            "-pix_fmt",
            "rgb48le",
            "-s",
            f"{w}x{h}",
            "-framerate",
            str(fps),
            "-i",
            "pipe:0",
            "-i",
            src,
            "-map",
            "0:v:0",
            "-map",
            "1:a?",
            "-c:a",
            "copy",
            "-vf",
            "scale=out_color_matrix=bt709:out_range=tv,format=p010le",
            "-c:v",
            "hevc_nvenc",
            "-profile:v",
            "main10",
            "-preset",
            "p4",
            "-cq",
            str(cq),
            "-b:v",
            "0",
            "-tag:v",
            "hvc1",
            "-colorspace",
            "bt709",
            "-color_range",
            "tv",
            "-fps_mode",
            "passthrough",
            "-n",
            str(tmp),
        ]
        n = len(t)
        bar = ProgressBar(n)
        start = time.perf_counter()
        try:
            with (
                av.open(src) as clip,
                renderer(preset, w, h, fps, finish) as engine,
                tempfile.TemporaryFile() as log,
            ):
                with subprocess.Popen(cmd, stdin=subprocess.PIPE, stderr=log) as proc:
                    try:
                        for i, frame in enumerate(clip.decode(video=0)):
                            mm.throw_exception_if_processing_interrupted()
                            rgb = frame.to_ndarray(format="rgb48le")
                            out = engine.frame(rgb, mask_frame(mask, i, n, w, h), i, n)
                            proc.stdin.write(memoryview(out).cast("B"))
                            bar.update(1)
                        proc.stdin.close()
                        proc.wait(timeout=90)
                    except (BrokenPipeError, OSError) as exc:
                        proc.kill()
                        log.seek(0)
                        raise RuntimeError(
                            log.read(2000).decode(errors="replace") or str(exc)
                        ) from exc
                    finally:
                        if proc.poll() is None:
                            proc.kill()
                    if proc.returncode:
                        log.seek(0)
                        raise RuntimeError(log.read(2000).decode(errors="replace"))
                report = f"{preset['name']} • {engine.gpu} • {w}×{h} • {n} frames • {fps} fps • {time.perf_counter() - start:.2f} s"
            info, ts, tracks = probe(tmp)
            if (
                info["pix_fmt"] != "yuv420p10le"
                or (info["width"], info["height"]) != (w, h)
                or len(ts) != n
                or np.max(abs(ts - t)) > 0.0011
                or audio != tracks
            ):
                raise ValueError(
                    "Video timing, dimensions, bit depth or audio mismatch"
                )
            tmp.rename(dest)
        finally:
            tmp.unlink(missing_ok=True)
        return {
            "ui": {
                "images": [{"filename": dest.name, "subfolder": sub, "type": "output"}],
                "text": [report],
            },
            "result": (InputImpl.VideoFromFile(str(dest)), str(dest) + " | " + report),
        }


class Tune(Node):
    RETURN_TYPES = ("NEB_PRESET", "STRING")
    RETURN_NAMES = ("preset", "settings")

    @classmethod
    def INPUT_TYPES(cls):
        return {
            "required": {
                "preset": ("NEB_PRESET",),
                "instruction": ("STRING", {"multiline": True, "default": ""}),
                "overrides": ("STRING", {"default": "{}", "multiline": True}),
            },
            "optional": {"llm": ("NEB_LLM",)},
        }

    def run(self, preset, instruction, overrides, llm=None):
        title = preset["name"]
        defaults = cat.controls(title)
        current = {**defaults, **preset.get("knobs", {})}
        changes = {}
        if instruction.strip():
            if not llm:
                raise ValueError("Connect Local LLM or use JSON overrides only.")
            system = "Change numeric shader controls. Reply with ONLY one JSON object. Use only keys from the provided settings. Output only changed keys with plain numeric values. Brightness, contrast and saturation range 0 to 3. Other values stay within 0.1 to 3 times original. Never emit GLSL."
            prompt = (
                title
                + "\nSettings: "
                + json.dumps(current)
                + "\nRequest: "
                + instruction[:2000]
            )
            with studio.session(llm) as api:
                if len(api) == 4:
                    reply = studio.local_llm.chat(
                        api, system, prompt, [], 42, tuning=True
                    )
                else:
                    reply = studio.ask_remote(api, prompt, system=system)
            changes = json.loads(reply[reply.index("{") : reply.rindex("}") + 1])
        manual = json.loads(overrides or "{}")
        if not isinstance(manual, dict) or not isinstance(changes, dict):
            raise ValueError("Expected a JSON object")
        for key, value in {**changes, **manual}.items():
            if (
                key not in defaults
                or type(value) not in (int, float)
                or not math.isfinite(value)
            ):
                raise ValueError(
                    f"Unknown control or non-numeric value: {key}. Valid keys: {', '.join(defaults)}"
                )
            base = defaults[key]
            lo, hi = (
                (0, 3)
                if key.islower()
                else sorted((base * 0.1, base * 3))
                if base
                else (-1, 1)
            )
            current[key] = max(lo, min(hi, float(value)))
        return ({**preset, "knobs": current}, json.dumps(current, indent=2))


class Sources(Node):
    RETURN_TYPES = ("STRING", "STRING")
    RETURN_NAMES = ("source", "linked_source")

    @classmethod
    def INPUT_TYPES(cls):
        return {
            "required": {
                "file": (sorted(json.loads(cat.read(cat.SRC / "manifest.json"))),)
            }
        }

    def run(self, file):
        if file not in self.INPUT_TYPES()["required"]["file"][0]:
            raise ValueError("Unknown source")
        src = cat.read(cat.ROOT / file)
        return src, cat.gt.bundle_source(cat.lib(), src) if file.startswith(
            "sources/templates/"
        ) else src


NODES = {
    "NebV3Gallery": Gallery,
    "NebV3Functions": Functions,
    "NebV3Preview": Preview,
    "NebV3Export": Export,
    "NebV3Tune": Tune,
    "NebV3Sources": Sources,
}

