// Optional build. A page click can open a draft. Only the popup can start a timer.
const menuAPI = globalThis.browser || globalThis.chrome;
const entry = "chrona-review-task";

menuAPI.runtime.onInstalled.addListener(() => {
    const pt = menuAPI.i18n.getUILanguage().toLowerCase().startsWith("pt");
    menuAPI.contextMenus.create({
        id: entry,
        title: pt ? "Revisar tarefa no Chrona…" : "Review task in Chrona…",
        contexts: ["page"],
        documentUrlPatterns: ["https://*/*"]
    });
});

async function review(tab) {
    if (tab?.incognito !== false ||
        tab.active !== true || !Number.isInteger(tab.id) || !Number.isInteger(tab.windowId) ||
        tab.id < 0 || tab.windowId < 0) return false;
    const slot = "draft:" + tab.windowId;
    try {
        const save = menuAPI.storage.session.set({[slot]: {tab:tab.id, time:Date.now()}});
        if (globalThis.browser) {
            // Keep the Firefox popup request inside the user's menu gesture.
            const results = await Promise.allSettled([save, menuAPI.action.openPopup({windowId:tab.windowId})]);
            if (results.some(result => result.status === "rejected")) throw Error("Unavailable");
        } else {
            await save;
            await menuAPI.action.openPopup({windowId:tab.windowId});
        }
        return true;
    } catch {
        await menuAPI.storage.session.remove(slot);
        return false;
    }
}

menuAPI.contextMenus.onClicked.addListener((info, tab) => {
    if (info.menuItemId !== entry || (info.frameId ?? 0) !== 0) return;
    return review(tab);
});

if (globalThis.chronaInline) {
    menuAPI.runtime.onMessage.addListener((message, sender, respond) => {
        if (sender.id !== menuAPI.runtime.id || sender.frameId !== 0 || message?.kind !== "review" ||
            sender.url !== sender.tab?.url || !sender.url?.startsWith("https://")) return false;
        review(sender.tab).then(respond, () => respond(false));
        return true;
    });
}
