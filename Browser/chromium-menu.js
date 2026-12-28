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

chrome.contextMenus.onClicked.addListener(async (info, tab) => {
    if (info.menuItemId !== entry || (info.frameId ?? 0) !== 0 || tab?.incognito !== false ||
        tab.active !== true || !Number.isInteger(tab.id) || !Number.isInteger(tab.windowId) ||
        tab.id < 0 || tab.windowId < 0) return;
    const slot = "draft:" + tab.windowId;
    try {
        await chrome.storage.session.set({[slot]: {tab:tab.id, time:Date.now()}});
        await chrome.action.openPopup({windowId:tab.windowId});
    } catch {
        await chrome.storage.session.remove(slot);
    }
});
