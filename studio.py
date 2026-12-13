from pathlib import Path
import base64, json, os, re, subprocess, tempfile, time, urllib.request, urllib.error, socket
import contextlib, hashlib
import cv2, numpy as np, torch
import comfy.model_management as mm
from . import local_llm

ROOT = Path(__file__).parent
LIB = ROOT / "library"
CAT = "Neb/Shader V2"
STRING = ("STRING", {"forceInput": True})
TEXT = ("STRING", {"multiline": True, "default": ""})
AMOUNT = ("FLOAT", {"min": 0.0, "max": 1.0, "step": 0.01, "default": 1.0})
LOCAL = "http://127.0.0.1:9932"
SYSTEM = """You are a GLSL shader engineer for video grading. Return ONLY the body of a GLSL 450 function returning vec3 linear range 0..1. No markdown, signature, function declarations, uniforms, loops, macros or comments. End with return vec3expression;.
Available inputs: vec3 src (current RGB), vec2 uv (normalized top left origin), vec2 size in pixels, float t in seconds, float mask (coverage). Available functions: vec3 sampleAt(vec2 uv) samples original frame; float maskAt(vec2 uv); float noise2(vec2 uv) 0..1; float luma(vec3 c). Built-in GLSL math only. The host applies mask and strength after the function. Do not mix with mask yourself. NEVER select by color or hardcode the position of a subject. SAM already isolates the moving subject. Apply effect across all pixels. Avoid reserved names, reversed smoothstep, division by zero. No references to functions in snippets unless expanded inline. Keep under 35 lines. Use stable spatial noise. Write a visible effect, preserve detail."""


def check(body):
    body = re.sub(r"/\*.*?\*/|//[^\n]*", "", body, flags=re.S).strip()
    if not body or len(body) > 9000 or not re.search(r"\breturn\b", body):
        raise ValueError("Expected GLSL body ending with return vec3(...);")
    if re.search(
        r"[^\x20-\x7e\n\r\t]|[#{}\\\[\]]|\b(?:while|do|for|discard|layout|uniform|buffer|shared|atomic\w*|gl_\w*|image\w*|sampler\w*|texture\w*|HOOKED\w*|barrier|void|struct|subroutine|neb\w*)\b",
        body,
    ):
        raise ValueError(
            "Use simple GLSL statements only. No directives, blocks, loops, textures or arrays."
        )
    return body


def compose(layers, fps):
    count = sum(m is not None for b, a, m in layers)
    if not 1 <= len(layers) <= 8:
        raise ValueError("Use 1 to 8 shader layers")
    scale = "0.5" if count else "1.0"
    code = """//!HOOK MAIN
//!BIND HOOKED
//!DESC Neb Shader V2
float luma(vec3 c){return dot(c,vec3(.2126,.7152,.0722));}
float nebHash(vec2 p){vec3 q=fract(vec3(p.xyx)*.1031);q+=dot(q,q.yzx+33.33);return fract((q.x+q.y)*q.z);}
float noise2(vec2 p){vec2 i=floor(p),f=fract(p);f=f*f*(3.-2.*f);return mix(mix(nebHash(i),nebHash(i+vec2(1,0)),f.x),mix(nebHash(i+vec2(0,1)),nebHash(i+1.),f.x),f.y);}
vec3 sampleAt(vec2 p){vec2 a=vec2(SCALE,1.);vec2 d=.5/HOOKED_size;return HOOKED_tex(clamp(p*a,d,a-d)).rgb;}
""".replace("SCALE", scale)
    calls = ""
    slot = 0
    for i, (body, strength, m) in enumerate(layers):
        sample = "1.0"
        if m is not None:
            sample = f"clamp(HOOKED_tex(vec2(.5,.0)+(vec2(0.,{slot}.)+clamp(p,vec2(.0001),vec2(.9999)))*vec2(.5,1./{count}.)).r,0.,1.)"
            slot += 1
        body = re.sub(r"\bmaskAt\b", f"nebMask{i}", check(body))
        code += f"float nebMask{i}(vec2 p){{return {sample};}}\nvec3 nebFx{i}(vec3 src,vec2 uv,vec2 size,float t,float mask){{\n{body}\n}}\n"
        calls += f"{{ float m=nebMask{i}(uv); if(m>0.) c=mix(c,clamp(nebFx{i}(c,uv,size,t,m),0.,1.),m*{float(strength):.7f}); }}\n"
    return (
        code
        + f"""vec4 hook(){{
    vec2 p=HOOKED_pos;
    if(p.x>={scale})return vec4(0.,0.,0.,1.);
    vec2 size=HOOKED_size*vec2({scale},1.),uv=p/vec2({scale},1.);
    float t=float(frame-1)/{float(fps):.8f};
    vec3 c=HOOKED_tex(p).rgb;
    {calls}
    return vec4(c,1.);
}}"""
    )


