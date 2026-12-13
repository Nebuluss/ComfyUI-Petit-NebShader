"""Adapter tests without a GPU, ComfyUI or downloaded weights."""

import sys
import unittest
from pathlib import Path
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import local_llm as local


class TestAdapters(unittest.TestCase):
    def config(self, server, mode="Text only", model="", port=0):
        cfg, ids = local.Local().run(server, model, port, mode, 512, True, True, 0)
        return cfg[1], cfg[2], "", cfg[3]

    @patch.object(local, "request")
    def test_text(self, req):
        req.side_effect = [
            {"models": [{"name": "small:4b"}]},
            {"capabilities": ["thinking"]},
            {"message": {"content": "return src;"}},
        ]
        api = self.config("Ollama")
        self.assertEqual(
            local.chat(api, "system", "desc", ["PRIVATE"], 2), "return src;"
        )
        url, data, _ = req.call_args.args
        self.assertEqual(url, "http://127.0.0.1:11434/api/chat")
        self.assertNotIn("PRIVATE", str(data))
        self.assertEqual(data["keep_alive"], 0)
        self.assertFalse(data["think"])

    @patch.object(local, "request")
    def test_explicit_choice(self, req):
        req.return_value = {"models": [{"name": "a"}, {"name": "b"}]}
        with self.assertRaisesRegex(ValueError, "a, b"):
            self.config("Ollama")

    @patch.object(local, "request")
    def test_vision(self, req):
        for server, port in (
            ("LM Studio", 1234),
            ("llama.cpp", 8080),
            ("Local OpenAI-compatible", 8000),
        ):
            req.side_effect = [
                {"data": [{"id": "test"}]},
                {"choices": [{"message": {"content": "return src;"}}]},
            ]
            api = self.config(server, "Vision")
            local.chat(api, "system", "desc", ["PNG"], 1)
            url, data, _ = req.call_args.args
            self.assertEqual(url, f"http://127.0.0.1:{port}/v1/chat/completions")
            self.assertIn("data:image/png;base64,PNG", str(data))

    @patch.object(local, "request")
    def test_custom_port(self, req):
        req.return_value = {"data": [{"id": "test"}]}
        api = self.config("llama.cpp", port=9932)
        self.assertEqual(api[0], "http://127.0.0.1:9932")


if __name__ == "__main__":
    unittest.main()
