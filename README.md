# Petit NebShader

## Face Track and Face Paint

[![ComfyUI demo showing a tracked hat, clown makeup and both together](example_workflows/Neb-Face-Nodes.jpg)](https://raw.githubusercontent.com/Nebuluss/ComfyUI-Petit-NebShader/main/example_workflows/Neb-Face-Nodes.mp4)

[Watch the ComfyUI walkthrough](https://raw.githubusercontent.com/Nebuluss/ComfyUI-Petit-NebShader/main/example_workflows/Neb-Face-Nodes.mp4) · [Download the workflow](example_workflows/Neb%20V3%20-%20Face%20Paint.json)

1. For these two nodes, install the optional Face Mesh dependency with `python -m pip install mediapipe==0.10.21` in the ComfyUI environment. Restart ComfyUI.
2. Load the workflow and choose your own short, single-face clip in Load Video. Replace the placeholder `Portrait.mp4`. Start with a few seconds at 720p. This graph keeps the image batch in memory.
3. Pick **Clown**, **Hat only** or **Clown + hat**. Adjust strength and hat scale, then run. This example connects the source frame rate to Create Video and exports a silent clip. The walkthrough shortens the wait for rendering.

Face Track returns a reusable face mask with openings for the eyes and mouth. The example crops 26% from each side for detection only. Lower **center_crop** toward zero if the face moves off center. Tracking stops and reports the frame if it loses the face.

**Inpaint brows** uses OpenCV Telea inpainting on narrow eyebrow regions before the makeup pass. The face paint and hat use landmark-driven GLSL. These are fixed effects, with no text-to-image model. Hair, hands and other objects can pass behind the drawn hat.

### Earlier shader test

[![Clown makeup comparison, original on the left and tracked makeup on the right](example_workflows/Neb-Clown.jpg)](https://raw.githubusercontent.com/Nebuluss/ComfyUI-Petit-NebShader/main/example_workflows/Neb-Clown-Compare.mp4)

[Watch the before-and-after video](https://raw.githubusercontent.com/Nebuluss/ComfyUI-Petit-NebShader/main/example_workflows/Neb-Clown-Compare.mp4) · 5 seconds · silent · 24 fps

This prototype uses MediaPipe facial landmarks and a custom NebShader GLSL pass to keep the makeup aligned as the camera pulls back. It runs separately from the gallery presets.

## V3 gallery

Open [Gallery](example_workflows/Neb%20V3%20-%20Gallery.json) and click **Browse gallery** on Neb V3 • Gallery. Select a thumbnail to change the workflow. No model is required. [Guide en français](GUIDE-V3.md)

![Gallery in ComfyUI](example_workflows/gallery-v3.png)

| Workflow | What to try |
| --- | --- |
| [Gallery](example_workflows/Neb%20V3%20-%20Gallery.json) | 11 video styles and 5 local effects. Local detectors expect specific subjects and framing. Connect a SAM mask to both Preview and Export to limit the final blend. |
| [Multipass](example_workflows/Neb%20V3%20-%20Multipass.json) | 30 procedural scenes and 11 multipass renders. Try Screen at 40% to overlay a scene on video. The live WebGL viewer also includes browser-only Forest LOD and Terrain LOD. Duct Smoke uses a 28-step Jacobi pressure solve in V3. |
| [LLM](example_workflows/Neb%20V3%20-%20LLM.json) | Tune numeric controls with a local model. Tested with Gemma 3 4B via Ollama. Leave the instruction blank to use only manual JSON overrides. |
| [Functions](example_workflows/Neb%20V3%20-%20Functions.json) | Add a GLSL finishing pass. Browse 275 function names with dependencies, or use Sources to inspect any of the 182 original GLSL files. Connect the preset and function definitions to Director for a generated finish. |

V3 requires a desktop OpenGL 4.5 session. The renderer runs in a separate process. Video export decodes with PyAV, transfers RGB16 frames through host memory and encodes HEVC Main 10 using NVENC. Audio is stream-copied. Use SDR constant-rate video starting at zero. V2 performance figures do not apply to this path.

## Prompt workflows

Turn a prompt into a GLSL video effect in ComfyUI. Run a small text model on the whole frame, or use a vision model and SAM 3.1 to isolate the subject. Edit the code, preview a few frames and render to HEVC Main 10 with audio copied from the original clip.

[Guide en français](GUIDE-V2.md) · [SAM 3.1 et effets intégrés](GUIDE-SAM.md) · [Workflows](example_workflows)

## Choose a workflow

![Source, full-frame negative from Gemma 3 4B, and a tracked turquoise tint from Qwen3-VL 4B](example_workflows/comparison.png)

From left to right, the included test clip, Text Lite with Gemma 3 4B, and Vision SAM with Qwen3-VL 4B. Both examples ran locally through Ollama on a 24-frame synthetic clip. The other server adapters have protocol tests only. Small models can run out of tokens on complex prompts. Start with a single, specific instruction.

| Workflow | Example configuration | Use it for |
| --- | --- | --- |
| [Text Lite](example_workflows/Neb%20Local%20-%20Text%20Lite.json) | Gemma 3 4B, text only | Whole-frame effects without SAM or image inputs to the LLM |
| [Vision SAM](example_workflows/Neb%20Local%20-%20Vision%20SAM.json) | Qwen3-VL 4B and SAM 3.1 | Prompted effects on tracked subjects |
| [Codex Library](example_workflows/Neb%20V2%20-%20Codex%20Library.json) | Saved GLSL files and SAM | Load and edit effects without an LLM |
| [Qwen Vision](example_workflows/Neb%20V2%20-%20Qwen%20Vision.json) | Optional managed Qwen4 35B | Existing Windows installations with the matching GGUF layout |
| [Built-in effects](example_workflows/Neb%20Shader%20-%20SAM%203.1.json) | Six presets and SAM | Render without generating GLSL |

## Install

1. Install the pack in your ComfyUI directory. Keep only one copy. If upgrading an existing ComfyUI-NebShader folder, back up your own library and update that folder in place.
2. Install the requirements with the Python interpreter used by ComfyUI. ComfyUI already provides PyTorch.
3. Put FFmpeg and ffprobe on PATH. Export requires hevc_nvenc. V2 rendering and GLSL validation also require Vulkan, libplacebo with custom shaders and CUDA interop. The optional local model runs in a separate server.
4. Copy example_workflows/Neb_disc.mp4 into ComfyUI/input for the demo. Restart ComfyUI, refresh the page and drag a workflow JSON onto the canvas.

```sh
git clone https://github.com/Nebuluss/ComfyUI-Petit-NebShader.git custom_nodes/ComfyUI-NebShader
python -m pip install -r custom_nodes/ComfyUI-NebShader/requirements.txt
```

For SAM workflows, install a ComfyUI version with SAM3_VideoTrack and SAM3_TrackToMask. Supply sam3.1_multiplex_fp16.safetensors under models/checkpoints or select a compatible checkpoint in the loader. Model weights and serving software are separate.

## Run a small model

Start your local server, load an instruction model and open **Text Lite**. In **Neb • Local LLM**, choose the server and enter the exact model ID. With Ollama, check installed names using `ollama list`. To install the demo model yourself, use `ollama pull gemma3:4b`. This pack never downloads model weights.

| Server | Default port | Protocol |
| --- | ---: | --- |
| [Ollama](https://docs.ollama.com/api/chat) | 11434 | Native chat |
| [LM Studio](https://lmstudio.ai/docs/developer/openai-compat) | 1234 | OpenAI-compatible chat |
| [llama.cpp](https://github.com/ggml-org/llama.cpp/tree/master/tools/server) | 8080 | OpenAI-compatible chat |
| Other local server | 8000 | OpenAI-compatible chat |

The node connects to 127.0.0.1. Use port 0 for defaults, or specify the server port. Leave model_id blank to select the only model listed. With multiple models, enter the exact ID. Increase refresh to query the server again. Use a locally hosted model if privacy matters. A local server can itself forward requests.

- **Text only** excludes all frames from the request even if Director has images. **Vision** requires an image-capable model and a positive frame count.
- **Compact prompt** skips shader snippets to reduce context use. Disable it for up to four relevant snippets from the 25 reference modules.
- **Release Ollama** requests model unloading after each response, including retries. Turn it off when sharing a server or repeatedly editing an effect.
- Describe the visual treatment in Director. For SAM, change the target phrase in the separate text encoder. Use a short English noun phrase such as “red circle”. A connected MASK can replace SAM.
- The generator tests GLSL on Vulkan and can ask the same model for repairs. Inspect the result. Code that compiles may still look wrong. Mute Export with Ctrl+M to preview only.

## Shader files

Save a UTF-8 file in library, then enter its name without the extension in Library. The file contains a GLSL function body returning an RGB vector. For example:

```glsl
float band = 0.5 + 0.5 * sin(18.0 * uv.y - 2.0 * t);
vec3 tint = mix(vec3(0.06,0.22,0.55),vec3(0.95,0.44,0.13),band);
return mix(src, tint * (0.25 + luma(src)), 0.7);
```

Inputs include src, uv, size, t, mask and the helpers sampleAt, maskAt, noise2 and luma. Stack up to eight layers. Each can have its own strength and mask. The host applies the mask. Only use trusted code and servers. Syntax restrictions and compilation checks are not a security sandbox.

## Hardware and limits

The reference system uses Windows, ComfyUI 0.48.0, an RTX 5090 and a full FFmpeg build. Smaller LLMs reduce inference memory. Export still needs NVIDIA hardware. Use SDR, constant frame rate, even dimensions, square pixels and a direct Load Video input. The output is MP4, HEVC Main 10, 4:2:0, with compatible audio copied. Input frames for tracking use system RAM, and temporary masks need disk space. Test short shots first. No model or cloud subscription is required for the built-in shader engine.

Run adapter tests with `python -m unittest discover -s tests`. The tests simulate chat responses.

## Credits

V3 includes all GLSL files from two pinned MIT projects. The [manifest](sources/manifest.json) records original paths and SHA-256 digests. These files include individual passes, helper modules and templates. The gallery exposes 57 renderable choices.

- up0 · [video-edit-shaders](https://github.com/basakozsoy/video-edit-shaders/tree/d6f8b4ba4cae18e5e59dc232523f9d307eedd68c) · 14 GLSL files, vertex shader and adapted host logic. [License](sources/video/LICENSE) and [credits](sources/video/CREDITS.md).
- up1 · [shader-skills](https://github.com/gokayfem/shader-skills/tree/b57fd269565ac76c9a53acea7cf9fced1c74ba43) · 168 GLSL files, glsl_tools.py, studies viewer and adapted rendering logic. [License](sources/LICENSE) and [credits](sources/CREDITS.md).

The cel shading port adapts [video-edit-shaders](https://github.com/basakozsoy/video-edit-shaders). The 25 GLSL reference modules come from [Shader Skills](https://github.com/gokayfem/shader-skills/tree/b57fd269565ac76c9a53acea7cf9fced1c74ba43/skills/shader-art-coding/glsl). See [LICENSE.txt](LICENSE.txt) and [reference/LICENSE](reference/LICENSE). SAM 3.1 is provided by the native ComfyUI integration.