def run_gpu(code, raw=None, w=128, h=72):
    with tempfile.TemporaryDirectory() as d:
        (Path(d) / "edit.glsl").write_text(code, encoding="utf-8")
        cmd = [
            "ffmpeg",
            "-nostdin",
            "-v",
            "error",
            "-xerror",
            "-init_hw_device",
            "vulkan=vk:0,disable_multiplane=1",
            "-filter_hw_device",
            "vk",
            "-f",
            "rawvideo",
            "-s",
            f"{w}x{h}",
            "-pix_fmt",
            "rgb24",
            "-i",
            "pipe:0",
            "-vf",
            "format=rgba,hwupload,libplacebo=format=rgba:custom_shader_path=edit.glsl,hwdownload,format=rgba,format=rgb24",
            "-f",
            "rawvideo",
            "pipe:1",
        ]
        r = subprocess.run(
            cmd, cwd=d, input=raw or bytes(w * h * 3), capture_output=True, timeout=40
        )
        if (
            r.returncode
            or r.stderr
            or len(r.stdout) != (len(raw) if raw else w * h * 3)
        ):
            msg = r.stderr.decode(errors="replace")
            errors = [l for l in msg.splitlines() if "error:" in l.lower()]
            raise ValueError("GLSL/Vulkan: " + ("\n".join(errors)[:1800] or msg[:1800]))
        return r.stdout


def validate(body):
    body = check(body)
    run_gpu(compose([(body, 1.0, True)], 24))
    return body


class Node:
    CATEGORY = CAT
    FUNCTION = "run"


class Connect(Node):
    RETURN_TYPES = ("NEB_LLM",)

    @classmethod
    def INPUT_TYPES(cls):
        return {
            "required": {
                "provider": (["Qwen local", "Compatible API (env)"],),
                "auto_start": ("BOOLEAN", {"default": True}),
                "release_after": ("BOOLEAN", {"default": True}),
            }
        }

    def run(self, provider, auto_start, release_after):
        return ((provider, auto_start, release_after),)


