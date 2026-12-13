import { app } from "../../scripts/app.js";

const atlas = new URL("./atlas/", import.meta.url);
function choose(node) {
    const field = node.widgets.find(w => w.name === "shader");
    if (!field) return;
    const modal = document.createElement("dialog");
    modal.style.cssText = "width:min(1360px,95vw);max-width:96vw;height:90vh;padding:0;border:1px solid #49515c;border-radius:16px;background:#11141a;overflow:hidden";
    const frame = document.createElement("iframe");
    frame.style.cssText = "display:block;width:100%;height:100%;border:0";
    frame.title = "Petit NebShader";
    const url = new URL("index.html", atlas);
    url.searchParams.set("current",field.value);
    const receive = e => {
        if (e.source !== frame.contentWindow || e.origin !== location.origin || e.data?.type !== "neb-v3") return;
        const value = e.data.value;
        if (value) {
            const values = field.options?.values;
            if (Array.isArray(values) && !values.includes(value)) return;
            node.graph?.beforeChange?.();
            field.value = value;
            field.callback?.(value);
            node.graph?.afterChange?.();
            node.setDirtyCanvas(true,true);
        }
        modal.close();
    };
    modal.addEventListener("close",()=>{window.removeEventListener("message",receive);modal.remove();},{once:true});
    modal.addEventListener("click",e=>{if(e.target===modal)modal.close();});
    window.addEventListener("message",receive);
    modal.append(frame);
    document.body.append(modal);
    modal.showModal();
    frame.src = url.href;
}
app.registerExtension({
    name:"NebShader.V3.Gallery",
    nodeCreated(node) {
        if ((node.comfyClass ?? node.constructor.comfyClass)!=="NebV3Gallery") return;
        const button = node.addWidget("button","Browse gallery",null,()=>choose(node),{serialize:false});
        button.serialize = false;
    }
});

