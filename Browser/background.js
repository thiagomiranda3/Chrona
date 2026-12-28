// Unknown privacy flags, browser UI and unparseable URLs all clear the previous host.
function hostname(win, tab) {
    if (win?.focused !== true || win.incognito !== false ||
        tab?.active !== true || tab.incognito !== false || win.id !== tab.windowId) return "";
    try {
        const url = new URL(tab.url);
        return ["https:", "http:"].includes(url.protocol) ? url.hostname : "";
    } catch { return ""; }
}
const gecko = browser.runtime.getURL("").startsWith("moz-extension:");
async function canShareHost() {
    return !gecko || (await browser.permissions.getAll()).data_collection?.includes("browsingActivity") === true;
}
let revision = 0;
let timer;
async function publish() {
    const request = ++revision;
    clearTimeout(timer);
    // A task suggestion can grant browsingActivity. Legacy domain keys must stay dormant.
    const slot = gecko ? "firefoxDomainKey" : "key";
    const key = (await browser.storage.local.get(slot))[slot];
    if (!key || !await canShareHost() || request !== revision) return;
    const win = await browser.windows.getLastFocused({populate:true}).catch(() => null);
    const host = hostname(win, win?.tabs?.find(t => t.active));
    const firefox = browser.runtime.getURL("").startsWith("moz-extension:");
    const payload = {host, app:firefox ? "org.mozilla.firefox" : "com.apple.Safari", timestamp:Date.now()};
    const raw = Uint8Array.from(atob(key), c => c.charCodeAt(0));
    const secret = await crypto.subtle.importKey("raw", raw, "AES-GCM", false, ["encrypt"]);
    const iv = crypto.getRandomValues(new Uint8Array(12));
    const box = await crypto.subtle.encrypt({name:"AES-GCM",iv}, secret, new TextEncoder().encode(JSON.stringify(payload)));
    if (!await canShareHost() || request !== revision) return;
    const packet = btoa(String.fromCharCode(...iv,...new Uint8Array(box)));
    if (host) timer = setTimeout(refresh, 10000);
    await browser.runtime.sendNativeMessage(firefox ? "local.chrona.domains" : "io.github.thiagomiranda3.Chrona", {packet});
}
function refresh() { publish().catch(() => {}); }
browser.tabs.onActivated.addListener(refresh);
browser.tabs.onUpdated.addListener((id, changes, tab) => {
    if (tab.active && (changes.url || changes.status === "complete")) refresh();
});
browser.windows.onFocusChanged.addListener(refresh);
browser.storage.onChanged.addListener((changes, area) => {
    if (area === "local" && (gecko ? changes.firefoxDomainKey : changes.key)) refresh();
});
if (gecko) {
    browser.permissions.onRemoved.addListener(change => {
        const revoked = change.data_collection || [];
        if (revoked.includes("browsingActivity")) {
            ++revision;
            clearTimeout(timer);
            browser.storage.local.remove("firefoxDomainKey");
            browser.storage.local.remove("key");
        }
        if (revoked.includes("websiteActivity")) {
            browser.storage.local.remove("timerKey");
            browser.storage.local.remove("timerFavorites");
        }
    });
}
refresh();