@contextlib.contextmanager
def session(config):
    if config[0] == "local":
        yield config[1], config[2], "", config[3]
        return
    provider, auto, release = config
    if provider != "Qwen local":
        url = os.environ.get("NEB_API_URL", "")
        model = os.environ.get("NEB_API_MODEL", "")
        if not url.startswith("https://") or not model:
            raise ValueError(
                "Set NEB_API_URL (https://.../v1), NEB_API_MODEL and NEB_API_KEY before starting ComfyUI."
            )
        yield url.rstrip("/"), model, os.environ.get("NEB_API_KEY", "")
        return
    proc = None
    try:
        try:
            with socket.create_connection(("127.0.0.1", 9932), timeout=1):
                pass
        except OSError:
            if not auto:
                raise ValueError("Start Qwen on 127.0.0.1:9932")
            root = Path(os.environ.get("NEB_QWEN_DIR", r"D:\Qwen4-35B-A3B"))
            mm.unload_all_models()
            mm.soft_empty_cache()
            args = [
                root / "runtime/llama-server.exe",
                "--model",
                root / "models/UD-Q4_K_XL/Qwen4-35B-A3B-UD-Q4_K_XL-00001-of-00002.gguf",
                "--mmproj",
                root / "models/mmproj-BF16.gguf",
                "--alias",
                "qwen4-35b-a3b",
                "--host",
                "127.0.0.1",
                "--port",
                "9932",
                "--ctx-size",
                "32768",
                "--parallel",
                "1",
                "--n-gpu-layers",
                "99",
                "--flash-attn",
                "on",
                "--jinja",
                "--load-mode",
                "mmap",
                "--lazy-mode",
                "on",
                "--override-tensor",
                "per_layer_token_embd=CPU",
            ]
            with open(Path(tempfile.gettempdir()) / "neb_qwen.log", "wb") as log:
                proc = subprocess.Popen(
                    args,
                    cwd=root,
                    creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0),
                    stdout=log,
                    stderr=log,
                )
        deadline = time.monotonic() + 300
        while time.monotonic() < deadline:
            mm.throw_exception_if_processing_interrupted()
            if proc and proc.poll() is not None:
                raise RuntimeError("Qwen failed. See %TEMP%/neb_qwen.log")
            try:
                with urllib.request.urlopen(LOCAL + "/v1/models", timeout=3) as r:
                    model = json.load(r)["data"][0]["id"]
                with urllib.request.urlopen(LOCAL + "/health", timeout=3) as r:
                    json.load(r)
                break
            except (OSError, ValueError, KeyError, IndexError):
                time.sleep(1)
        else:
            raise TimeoutError("Qwen not ready after 300 s")
        yield LOCAL + "/v1", model, ""
    finally:
        if proc and release and proc.poll() is None:
            proc.terminate()
            proc.wait(timeout=20)


def ask_remote(api, prompt, images=(), seed=0):
    url, model, key = api
    content = [{"type": "text", "text": prompt}] + [
        {"type": "image_url", "image_url": {"url": "data:image/png;base64," + im}}
        for im in images
    ]
    payload = dict(
        model=model,
        messages=[
            {"role": "system", "content": SYSTEM},
            {"role": "user", "content": content},
        ],
        max_tokens=1800,
        temperature=0.35,
    )
    if url.startswith(LOCAL + "/"):
        payload.update(seed=seed, chat_template_kwargs={"enable_thinking": False})
    req = urllib.request.Request(
        url + "/chat/completions",
        data=json.dumps(payload).encode(),
        headers={
            "Content-Type": "application/json",
            **({"Authorization": "Bearer " + key} if key else {}),
        },
    )
    try:
        with urllib.request.urlopen(req, timeout=300) as r:
            msg = json.load(r)["choices"][0]["message"]["content"] or ""
    except urllib.error.HTTPError as e:
        raise RuntimeError(
            str(e.code) + " " + e.read(500).decode(errors="replace")
        ) from None
    return msg


def ask(api, prompt, images=(), seed=0):
    msg = (
        local_llm.chat(api, SYSTEM, prompt, images, seed)
        if len(api) == 4
        else ask_remote(api, prompt, images, seed)
    )
    msg = re.sub(r"<think>.*?</think>", "", msg, flags=re.S).strip()
    fence = re.search(r"\x60{3}[^\n]*\n(.*?)\x60{3}", msg, re.S)
    if fence:
        msg = fence.group(1).strip()
    msg = re.sub(
        r"^\s*vec3\s+\w+\s*\([^{}]*\)\s*\{([^{}]*)\}\s*$", r"\1", msg, flags=re.S
    )
    # Small models sometimes redeclare parameters inside the function body.
    # Convert only exact, type-matched declarations into assignments.
    for dtype, names in (("vec2", "uv|size"), ("vec3", "src"), ("float", "mask|t")):
        msg = re.sub(rf"\b{dtype}\s+({names})\s*=(?!=)", r"\1 =", msg)
    return msg.strip()


