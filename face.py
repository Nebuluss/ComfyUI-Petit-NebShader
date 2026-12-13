"""Optional one-face tracking and masked makeup for short IMAGE batches."""

from pathlib import Path
import cv2
import numpy as np
import torch
from comfy.utils import ProgressBar
from comfy.model_management import (
    throw_exception_if_processing_interrupted as interrupt,
)
from .gl_worker import Worker


class Track:
    CATEGORY = "Neb/Shader V3"
    FUNCTION = "run"
    RETURN_TYPES = ("NEB_FACE", "MASK")
    RETURN_NAMES = ("track", "face_mask")

    @classmethod
    def INPUT_TYPES(cls):
        return {
            "required": {
                "images": ("IMAGE",),
                "center_crop": (
                    "FLOAT",
                    {
                        "min": 0.0,
                        "max": 0.4,
                        "step": 0.01,
                        "default": 0.0,
                        "tooltip": "Fraction trimmed on each side for detection only.",
                    },
                ),
                "smoothing": (
                    "FLOAT",
                    {"min": 0.0, "max": 1.0, "default": 0.92, "step": 0.01},
                ),
            }
        }

    def run(self, images, center_crop, smoothing):
        try:
            from mediapipe.solutions import face_mesh
        except ImportError:
            try:
                from mediapipe.python.solutions import face_mesh
            except ImportError as exc:
                raise RuntimeError(
                    "Install mediapipe==0.10.21 in the ComfyUI environment for Face Track."
                ) from exc
        n, h, w, _ = images.shape
        margin = int(w * center_crop)
        points = []
        bar = ProgressBar(n)
        with face_mesh.FaceMesh(
            max_num_faces=1,
            refine_landmarks=True,
            min_detection_confidence=0.4,
            min_tracking_confidence=0.4,
        ) as mesh:
            for image in images:
                interrupt()
                rgb = (
                    image[:, margin : w - margin, :3].detach().cpu().numpy().clip(0, 1)
                    * 255
                    + 0.5
                ).astype(np.uint8)
                result = mesh.process(np.ascontiguousarray(rgb))
                if not result.multi_face_landmarks:
                    raise ValueError(
                        f"No face on frame {len(points) + 1}. Use a continuous single-face shot or adjust center_crop."
                    )
                points.append(
                    np.array(
                        [
                            [p.x * rgb.shape[1] + margin, p.y * h]
                            for p in result.multi_face_landmarks[0].landmark
                        ],
                        np.float32,
                    )
                )
                bar.update(1)
        masks = torch.zeros((n, h, w), dtype=torch.float32)
        track = []
        for i, pt in enumerate(points):
            interrupt()
            if 0 < i < n - 1:
                pt = pt * (1 - 0.5 * smoothing) + 0.25 * smoothing * (
                    points[i - 1] + points[i + 1]
                )
            track.append(pt)
            m = masks[i].numpy()

            def poly(ids, val):
                cv2.fillPoly(m, [np.rint(pt[ids] * 16).astype(np.int32)], val, shift=4)

            poly(
                [
                    127,
                    70,
                    63,
                    105,
                    66,
                    107,
                    9,
                    336,
                    296,
                    334,
                    293,
                    300,
                    356,
                    454,
                    323,
                    361,
                    288,
                    397,
                    365,
                    379,
                    378,
                    400,
                    377,
                    152,
                    148,
                    176,
                    149,
                    150,
                    136,
                    172,
                    58,
                    132,
                    93,
                    234,
                ],
                1,
            )
            poly(
                [
                    78,
                    191,
                    80,
                    81,
                    82,
                    13,
                    312,
                    311,
                    310,
                    415,
                    308,
                    324,
                    318,
                    402,
                    317,
                    14,
                    87,
                    178,
                    88,
                    95,
                ],
                0,
            )
            poly([33, 160, 159, 158, 133, 153, 145, 144], 0)
            poly([263, 387, 386, 385, 362, 380, 374, 373], 0)
            m[:] = cv2.GaussianBlur(
                m, (0, 0), max(0.65, np.linalg.norm(pt[33] - pt[263]) * 0.012)
            )
        return (images, track, masks), masks


class Paint:
    CATEGORY = "Neb/Shader V3"
    FUNCTION = "run"
    RETURN_TYPES = ("IMAGE",)

    @classmethod
    def INPUT_TYPES(cls):
        return {
            "required": {
                "track": ("NEB_FACE",),
                "effect": (["Clown", "Clown + hat", "Hat only"],),
                "strength": (
                    "FLOAT",
                    {"min": 0.0, "max": 1.0, "default": 1.0, "step": 0.01},
                ),
                "inpaint_brows": ("BOOLEAN", {"default": True}),
                "hat_scale": (
                    "FLOAT",
                    {"min": 0.25, "max": 2.0, "default": 1.0, "step": 0.05},
                ),
            }
        }

    def run(self, track, effect, strength, inpaint_brows, hat_scale):
        images, points, masks = track
        n, h, w, _ = images.shape
        out = torch.empty((n, h, w, 3), dtype=torch.float32)
        features = [
            [
                pt[33],
                pt[263],
                (pt[33] + pt[133]) * 0.5,
                (pt[263] + pt[362]) * 0.5,
                pt[1],
                pt[61],
                pt[291],
            ]
            for pt in points
        ]
        body = Path(__file__).with_name("face.glsl").read_text(encoding="utf-8")
        flags = f"const bool makeup={str(effect != 'Hat only').lower()}, hat={str(effect != 'Clown').lower()}; const float hatScale={float(hat_scale)};\n"
        bar = ProgressBar(n)
        with Worker(
            name="Face",
            w=w,
            h=h,
            finish=flags + body,
            face_points=np.asarray(features).tolist(),
        ) as engine:
            for i, pt in enumerate(points):
                interrupt()
                src = images[i, :, :, :3].detach().float().cpu().numpy()
                rgb = np.clip(src, 0, 1)
                if inpaint_brows and effect != "Hat only":
                    # Reconstruct the narrow eyebrow strips from neighbouring skin before painting.
                    holes = np.zeros((h, w), np.uint8)
                    for ids in (
                        [70, 63, 105, 66, 107, 55, 65, 52, 53, 46],
                        [300, 293, 334, 296, 336, 285, 295, 282, 283, 276],
                    ):
                        cv2.fillPoly(holes, [np.round(pt[ids]).astype(np.int32)], 255)
                    radius = max(1, round(np.linalg.norm(pt[33] - pt[263]) * 0.025))
                    repaired = cv2.inpaint(
                        (rgb * 255 + 0.5).astype(np.uint8),
                        holes,
                        radius,
                        cv2.INPAINT_TELEA,
                    )
                    alpha = cv2.GaussianBlur(holes, (0, 0), max(0.6, radius * 0.45))[
                        :, :, None
                    ] / np.float32(255.0)
                    rgb = rgb * (1 - alpha) + repaired * (alpha / 255.0)
                frame = engine.frame(
                    (rgb * 65535 + 0.5).astype(np.uint16), masks[i].numpy(), i, n
                )
                out[i].numpy()[:] = src * (1 - strength) + frame * (strength / 65535.0)
                bar.update(1)
        return (out,)
