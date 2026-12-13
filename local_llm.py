"""Local chat adapters. Workflow inputs never supply a host, secret or file path."""

import json
import urllib.request
import urllib.error
import re
import socket

PORTS = {
    "Ollama": 11434,
    "LM Studio": 1234,
    "llama.cpp": 8080,
    "Local OpenAI-compatible": 8000,
}


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args, **kwargs):
        return None


def request(url, body=None, timeout=12):
    req = urllib.request.Request(
        url,
        data=json.dumps(body).encode() if body is not None else None,
        headers={"Content-Type": "application/json"},
    )
    try:
        with urllib.request.build_opener(
            urllib.request.ProxyHandler({}), NoRedirect()
        ).open(req, timeout=timeout) as response:
            return json.load(response)
    except urllib.error.HTTPError as e:
        msg = e.read(500).decode(errors="replace")
        raise RuntimeError(
            f"Local model HTTP {e.code}: {msg}. Check model ID and Vision support."
        ) from None
    except (OSError, socket.timeout, ValueError) as e:
        raise RuntimeError(f"Check the local model server at {url}: {e}") from None


class Local:
    CATEGORY = "Neb/Shader V2"
    FUNCTION = "run"
    RETURN_TYPES = ("NEB_LLM", "STRING")
    RETURN_NAMES = ("llm", "available_models")

    @classmethod
    def INPUT_TYPES(cls):
        return {
            "required": {
                "server": (list(PORTS),),
                "model_id": (
                    "STRING",
                    {
                        "default": "",
                        "tooltip": "Exact model name. Blank selects the only available model.",
                    },
                ),
                "port": (
                    "INT",
                    {
                        "default": 0,
                        "min": 0,
                        "max": 65535,
                        "tooltip": "0 uses the server default. Loopback only.",
                    },
                ),
                "mode": (["Text only", "Vision"],),
                "max_tokens": (
                    "INT",
                    {"default": 1024, "min": 128, "max": 4096, "step": 128},
                ),
                "compact_prompt": ("BOOLEAN", {"default": True}),
                "release_ollama": ("BOOLEAN", {"default": False}),
                "refresh": ("INT", {"default": 0, "min": 0, "max": 999999}),
            }
        }

    def run(
        self,
        server,
        model_id,
        port,
        mode,
        max_tokens,
        compact_prompt,
        release_ollama,
        refresh,
    ):
        base = f"http://127.0.0.1:{port or PORTS[server]}"
        native = server == "Ollama"
        model = model_id.strip()
        ids = []
        try:
            if native:
                ids = [
                    m["name"]
                    for m in request(base + "/api/tags")["models"]
                    if not m.get("remote_host") and "cloud" not in m["name"].lower()
                ]
            else:
                ids = [m["id"] for m in request(base + "/v1/models")["data"]]
        except (RuntimeError, KeyError):
            if native or not model:
                raise
        if not model and len(ids) == 1:
            model = ids[0]
        if not model or (native and model not in ids):
            raise ValueError(
                "Choose one installed model_id: "
                + (", ".join(ids) or "no local models listed")
            )
        disable_thinking = False
        if native:
            try:
                details = request(base + "/api/show", {"model": model})
                disable_thinking = (
                    "thinking" in details.get("capabilities", [])
                    and "gpt-oss" not in model.lower()
                )
            except RuntimeError:
                pass
        opts = dict(
            disable_thinking=disable_thinking,
            native=native,
            vision=mode == "Vision",
            compact=compact_prompt,
            limit=max_tokens,
            release=release_ollama,
        )
        return (("local", base, model, opts), "\n".join(ids))


def chat(api, system, prompt, images, seed, *, tuning=False):
    base, model, _, opts = api
    if not opts["vision"]:
        images = []
    if opts["compact"] and not tuning:
        prompt = re.sub(
            r"\n(?:Reference only, not imported|Automatic library functions, linked when called):.*?(?=\nFix this shader body:|\Z)",
            "",
            prompt,
            flags=re.S,
        )
        system += " Keep it simple, under 15 lines. Example of a complete answer: return vec3(1.0)-src;"
    user = {"role": "user", "content": prompt}
    data = {
        "model": model,
        "messages": [{"role": "system", "content": system}, user],
        "stream": False,
    }
    if opts["native"]:
        if opts.get("disable_thinking"):
            data["think"] = False
        if images:
            user["images"] = list(images)
        data["options"] = {
            "num_predict": opts["limit"],
            "temperature": 0.3,
            "seed": seed,
        }
        if opts["release"]:
            data["keep_alive"] = 0
        reply = request(base + "/api/chat", data, 300)["message"]
        if not reply.get("content") and reply.get("thinking"):
            raise RuntimeError(
                "The model used the entire response for reasoning. Raise max_tokens or select a non-thinking model."
            )
    else:
        if images:
            user["content"] = [{"type": "text", "text": prompt}] + [
                {
                    "type": "image_url",
                    "image_url": {"url": "data:image/png;base64," + im},
                }
                for im in images
            ]
        data.update(max_tokens=opts["limit"], temperature=0.3)
        reply = request(base + "/v1/chat/completions", data, 300)["choices"][0][
            "message"
        ]
    return reply.get("content") or ""