def references(prompt):
    terms = set(re.findall(r"[a-z]{4,}", prompt.lower()))
    for pat, extra in [
        ("métal|miroir|reflet", "shading reflection fresnel"),
        ("eau|liquide", "water noise"),
        ("couleur|teinte", "color"),
        ("néon|lumière", "glow post"),
        ("bruit|fumée", "noise"),
    ]:
        if re.search(pat, prompt.lower()):
            terms.update(extra.split())
    hits = []
    for f in (ROOT / "reference").glob("*.glsl"):
        for snippet in f.read_text(encoding="utf-8").split("\n\n"):
            if len(snippet) > 1300 or "return " not in snippet:
                continue
            score = sum(1 for t in terms if t in snippet.lower()) + 2 * (
                f.stem in terms
            )
            if score:
                hits.append((score, f.name, snippet))
    return "\n".join(
        f"// {name}\n{part}" for _, name, part in sorted(hits, reverse=True)[:4]
    )[:2600]


class Director(Node):
    RETURN_TYPES = ("NEB_BRIEF", "STRING")

    @classmethod
    def INPUT_TYPES(cls):
        return {
            "required": {
                "description": TEXT,
                "frames": ("INT", {"default": 1, "min": 0, "max": 4}),
            },
            "optional": {"images": ("IMAGE",), "previous": STRING},
        }

    def run(self, description, frames, images=None, previous=""):
        refs = references(description)
        prompt = (
            "Request: "
            + description[:4000]
            + "\n"
            + ("Revise this current body:\n" + previous[:9000] if previous else "")
            + "\nReference only, not imported:\n"
            + refs
        )
        imgs = []
        if images is not None and frames:
            for i in np.linspace(
                0, len(images) - 1, min(frames, len(images)), dtype=int
            ):
                a = (
                    images[i, :, :, :3].detach().cpu().numpy().clip(0, 1) * 255
                ).astype("uint8")
                ratio = min(1.0, 512 / max(a.shape[:2]))
                a = cv2.resize(
                    a, None, fx=ratio, fy=ratio, interpolation=cv2.INTER_AREA
                )
                imgs.append(
                    base64.b64encode(cv2.imencode(".png", a[:, :, ::-1])[1]).decode()
                )
        return ((prompt, imgs), refs)


class Generator(Node):
    RETURN_TYPES = ("STRING", "STRING")
    RETURN_NAMES = ("glsl", "log")

    @classmethod
    def INPUT_TYPES(cls):
        return {
            "required": {
                "llm": ("NEB_LLM",),
                "brief": ("NEB_BRIEF",),
                "seed": ("INT", {"default": 42, "min": 0, "max": 2147483647}),
                "repairs": ("INT", {"default": 2, "min": 0, "max": 4}),
            }
        }

    def run(self, llm, brief, seed, repairs):
        prompt, images = brief
        errors = []
        with session(llm) as api:
            retry = ""
            for i in range(repairs + 1):
                body = ask(api, prompt + retry, images, seed + i)
                try:
                    return (
                        validate(body),
                        f"{api[1]} | validated | {i} repairs\n" + "\n".join(errors),
                    )
                except ValueError as e:
                    errors.append(str(e))
                    retry = (
                        "\nFix this shader body:\n"
                        + body[:5000]
                        + "\nCompiler: "
                        + str(e)
                    )
            raise ValueError(retry)


class Validator(Node):
    RETURN_TYPES = ("STRING",)

    @classmethod
    def INPUT_TYPES(cls):
        return {"required": {"glsl": STRING}}

    def run(self, glsl):
        return (validate(glsl),)


class Editor(Node):
    RETURN_TYPES = ("STRING",)

    @classmethod
    def INPUT_TYPES(cls):
        return {"required": {"code": TEXT}, "optional": {"incoming": STRING}}

    def run(self, code, incoming=""):
        return (code.strip() or incoming,)


