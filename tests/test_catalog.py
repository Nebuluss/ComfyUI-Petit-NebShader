import hashlib
import json
from pathlib import Path
import sys
import unittest

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
import catalog as c


class CatalogTests(unittest.TestCase):
    def test_pinned_sources(self):
        manifest = json.loads(c.read(c.SRC / "manifest.json"))
        self.assertEqual(len(manifest), 182)
        self.assertEqual(sum(p.startswith("up1/") for p, h in manifest.values()), 168)
        for name, (_, digest) in manifest.items():
            self.assertEqual(
                hashlib.sha256((ROOT / name).read_bytes()).hexdigest(), digest, name
            )

    def test_gallery(self):
        atlas = ROOT / "web" / "atlas"
        entries = json.loads(c.read(atlas / "catalog.json"))
        self.assertEqual(len(entries), 57)
        self.assertEqual([x["name"] for x in entries], list(c.TITLES))
        for x in entries:
            self.assertTrue((atlas / "thumbs" / f"{x['id']:02}.webp").is_file())
            self.assertTrue(all(f.is_file() for f in c.paths(x["name"])))

    def test_functions(self):
        functions = {i.name for i in c.lib().items if i.kind == "fn"}
        self.assertEqual(len(functions), 275)
        for fn in functions:
            self.assertIn(fn, c.context("", fn))
        self.assertIn("pcgHash", c.bundle("return vec3(fbm(uv, 4));"))
        with self.assertRaises(ValueError):
            c.context("", "missingShaderSymbol")

    def test_tune(self):
        source = c.read(c.VIDEO / "soap-bubble.glsl")
        self.assertIn("0.035", c.tune(source, {"SB_WOBBLE": 0.035}))
        self.assertEqual(source, c.read(c.VIDEO / "soap-bubble.glsl"))
