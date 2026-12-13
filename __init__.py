"""Neb Shader — ComfyUI VIDEO + MASK -> Vulkan -> NVENC."""

from pathlib import Path
import json, tempfile, subprocess, uuid, time
from fractions import Fraction
import av
import torch
import numpy as np
import cv2
import folder_paths
import comfy.model_management as mm
from comfy.utils import ProgressBar
from comfy_api.latest import InputImpl

ROOT = Path(__file__).parent
CAT = "Neb/Shader"
F = ("FLOAT", {"default": 1.0, "min": 0.0, "max": 1.0, "step": 0.01})
EFFECTS = {
    "Cel shading": "cs_style(px)",
    "Neon": "vec3(0.02,0.01,0.06)+vec3(0.15,0.85,1.0)*cs_outline(px,1.5)+vec3(0.78,0.09,0.37)*cs_outline(px,3.8)",
    "Monochrome": "vec3(dot(src, vec3(0.2126,0.7152,0.0722)))",
    "Pixel art": "floor(cs_plateLod((floor(px/12.)+.5)*12.,2.)*6.+.5)/6.",
    "Thermal": "clamp(1.5-abs(4.*cs_luma(src)-vec3(3.,2.,1.)),0.,1.)",
    "Warm film": "pow(max(src,vec3(0.)),vec3(.87,.99,1.13))*vec3(1.06,1.,.96)",
    "Mask preview": "vec3(1.)",
}


def path_of(video):
    p = video.get_stream_source()
    if not isinstance(p, str) or not Path(p).is_file():
        raise ValueError("Connect Load Video directly, using a local video file.")
    if (
        any(getattr(video, "get_active_trim_window", lambda: (0, 0))())
        or getattr(video, "get_active_crop_rect", lambda: None)()
    ):
        raise ValueError("Render the trimmed or cropped video to a file first.")
    return str(Path(p).resolve())


def probe(p):
    data = json.loads(
        subprocess.check_output(
            [
                "ffprobe",
                "-v",
                "error",
                "-show_entries",
                "stream=codec_type,width,height,avg_frame_rate,time_base,color_transfer,pix_fmt,sample_aspect_ratio:stream_side_data=rotation",
                "-of",
                "json",
                str(p),
            ]
        )
    )["streams"]
    v = next(s for s in data if s["codec_type"] == "video")
    pts = subprocess.check_output(
        [
            "ffprobe",
            "-v",
            "error",
            "-select_streams",
            "v:0",
            "-show_entries",
            "packet=pts",
            "-of",
            "csv=p=0",
            str(p),
        ]
    ).splitlines()
    stamps = sorted(
        int(x.split(b",")[0])
        for x in pts
        if x.strip() and x.split(b",")[0].lstrip(b"-").isdigit()
    )
    if not stamps:
        raise ValueError("Missing video timestamps")
    t = np.array(stamps, dtype=np.float64) * float(Fraction(v["time_base"]))
    return v, t, sum(s["codec_type"] == "audio" for s in data)


class Proxy:
    CATEGORY = CAT
    FUNCTION = "run"
    RETURN_TYPES = ("IMAGE",)
    RETURN_NAMES = ("tracking_frames",)

    @classmethod
    def INPUT_TYPES(cls):
        return {
            "required": {
                "video": ("VIDEO",),
                "long_edge": (
                    "INT",
                    {"default": 768, "min": 128, "max": 2048, "step": 32},
                ),
            }
        }

    def run(self, video, long_edge):
        p = path_of(video)
        with av.open(p) as container:
            s = container.streams.video[0]
            ratio = min(1.0, long_edge / max(s.width, s.height))
            w, h = [max(2, round(x * ratio / 2) * 2) for x in (s.width, s.height)]
            n = len(probe(p)[1])
            frames = torch.empty((n, h, w, 3), dtype=torch.float32, device="cpu")
            bar = ProgressBar(n)
            count = 0
            for i, f in enumerate(container.decode(s)):
                mm.throw_exception_if_processing_interrupted()
                a = f.reformat(width=w, height=h, format="rgb24").to_ndarray()
                np.multiply(a, 1 / 255.0, out=frames[i].numpy(), casting="unsafe")
                count += 1
                bar.update(1)
            if count != n:
                raise ValueError(f"Decoded {count} of {n} frames.")
        return (frames,)


