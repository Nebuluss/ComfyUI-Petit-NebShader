"""Inventory and dependency resolution for the two pinned MIT shader collections."""

from pathlib import Path
from functools import lru_cache
import re

if __package__:
    from . import glsl_tools as gt
else:
    import glsl_tools as gt
ROOT = Path(__file__).resolve().parent
SRC = ROOT / "sources"
VIDEO = SRC / "video"
GALLERY = SRC / "gallery"
STYLES = [
    "Anime cel",
    "Neon",
    "Ballpoint",
    "Thermal",
    "Woodblock",
    "Pixel art",
    "Art nouveau",
    "Risograph",
    "Chalkboard",
    "Pop art",
    "Watercolor",
]
LOCAL = ["aurora", "autumn-tree", "flooded-square", "ringed-planet", "soap-bubble"]
SINGLE = sorted(p.stem for p in GALLERY.glob("*.glsl"))
MULTI = sorted(p.parent.name for p in GALLERY.glob("*/image.glsl"))
TITLES = {
    **{"Style / " + title: ("style", i) for i, title in enumerate(STYLES)},
    **{"Local / " + s: ("local", s) for s in LOCAL},
    **{"Scene / " + s: ("scene", s) for s in SINGLE},
    **{"Multipass / " + s: ("multi", s) for s in MULTI},
}


def read(p):
    return p.read_text(encoding="utf-8")


def style_source(src, index):
    return re.split(
        r"(?m)^#(?:if STYLE == \d+|elif STYLE == \d+|else\s+// WATERCOLOR)", src
    )[index + 1].split("#endif")[0]


PARAM = re.compile(
    r"(?m)^(const float ([A-Z][A-Z0-9_]+)\s*=\s*)([-+]?[\d.]+(?:[eE][+-]?\d+)?)(\s*;)"
)


def controls(title):
    knobs = {"brightness": 1.0, "saturation": 1.0, "contrast": 1.0}
    for p in paths(title):
        for _, k, x, _ in PARAM.findall(read(p)):
            if k.startswith(("AU_", "AT_", "FS_", "SB_", "RP_")) and not k.endswith(
                ("PI", "TAU")
            ):
                knobs[k] = float(x)
    return knobs


def tune(src, knobs):
    def replace(m):
        if m[2] not in knobs:
            return m[0]
        return m[1] + str(float(knobs[m[2]])) + m[4]

    return PARAM.sub(replace, src)


def paths(name):
    kind, key = TITLES[name]
    if kind == "style":
        return [VIDEO / "coast-styles.glsl"]
    if kind == "local":
        return [VIDEO / (key + ".glsl"), VIDEO / (key + ".state.glsl")]
    if kind == "scene":
        return [GALLERY / (key + ".glsl")]
    return sorted(
        (GALLERY / key).glob("*.glsl"), key=lambda p: (p.stem != "image", p.stem)
    )


@lru_cache(maxsize=1)
def lib():
    return gt.Library(ROOT / "reference")


def bundle(body):
    return re.sub(
        r"\bpacked\b",
        "nebPackedValue",
        lib().bundle("vec3 nebUser(vec3 src){\n" + body + "\n}", keep_docs=False)[0],
    )


def context(query, requested="", limit=10000):
    db = lib()
    names = set(re.findall(r"\b[A-Za-z_]\w*\b", requested))
    if names - set(db.by_name):
        raise ValueError(
            "Unknown GLSL symbols: " + ", ".join(sorted(names - set(db.by_name)))
        )
    terms = set(re.findall(r"[a-z0-9]{3,}", query.lower()))
    for pat, extra in [
        ("métal|miroir|reflet", "shading reflection fresnel"),
        ("eau|liquide", "water noise"),
        ("couleur|teinte", "color"),
        ("néon|lumière", "glow post"),
        ("bruit|fumée", "noise"),
    ]:
        if re.search(pat, query.lower()):
            terms.update(extra.split())

    def score(i):
        title = i.name.lower()
        info = (i.module + " " + i.summary + " " + " ".join(i.tags.values())).lower()
        return sum(10 * (t == title) + 4 * (t in title) + (t in info) for t in terms)

    def render(selected):
        return "\n".join(i.text for i in db.closure(selected))

    if names:
        return render(names)
    best = ""
    for i in sorted((i for i in db.items if i.kind == "fn"), key=score, reverse=True):
        if not score(i):
            break
        candidate = render(names | {i.name})
        if len(candidate) <= limit:
            names.add(i.name)
            best = candidate
        if len(best) > limit * 0.9:
            break
    return best