class Library(Node):
    OUTPUT_NODE = True
    RETURN_TYPES = ("STRING", "STRING")

    @classmethod
    def INPUT_TYPES(cls):
        return {
            "required": {
                "action": (["Load", "Save new"],),
                "name": ("STRING", {"default": "Iris"}),
                "revision": ("INT", {"default": 0, "min": 0, "max": 999999}),
            },
            "optional": {"glsl": STRING},
        }

    @staticmethod
    def file(name):
        if not re.fullmatch(r"[A-Za-z0-9_-]{1,70}", name):
            raise ValueError("Use letters A-Z, digits, hyphens or underscores")
        p = LIB / (name + ".glsl")
        if p.resolve().parent != LIB.resolve():
            raise ValueError("Invalid path")
        return p

    @classmethod
    def IS_CHANGED(cls, action, name, **kw):
        p = cls.file(name)
        return (
            hashlib.sha256(p.read_bytes()).hexdigest()
            if action == "Load" and p.exists()
            else action
        )

    def run(self, action, name, revision, glsl=""):
        p = self.file(name)
        if action == "Save new":
            body = validate(glsl)
            if p.exists():
                if p.read_text(encoding="utf-8-sig").strip() != body:
                    raise ValueError("Name already in use. Choose a new shader name.")
            else:
                with p.open("x", encoding="utf-8") as f:
                    f.write(body)
        return (check(p.read_text(encoding="utf-8-sig")), str(p))


class Stack(Node):
    RETURN_TYPES = ("NEB_STACK",)

    @classmethod
    def INPUT_TYPES(cls):
        return {
            "required": {"glsl": STRING, "strength": AMOUNT},
            "optional": {"mask": ("MASK",), "previous": ("NEB_STACK",)},
        }

    def run(self, glsl, strength, mask=None, previous=()):
        if len(previous) >= 8:
            raise ValueError("Maximum eight layers")
        return ((*previous, (check(glsl), strength, mask)),)


def masks_of(layers, n):
    masks = [m for _, _, m in layers if m is not None]
    for m in masks:
        if m.ndim != 3 or len(m) not in (1, n):
            raise ValueError(f"Expected 1 or {n} masks")
        if m.max().item() <= 0:
            raise ValueError("Empty mask. Verify the prompt and object indices.")
    return masks


def atlas(masks, i, w, h):
    return np.vstack(
        [
            cv2.resize(
                m[i % len(m)].detach().float().cpu().numpy(),
                (w, h),
                interpolation=cv2.INTER_LINEAR,
            ).clip(0, 1)
            for m in masks
        ]
    )


class Preview(Node):
    RETURN_TYPES = ("IMAGE",)

    @classmethod
    def INPUT_TYPES(cls):
        return {
            "required": {
                "images": ("IMAGE",),
                "layers": ("NEB_STACK",),
                "fps": ("FLOAT", {"default": 24.0, "min": 1.0, "max": 240.0}),
                "count": ("INT", {"default": 4, "min": 1, "max": 16}),
            }
        }

    def run(self, images, layers, fps, count):
        n, h, w, _ = images.shape
        masks = masks_of(layers, n)
        data = []
        for i in np.linspace(0, n - 1, min(n, count), dtype=int):
            a = images[i, :, :, :3].detach().float().cpu().numpy().clip(0, 1)
            if masks:
                m = cv2.resize(atlas(masks, i, w, h), (w, h))
                a = np.concatenate((a, np.repeat(m[:, :, None], 3, axis=2)), axis=1)
            code = compose(layers, fps).replace("float(frame-1)", f"{i}.0")
            raw = run_gpu(
                code, (a * 255 + 0.5).astype("uint8").tobytes(), a.shape[1], h
            )
            data.append(np.frombuffer(raw, np.uint8).reshape(h, -1, 3)[:, :w])
        return (torch.from_numpy(np.stack(data)).float() / 255.0,)


NODES = {
    f"NebShader{k}": v
    for k, v in dict(
        Connect=Connect,
        Director=Director,
        Generator=Generator,
        Validator=Validator,
        Editor=Editor,
        Library=Library,
        Stack=Stack,
        Preview=Preview,
    ).items()
}