class Matte:
    CATEGORY = CAT
    FUNCTION = "run"
    RETURN_TYPES = ("MASK",)

    @classmethod
    def INPUT_TYPES(cls):
        return {
            "required": {
                "mask": ("MASK",),
                "grow_px": ("INT", {"default": 1, "min": -64, "max": 64}),
                "feather_px": (
                    "FLOAT",
                    {"default": 1.5, "min": 0.0, "max": 64.0, "step": 0.5},
                ),
                "invert": ("BOOLEAN", {"default": False}),
            }
        }

    def run(self, mask, grow_px, feather_px, invert):
        z = mask.detach().float().cpu().numpy()
        if z.ndim != 3:
            raise ValueError("Expected MASK [frames,height,width]")
        out = np.empty_like(z)
        r = abs(grow_px)
        kernel = cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (2 * r + 1, 2 * r + 1))
        for i, m in enumerate(z):
            mm.throw_exception_if_processing_interrupted()
            if r:
                m = (cv2.dilate if grow_px > 0 else cv2.erode)(m, kernel)
            if feather_px:
                m = cv2.GaussianBlur(m, (0, 0), feather_px)
            out[i] = 1 - m if invert else m
        return (torch.from_numpy(out).clamp_(0, 1),)


def shader(name, amount, masked):
    code = (
        (ROOT / ("cel_masque.glsl" if masked else "cel.glsl"))
        .read_text(encoding="utf-8")
        .rsplit("vec4 hook()", 1)[0]
    )
    matte = "clamp(HOOKED_tex(p+vec2(.5,0.)).r,0.,1.)" if masked else "1."
    skip = "if(p.x>=.5) return vec4(0.,0.,0.,1.);" if masked else ""
    if name == "Mask preview":
        return (
            code
            + "vec4 hook(){ vec2 p=HOOKED_pos; "
            + skip
            + " return vec4(vec3("
            + matte
            + "),1.); }"
        )
    return (
        code
        + """vec4 hook(){
        vec2 p=HOOKED_pos, px=p*HOOKED_size;
        """
        + skip
        + """
        vec3 src=HOOKED_tex(p).rgb;
        float a="""
        + matte
        + " * "
        + format(amount, ".7f")
        + """;
        if(a<=0.00001) return vec4(src,1.);
        vec3 fx="""
        + EFFECTS[name]
        + """;
        return vec4(mix(src,clamp(fx,0.,1.),a),1.);
    }"""
    )


