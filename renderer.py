"""OpenGL 4.5 host for the offline catalog. Adapted from the MIT viewer and WebGL video host."""

import math, re
import numpy as np
import glfw
from OpenGL.GL import *
from OpenGL.GL.shaders import compileProgram, compileShader

if __package__:
    from .catalog import TITLES, VIDEO, paths, read, gt, bundle
else:
    from catalog import TITLES, VIDEO, paths, read, gt, bundle


def desktop(source):
    source = re.sub(r"\bpacked\b", "nebPackedValue", source)
    return re.sub(
        r"^precision .*?;",
        "",
        source.replace("#version 300 es", "#version 450 core"),
        flags=re.M,
    )


class Renderer:
    def __init__(
        self,
        name,
        w,
        h,
        fps=24,
        strength=1.0,
        speed=1.0,
        start=0.0,
        steps=4,
        finish="",
        mode="Mix",
        knobs=None,
        face_points=None,
    ):
        self.knobs = knobs or {}
        self.name = name
        self.face_points = face_points
        self.kind, self.key = (
            ("face", None) if face_points is not None else TITLES[name]
        )
        self.w, self.h = w, h
        self.fps, self.strength, self.speed, self.start = fps, strength, speed, start
        self.steps = steps
        self.finish = finish
        self.mode = mode
        self.loc = {}
        self.tick = 0
        self.fb = {}
        self.progs = {}
        self.win = None

    def __enter__(self):
        if not glfw.init():
            raise RuntimeError("GLFW unavailable. Use an OpenGL desktop session.")
        self.prev = glfw.get_current_context()
        glfw.default_window_hints()
        glfw.window_hint(glfw.VISIBLE, glfw.FALSE)
        glfw.window_hint(glfw.CONTEXT_VERSION_MAJOR, 4)
        glfw.window_hint(glfw.CONTEXT_VERSION_MINOR, 5)
        self.win = glfw.create_window(16, 16, "Neb Shader", None, None)
        glfw.default_window_hints()
        if not self.win:
            raise RuntimeError("OpenGL 4.5 required")
        glfw.make_context_current(self.win)
        try:
            self.gpu = glGetString(GL_RENDERER).decode()
            glBindVertexArray(glGenVertexArrays(1))
            glPixelStorei(GL_UNPACK_ALIGNMENT, 1)
            glPixelStorei(GL_PACK_ALIGNMENT, 1)
            self.vert = desktop(read(VIDEO / "fullscreen.vert"))
            self.setup()
            return self
        except BaseException:
            self.__exit__()
            raise

    def __exit__(self, *args):
        glfw.make_context_current(self.prev)
        glfw.destroy_window(self.win)

    def tex(self, label, w, h, near=False, mip=False, fmt=GL_RGBA32F):
        tex = glGenTextures(1)
        glBindTexture(GL_TEXTURE_2D, tex)
        glTexStorage2D(
            GL_TEXTURE_2D, 1 + int(math.log2(max(w, h))) if mip else 1, fmt, w, h
        )
        filt = GL_NEAREST if near else GL_LINEAR
        glTexParameteri(
            GL_TEXTURE_2D,
            GL_TEXTURE_MIN_FILTER,
            GL_LINEAR_MIPMAP_LINEAR if mip else filt,
        )
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, filt)
        for k in (GL_TEXTURE_WRAP_S, GL_TEXTURE_WRAP_T):
            glTexParameteri(
                GL_TEXTURE_2D, k, GL_MIRRORED_REPEAT if mip else GL_CLAMP_TO_EDGE
            )
        f = glGenFramebuffers(1)
        glBindFramebuffer(GL_FRAMEBUFFER, f)
        glFramebufferTexture2D(
            GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, tex, 0
        )
        if glCheckFramebufferStatus(GL_FRAMEBUFFER) != GL_FRAMEBUFFER_COMPLETE:
            raise RuntimeError(label)
        glClearColor(0, 0, 0, 0)
        glClear(GL_COLOR_BUFFER_BIT)
        self.fb[label] = (tex, f, w, h)

    def program(self, name, frag):
        if self.knobs and self.video and name != "post":
            if __package__:
                from .catalog import tune
            else:
                from catalog import tune
            frag = tune(frag, self.knobs)
        try:
            self.progs[name] = compileProgram(
                compileShader(self.vert, GL_VERTEX_SHADER),
                compileShader(desktop(frag), GL_FRAGMENT_SHADER),
                validate=False,
            )
        except Exception as e:
            raise RuntimeError(f"{self.name}/{name}: {str(e)[:1250]}") from None

    def setup(self):
        w, h = self.w, self.h
        self.tex("plate", w, h, mip=True, fmt=GL_RGBA16)
        self.tex("mask", w, h, fmt=GL_R16)
        self.tex("fx", w, h, fmt=GL_RGBA16F)
        self.tex("result", w, h, fmt=GL_RGBA16)
        self.tex("blank", 1, 1)
        self.video = self.kind in ("style", "local")
        if self.kind == "face":
            pass  # The face pass samples the original plate directly.
        elif self.video:
            common = read(VIDEO / "common.glsl")
            if self.kind == "style":
                common += f"\n#define STYLE {self.key}\n"
            else:
                self.pair("state", 4, 1, True)
                self.program(
                    "state",
                    common
                    + read(paths(self.name)[1])
                    + "\n"
                    + read(VIDEO / "statepass.glsl"),
                )
            self.program(
                "image",
                common
                + read(paths(self.name)[0])
                + "\n"
                + read(VIDEO / "composite.glsl"),
            )
        else:
            for file in paths(self.name):
                self.program(
                    "image" if self.kind == "scene" else file.stem,
                    gt.SHADERTOY_PRELUDE
                    + read(file)
                    + "\nvoid main(){mainImage(st_FragColor,gl_FragCoord.xy);}",
                )
            if self.kind == "multi":
                self.setup_multi()
        body = self.finish or "return src;"
        post = (
            """#version 450 core
out vec4 outPixel;
uniform sampler2D original, processed, matte;
uniform float timeNow, amount;
uniform vec3 grade;
uniform int blendMode;
vec3 sampleAt(vec2 uv){return texture(original,vec2(uv.x,1.-uv.y)).rgb;}
float maskAt(vec2 uv){return texture(matte,vec2(uv.x,1.-uv.y)).r;}
float luma(vec3 x){return dot(x,vec3(.2126,.7152,.0722));}
float nebHash(vec2 p){vec3 q=fract(vec3(p.xyx)*.1031);q+=dot(q,q.yzx+33.33);return fract((q.x+q.y)*q.z);}
float noise2(vec2 p){vec2 i=floor(p),f=fract(p);f=f*f*(3.-2.*f);return mix(mix(nebHash(i),nebHash(i+vec2(1,0)),f.x),mix(nebHash(i+vec2(0,1)),nebHash(i+1.),f.x),f.y);}
"""
            + bundle(body)
            + """
vec3 finishColor(vec3 src,vec2 uv,vec2 size,float t,float mask){
"""
            + body
            + """
}
void main(){
    ivec2 px=ivec2(gl_FragCoord.xy);
    vec2 size=vec2(textureSize(original,0)), uv=gl_FragCoord.xy/size;
    uv.y=1.-uv.y;
    float m=texelFetch(matte,px,0).r;
    vec3 base=texelFetch(original,px,0).rgb;
    vec3 fx=finishColor(texelFetch(processed,px,0).rgb,uv,size,timeNow,m);
    fx=mix(vec3(luma(fx)),fx,grade.y);
    fx=((fx-.5)*grade.z+.5)*grade.x;
    if(blendMode==1)fx=1.-(1.-base)*(1.-fx);
    if(blendMode==2)fx*=base;
    if(blendMode==3)fx+=base;
    outPixel=vec4(mix(base,clamp(fx,0.,1.),m*amount),1.);
}"""
        )
        if self.kind == "face":
            post = post.replace(
                "out vec4 outPixel;", "out vec4 outPixel;\nuniform vec2 pt[7];"
            )
            post = post.replace("m*amount", "amount")
        self.program("post", post)

    def pair(self, label, w, h, near=False):
        for suffix in ("", "_"):
            self.tex(label + suffix, w, h, near)

    def swap(self, k):
        self.fb[k], self.fb[k + "_"] = self.fb[k + "_"], self.fb[k]

    def draw(self, key, dst, inputs, index):
        p = self.progs[key]
        _, f, w, h = self.fb[dst]
        glBindFramebuffer(GL_FRAMEBUFFER, f)
        glViewport(0, 0, w, h)
        glUseProgram(p)
        cache = self.loc.setdefault(key, {})

        def loc(k):
            if k not in cache:
                cache[k] = glGetUniformLocation(p, k)
            return cache[k]

        def bind(i, name, label):
            glActiveTexture(GL_TEXTURE0 + i)
            glBindTexture(GL_TEXTURE_2D, self.fb[label][0])
            glUniform1i(loc(name), i)

        if key == "post":
            if self.kind == "face":
                glUniform2fv(
                    loc("pt[0]"),
                    7,
                    np.asarray(self.face_points[index], dtype=np.float32),
                )
            for i, (name, tex) in enumerate(
                zip(("original", "processed", "matte"), inputs)
            ):
                bind(i, name, tex)
            glUniform1f(loc("timeNow"), self.time)
            glUniform1f(loc("amount"), self.strength)
            glUniform3f(
                loc("grade"),
                *(
                    self.knobs.get(k, 1.0)
                    for k in ("brightness", "saturation", "contrast")
                ),
            )
            glUniform1i(
                loc("blendMode"), ["Mix", "Screen", "Multiply", "Add"].index(self.mode)
            )
        elif self.video:
            bind(0, "uPlate", "plate")
            bind(1, "uState", "state" if self.kind == "local" else "blank")
            glUniform1i(loc("uFrame"), index)
            glUniform1f(loc("uTime"), self.time)
            glUniform1f(loc("uPhase"), self.phase)
            glUniform2f(loc("uSize"), self.w, self.h)
            glUniform1f(loc("uMix"), 1.0)
            glUniform1i(loc("uView"), 0)
        else:
            glUniform3f(loc("iResolution"), w, h, 1.0)
            glUniform1f(loc("iTime"), self.time)
            glUniform1f(loc("iTimeDelta"), self.speed / self.fps)
            glUniform1f(loc("iFrameRate"), self.fps)
            glUniform1i(loc("iFrame"), index)
            for i in range(4):
                label = inputs[i] if i < len(inputs) else "blank"
                bind(i, "iChannel" + str(i), label)
                x, y = self.fb[label][2:] if label != "blank" else (0, 0)
                glUniform3f(loc(f"iChannelResolution[{i}]"), x, y, 1.0)
        glDrawArrays(GL_TRIANGLES, 0, 3)

    def setup_multi(self):
        k = self.key
        dims = {
            "reaction-diffusion": (320, 180, False),
            "grass-contact": (128, 129, True),
            "room-radiosity": (20, 4, True),
            "jfa-2d-slice": (256, 256, True),
            "alpine-cache": (1536, 1536, False),
            "mesh-sdf-volume": (1024, 512, False),
            "sparse-volume-grid": (512, 256, True),
            "curled-leaf-transfer": (512, 64, False),
        }
        if k in dims:
            if k in (
                "alpine-cache",
                "mesh-sdf-volume",
                "sparse-volume-grid",
                "curled-leaf-transfer",
            ):
                self.tex("a", *dims[k])
            else:
                self.pair("a", *dims[k])
        elif k == "temporal-slate-reed":
            for i in "abc":
                self.pair(i, self.w, self.h, True)
        elif k == "tidal-inlet":
            for i in ("flux", "state", "diag"):
                self.pair(i, 256, 144, True)
        elif k == "duct-smoke":
            for i in ("vel", "dye", "pressure"):
                self.pair(i, 128, 128, True)
            for i in ("walls", "div", "diag"):
                self.tex(i, 128, 128, True)
        else:
            raise ValueError(k)

    def advance(self):
        k = self.key
        draw = self.draw

        def step(p, d, inputs, n):
            draw(p, d + "_", inputs, n)
            self.swap(d)

        if k == "temporal-slate-reed":
            step("buffer-a", "a", ["a"], self.tick)
            step("buffer-b", "b", ["a", "a_"], self.tick)
            step("buffer-c", "c", ["a", "c", "b", "a_"], self.tick)
            self.tick += 1
            return ["c", "a", "b", "a_"]
        if k == "tidal-inlet":
            for _ in range(self.steps):
                step("flux", "flux", ["state", "flux", "diag"], self.tick)
                step("state", "state", ["state", "flux", "diag"], self.tick)
                step("diag", "diag", ["state_", "state", "flux", "diag"], self.tick)
                self.tick += 1
            return ["state", "diag"]
        if k == "duct-smoke":
            if not self.tick:
                draw("mask", "walls", [], 0)
            for _ in range(self.steps):
                step("buffer-a", "vel", ["vel", "dye", "walls"], self.tick)
                step("advect-dye", "dye", ["dye", "vel", "walls"], self.tick)
                draw("divergence", "div", ["vel", "walls"], 0)
                for _ in range(28):
                    step("smooth", "pressure", ["pressure", "div", "walls"], 0)
                step("project", "vel", ["vel", "pressure", "walls"], 0)
                draw("divergence", "diag", ["vel", "walls", "pressure", "div"], 1)
                self.tick += 1
            return ["dye", "vel", "diag", "walls"]
        if k in ("reaction-diffusion", "grass-contact"):
            for _ in range(self.steps):
                step("buffer-a", "a", ["a"], self.tick)
                self.tick += 1
        elif not self.tick:
            passes = {"room-radiosity": 4, "jfa-2d-slice": 10}.get(k, 1)
            if passes == 1:
                draw("buffer-a", "a", [], 0)
            else:
                for j in range(passes):
                    step("buffer-a", "a", ["a"], j)
            self.tick = 1
        return ["a"]

    def frame(self, rgb, mask, index, total, download=True):
        self.time = self.start + index * self.speed / self.fps
        self.phase = index / max(total - 1, 1)
        glActiveTexture(GL_TEXTURE0)
        glBindTexture(GL_TEXTURE_2D, self.fb["plate"][0])
        glTexSubImage2D(
            GL_TEXTURE_2D,
            0,
            0,
            0,
            self.w,
            self.h,
            GL_RGB,
            GL_UNSIGNED_SHORT,
            np.ascontiguousarray(rgb[::-1], dtype=np.uint16),
        )
        if self.video:
            glGenerateMipmap(GL_TEXTURE_2D)
        if mask is None:
            glBindFramebuffer(GL_FRAMEBUFFER, self.fb["mask"][1])
            glClearColor(1, 1, 1, 1)
            glClear(GL_COLOR_BUFFER_BIT)
        else:
            glBindTexture(GL_TEXTURE_2D, self.fb["mask"][0])
            glTexSubImage2D(
                GL_TEXTURE_2D,
                0,
                0,
                0,
                self.w,
                self.h,
                GL_RED,
                GL_FLOAT,
                np.ascontiguousarray(mask[::-1], dtype=np.float32),
            )
        if self.kind == "local":
            self.draw("state", "state_", [], index)
            self.swap("state")
        inputs = self.advance() if self.kind == "multi" else []
        if not download:
            return
        if self.kind != "face":
            self.draw("image", "fx", inputs, index)
        self.draw("post", "result", ["plate", "fx", "mask"], index)
        a = np.empty((self.h, self.w, 3), np.uint16)
        glReadPixels(0, 0, self.w, self.h, GL_RGB, GL_UNSIGNED_SHORT, a)
        return np.ascontiguousarray(a[::-1])
