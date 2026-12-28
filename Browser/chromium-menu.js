// Optional build. A page click can open a draft. Only the popup can start a timer.
const entry = "chrona-review-task";

chrome.runtime.onInstalled.addListener(() => {
    const pt = chrome.i18n.getUILanguage().toLowerCase().startsWith("pt");
    chrome.contextMenus.create({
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
        await chrome.storage.session.set({[slot]: {tab:tab.id, time:Date.now()}});
        await chrome.action.openPopup({windowId:tab.windowId});
        return true;
    } catch {
        await chrome.storage.session.remove(slot);
        return false;
    }
}

chrome.contextMenus.onClicked.addListener((info, tab) => {
    if (info.menuItemId !== entry || (info.frameId ?? 0) !== 0) return;
    return review(tab);
});

if (globalThis.chronaInline) {
    chrome.runtime.onMessage.addListener((message, sender, respond) => {
        if (sender.id !== chrome.runtime.id || sender.frameId !== 0 || message?.kind !== "review" ||
            sender.url !== sender.tab?.url || !sender.url?.startsWith("https://")) return false;
        review(sender.tab).then(respond, () => respond(false));
        return true;
    });
}