class Render:
    CATEGORY = CAT
    FUNCTION = "run"
    OUTPUT_NODE = True
    RETURN_TYPES = ("VIDEO", "STRING")
    RETURN_NAMES = ("video", "report")

    @classmethod
    def INPUT_TYPES(cls):
        return {
            "required": {
                "video": ("VIDEO",),
                "effect": (list(EFFECTS),),
                "strength": F,
                "cq": ("INT", {"default": 18, "min": 1, "max": 40}),
                "preset": (["p4", "p5", "p6", "p7", "p3", "p2", "p1"],),
                "filename_prefix": ("STRING", {"default": "NebShader/Render"}),
            },
            "optional": {"mask": ("MASK",)},
        }

    def run(
        self,
        video,
        effect,
        strength,
        cq,
        preset,
        filename_prefix,
        mask=None,
        layers=None,
    ):
        p = path_of(video)
        v, t, na = probe(p)
        w, h = v["width"], v["height"]
        if (
            w % 2
            or h % 2
            or v.get("sample_aspect_ratio", "1:1") not in ("1:1", "0:1")
            or any(d.get("rotation") for d in v.get("side_data_list", []))
        ):
            raise ValueError(
                "Use even dimensions, square pixels and no rotation metadata."
            )
        if v.get("color_transfer") in ("smpte2084", "arib-std-b67"):
            raise ValueError("SDR only. Convert HDR before applying this effect.")
        fps = v["avg_frame_rate"]
        if (
            Fraction(fps) <= 0
            or np.max(abs(t - t[0] - np.arange(len(t)) / float(Fraction(fps)))) > 0.0011
        ):
            raise ValueError("Variable frame rate detected. Use a constant-rate clip.")
        if layers:
            masks = studio.masks_of(layers, len(t))
            mask = masks[0] if masks else None
        folder, base, count, sub, _ = folder_paths.get_save_image_path(
            filename_prefix, folder_paths.get_output_directory(), w, h
        )
        name = f"{base}_{count:05}_{uuid.uuid4().hex[:6]}.mp4"
        dest = Path(folder) / name
        tmp = dest.with_suffix(".partial.mp4")
        start = time.perf_counter()
        try:
            with tempfile.TemporaryDirectory(prefix="nebshader_") as d:
                (Path(d) / "edit.glsl").write_text(
                    studio.compose(layers, Fraction(fps))
                    if layers
                    else shader(effect, strength, mask is not None),
                    encoding="utf-8",
                )
                cmd = [
                    "ffmpeg",
                    "-nostdin",
                    "-xerror",
                    "-v",
                    "error",
                    "-init_hw_device",
                    "vulkan=vk:0,disable_multiplane=1",
                    "-filter_hw_device",
                    "vk",
                    "-hwaccel",
                    "vulkan",
                    "-hwaccel_device",
                    "vk",
                    "-hwaccel_output_format",
                    "vulkan",
                    "-i",
                    p,
                ]
                if mask is None:
                    cmd += [
                        "-vf",
                        "libplacebo=format=p010le:custom_shader_path=edit.glsl,hwupload_cuda",
                        "-map",
                        "0:v:0",
                    ]
                else:
                    if mask.ndim != 3 or len(mask) not in (1, len(t)):
                        raise ValueError(f"Need 1 or {len(t)} masks, got {len(mask)}")
                    mh, mw = mask.shape[-2:]
                    if abs(mw * h / mh / w - 1) > 0.02:
                        raise ValueError("Mask aspect ratio differs from source.")
                    if mask.max().item() <= 0 and effect != "Mask preview":
                        raise ValueError(
                            "Empty mask. Check SAM prompt, object index or threshold."
                        )
                    with (Path(d) / "matte.raw").open("wb") as f:
                        for i in range(len(t)):
                            mm.throw_exception_if_processing_interrupted()
                            a = mask[i % len(mask)].detach().cpu().float().numpy()
                            if layers:
                                a = studio.atlas(masks, i, mw, mh)
                            (np.clip(a, 0, 1) * 65535 + 0.5).astype("<u2").tofile(f)
                    cmd += [
                        "-f",
                        "rawvideo",
                        "-pix_fmt",
                        "gray16le",
                        "-s",
                        f"{mw}x{mh * len(masks) if layers else mh}",
                        "-framerate",
                        fps,
                        "-i",
                        "matte.raw",
                        "-filter_complex",
                        "[1:v]scale=ceil(iw/2)*2:ceil(ih/2)*2:in_range=full:out_range=tv,format=p010le,hwupload[m];[0:v][m]libplacebo=inputs=2:w=iw*2:h=ih:pos_w=ow/2:pos_h=oh:pos_x=idx*ow/2:pos_y=0:format=rgbaf16le:reset_sar=1,libplacebo=format=rgbaf16le:custom_shader_path=edit.glsl,libplacebo=format=p010le:crop_x=0:crop_y=0:crop_w=iw/2:w=iw/2:h=ih:reset_sar=1,hwupload_cuda[v]",
                        "-map",
                        "[v]",
                    ]
                cmd += [
                    "-map",
                    "0:a?",
                    "-c:a",
                    "copy",
                    "-c:v",
                    "hevc_nvenc",
                    "-profile:v",
                    "main10",
                    "-preset",
                    preset,
                    "-cq",
                    str(cq),
                    "-b:v",
                    "0",
                    "-tag:v",
                    "hvc1",
                    "-fps_mode",
                    "passthrough",
                    "-n",
                    str(tmp),
                ]
                with tempfile.TemporaryFile() as log:
                    with subprocess.Popen(cmd, cwd=d, stderr=log) as proc:
                        try:
                            while proc.poll() is None:
                                mm.throw_exception_if_processing_interrupted()
                                time.sleep(0.1)
                        finally:
                            if proc.poll() is None:
                                proc.kill()
                    log.seek(0)
                    errors = log.read(2500).decode(errors="replace")
                    if proc.returncode or errors.strip():
                        raise RuntimeError("FFmpeg: " + errors)
                out, pts, audio = probe(tmp)
                if (
                    len(pts) != len(t)
                    or audio != na
                    or out["pix_fmt"] != "yuv420p10le"
                    or (out["width"], out["height"]) != (w, h)
                    or np.max(abs(pts - t)) > 0.0011
                ):
                    raise ValueError(
                        "Output validation failed: timing, dimensions, bit depth or audio."
                    )
                tmp.rename(dest)
        finally:
            tmp.unlink(missing_ok=True)
        report = f"{dest} | {w}x{h} | {len(t)} frames | {fps} fps | HEVC Main 10 | {na} audio | {time.perf_counter() - start:.2f} s"
        print(report)
        return {
            "ui": {
                "images": [{"filename": name, "subfolder": sub, "type": "output"}],
                "text": [report],
            },
            "result": (InputImpl.VideoFromFile(str(dest)), report),
        }


