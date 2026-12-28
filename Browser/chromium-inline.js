// This function runs in the extension's isolated world, only for a requested active tab.
// The page never receives pairing data, a title, a project or a timer command.
function mountChrona(pt) {
    if (window.top !== window || location.protocol !== "https:" || document.visibilityState !== "visible") return false;
    globalThis.chronaUnpin?.();
    const slot = document.createElement("div");
    slot.style.cssText = "all:initial!important;position:fixed!important;bottom:18px!important;right:18px!important;z-index:2147483647!important;display:block!important";
    const shadow = slot.attachShadow({mode:"closed"});
    const style = document.createElement("style");
    style.textContent = "div{display:flex;align-items:center;background:#103c38;padding:5px;box-shadow:0 4px 20px #0003;border-radius:13px}button{cursor:pointer;color:white;font:600 13px/20px system-ui;border:0;border-radius:9px;padding:7px 10px;background:transparent}button:first-child{background:#a7f3de;color:#07352e}button:hover{filter:brightness(.9)}button:focus-visible{outline:2px solid white;outline-offset:1px}button:disabled{opacity:.65}";
    const bar = document.createElement("div");
    bar.setAttribute("role","group");
    bar.setAttribute("aria-label","Chrona");
    const open = document.createElement("button");
    const close = document.createElement("button");
    open.type = close.type = "button";
    open.textContent = pt ? "◷  Revisar no Chrona" : "◷  Review in Chrona";
    close.textContent = "×";
    close.setAttribute("aria-label",pt ? "Remover botão do Chrona" : "Remove Chrona button");
    const remove = () => {
        slot.remove();
        window.removeEventListener("pagehide", remove);
        delete globalThis.chronaUnpin;
    };
    close.addEventListener("click", remove);
    open.addEventListener("click", async event => {
        if (!event.isTrusted || !navigator.userActivation.isActive || document.visibilityState !== "visible") return;
        open.disabled = true;
        try {
            const answer = await (globalThis.browser || globalThis.chrome).runtime.sendMessage({kind:"review"});
            if (answer !== true) throw Error("popup");
        } catch {
            open.textContent = pt ? "Use a barra do navegador" : "Use the browser toolbar";
        } finally {
            open.disabled = false;
        }
    });
    bar.append(open,close);
    shadow.append(style,bar);
    document.documentElement.append(slot);
    globalThis.chronaUnpin = remove;
    window.addEventListener("pagehide", remove, {once:true});
    return true;
}

field("pin").onclick = async () => {
    try {
        if (!await permit("browsingActivity")) return;
        const context = await timerTab(true);
        if (!context) return;
        const {tab} = context;
        if (!taskReference(tab.url) && !siteFavorite(tab.url,context.sites)) return say("Open a supported task first.", "Abra uma tarefa compatível primeiro.");
        if (!gecko) await client.storage.local.setAccessLevel({accessLevel:"TRUSTED_CONTEXTS"});
        const [frame] = await client.scripting.executeScript({
            target:{tabId:tab.id}, world:"ISOLATED", func:mountChrona, args:[pt]
        });
        if (frame?.result !== true) throw Error("inactive");
        say("Added until removed or reloaded.", "Botão adicionado até removê-lo ou recarregar a aba.");
    } catch { say("Unable to pin here.", "Não foi possível fixar aqui."); }
};