NODE_CLASS_MAPPINGS = {
    "NebShaderProxy": Proxy,
    "NebShaderMatte": Matte,
    "NebShaderRender": Render,
}
NODE_DISPLAY_NAME_MAPPINGS = {
    "NebShaderProxy": "Neb • Tracking Frames",
    "NebShaderMatte": "Neb • Refine Mask",
    "NebShaderRender": "Neb • Shader Export 10-bit NVENC",
}


from . import studio


class RenderStack(Render):
    CATEGORY = studio.CAT

    @classmethod
    def INPUT_TYPES(cls):
        old = Render.INPUT_TYPES()["required"]
        return {
            "required": {
                "layers": ("NEB_STACK",),
                "video": ("VIDEO",),
                "cq": old["cq"],
                "preset": old["preset"],
                "filename_prefix": ("STRING", {"default": "NebShader/V2"}),
            }
        }

    def run(self, layers, video, cq, preset, filename_prefix):
        return super().run(
            video, "custom", 1.0, cq, preset, filename_prefix, layers=layers
        )


NODE_CLASS_MAPPINGS.update(studio.NODES)
NODE_CLASS_MAPPINGS["NebShaderLocalLLM"] = studio.local_llm.Local
NODE_DISPLAY_NAME_MAPPINGS["NebShaderLocalLLM"] = "Neb • Local LLM"
NODE_CLASS_MAPPINGS["NebShaderExport"] = RenderStack
for key in list(studio.NODES) + ["NebShaderExport"]:
    NODE_DISPLAY_NAME_MAPPINGS[key] = "Neb V2 • " + key[9:]

from . import v3
WEB_DIRECTORY = "./web"
NODE_CLASS_MAPPINGS.update(v3.NODES)
for key in v3.NODES:
    NODE_DISPLAY_NAME_MAPPINGS[key] = "Neb V3 • " + key[5:]

from . import face
NODE_CLASS_MAPPINGS.update(NebFaceTrack=face.Track,NebFacePaint=face.Paint)
NODE_DISPLAY_NAME_MAPPINGS.update(NebFaceTrack="Neb V3 • Face Track",NebFacePaint="Neb V3 • Face Paint")
