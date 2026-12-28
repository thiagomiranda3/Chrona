const chromium = globalThis.chronaTarget;
const client = chromium ? globalThis.chrome : globalThis.browser;
const field = id => document.getElementById(id);
const pt = navigator.language.toLowerCase().startsWith("pt");
const say = (english, portuguese) => { field("status").textContent = pt ? portuguese : english; };
if (pt) {
    document.documentElement.lang = "pt-BR";
    document.querySelectorAll("[data-pt]").forEach(label => { label.textContent = label.dataset.pt; });
}

async function refreshPanel() {
    const {key, timerKey} = await client.storage.local.get(chromium ? ["timerKey"] : ["key","timerKey"]);
    field("controls").hidden = !timerKey;
    field("work").open = !!chromium && !timerKey;
    if (chromium) return say(timerKey ? "Timer key saved" : "Timer off", timerKey ? "Chave salva" : "Cronômetro desconectado");
    field("domains").open = !timerKey && !key;
    const state = enabled => enabled ? (pt ? "chave salva" : "key saved") : (pt ? "desconectado" : "off");
    say("Timer " + state(timerKey) + " · Domains " + state(key),
        "Cronômetro " + state(timerKey) + " · Domínios " + state(key));
}

function pairing(slot, pair, forget) {
    field(pair).onclick = async () => {
        const key = field(slot).value.trim();
        if (!/^[A-Za-z0-9+/]{43}=$/.test(key)) return say("Invalid key", "Chave inválida");
        await client.storage.local.set({[slot]:key});
        field(slot).value = "";
        await refreshPanel();
    };
    field(forget).onclick = async () => {
        await client.storage.local.remove(slot);
        field(slot).value = "";
        await refreshPanel();
    };
}

// Copy a reviewed service label, optionally with a short ticket reference.
function taskReference(raw) {
    let url;
    try { url = new URL(raw); } catch { return ""; }
    if (url.protocol !== "https:" || url.username || url.password || url.port) return "";
    const host = url.hostname;
    const path = url.pathname;
    // A shared document URL can grant access. Leave identifiers and slugs in the browser.
    if (host === "docs.google.com") {
        const type = path.match(/^\/(document|spreadsheets|presentation|forms)\/(?:u\/\d+\/)?d\/(?:e\/)?[\w-]+(?:\/|$)/)?.[1];
        if (type) return {document:"Google Docs", spreadsheets:"Google Sheets", presentation:"Google Slides", forms:"Google Forms"}[type];
    }
    if (host === "airtable.com" && /^\/app[a-zA-Z0-9]{14}(?:\/|$)/.test(path)) return "Airtable";
    if ((host === "notion.so" || host === "www.notion.so" || /^[a-z0-9-]+\.notion\.site$/.test(host)) &&
        /^\/(?:[\w-]+\/)?(?:[^/]+-)?[a-f0-9]{32}\/?$/i.test(path)) return "Notion";
    const formats = [
        ["secure.helpscout.net", /^\/conversation\/(\d+)(?:\/\d+)?\/?$/, "Help Scout #"],
        ["3.basecamp.com", /^\/\d+\/buckets\/\d+\/todos\/(\d+)\/?$/, "Basecamp #"],
        [/^[a-z0-9-]+\.freshdesk\.com$/, /^\/a\/tickets\/(\d+)\/?$/, "Freshdesk #"],
        [/^[a-z0-9-]+\.sentry\.io$/, /^\/issues\/(\d+)\/?$/, "Sentry #"],
        ["github.com", /^\/[\w.-]+\/[\w.-]+\/issues\/(\d+)\/?$/, "GitHub #"],
        ["github.com", /^\/[\w.-]+\/[\w.-]+\/pull\/(\d+)(?:\/(?:files|commits|checks))?\/?$/, "GitHub PR #"],
        ["gitlab.com", /^\/(?:[\w.-]+\/){2,12}-\/issues\/(\d+)\/?$/, "GitLab #"],
        ["gitlab.com", /^\/(?:[\w.-]+\/){2,12}-\/merge_requests\/(\d+)\/?$/, "GitLab !"],
        ["bitbucket.org", /^\/[\w.-]+\/[\w.-]+\/pull-requests\/(\d+)\/?$/, "Bitbucket PR #"],
        ["bitbucket.org", /^\/[\w.-]+\/[\w.-]+\/issues\/(\d+)(?:\/[^/]*)?$/, "Bitbucket #"],
        [/^[a-z0-9-]+\.atlassian\.net$/, /^\/browse\/([A-Z][A-Z0-9_]+-\d+)\/?$/, "Jira "],
        ["linear.app", /^\/[\w-]+\/issue\/([A-Z][A-Z0-9]*-\d+)(?:\/[^/]*)?$/, "Linear "],
        ["trello.com", /^\/c\/([a-zA-Z0-9]{8})(?:\/[^/]*)?$/, "Trello "],
        ["app.clickup.com", /^\/t\/(?:\d+\/)?([\w-]+)\/?$/, "ClickUp "],
        ["app.asana.com", /^\/0\/\d+\/(\d+)(?:\/f)?\/?$/, "Asana "],
        ["app.asana.com", /^\/1\/\d+\/project\/\d+\/task\/(\d+)\/?$/, "Asana "],
        ["dev.azure.com", /^\/[^/]+\/[^/]+\/_workitems\/edit\/(\d+)\/?$/, "Azure DevOps #"],
        [/^[a-z0-9-]+\.youtrack\.cloud$/, /^\/issue\/([A-Z][A-Z0-9_]*-\d+)(?:\/[^/]*)?$/, "YouTrack "],
        [/^[a-z0-9-]+\.zendesk\.com$/, /^\/agent\/tickets\/(\d+)\/?$/, "Zendesk #"],
        ["app.shortcut.com", /^\/[\w-]+\/story\/(\d+)(?:\/[^/]*)?$/, "Shortcut #"],
        [/^[a-z0-9-]+\.monday\.com$/, /^\/boards\/\d+\/pulses\/(\d+)\/?$/, "monday.com #"],
    ];
    for (const [domain, pattern, prefix] of formats) {
        if (typeof domain === "string" ? host !== domain : !domain.test(host)) continue;
        const id = path.match(pattern)?.[1];
        if (id && id.length <= 40) return prefix + id;
    }
    return "";
}

async function timerTab() {
    const {timerKey} = await client.storage.local.get("timerKey");
    const win = await client.windows.getLastFocused({populate:true}).catch(() => null);
    const tab = win?.tabs?.find(item => item.active === true);
    if (timerKey && win?.focused === true && win.incognito === false && tab?.incognito === false &&
        tab.windowId === win.id && /^https?:\/\//i.test(tab.url || "")) return {tab,timerKey};
    say("Use a regular web tab with the timer paired.", "Use uma aba comum da web com o cronômetro pareado.");
}

async function suggest(expectedTab) {
    try {
        const context = await timerTab();
        if (!context || (expectedTab !== undefined && expectedTab !== context.tab.id)) return;
        if (expectedTab !== undefined && field("task").value) return;
        const reference = taskReference(context.tab.url);
        if (!reference) return say("No supported task or document on this tab.", "Nenhuma tarefa ou documento reconhecido nesta aba.");
        const input = field("task");
        const current = input.value.trim();
        const next = current === reference || current.startsWith(reference + " ") ? current :
            [reference,current].filter(Boolean).join(" ");
        if (next.length > 200) return say("Shorten the task first.", "Encurte a tarefa primeiro.");
        input.value = next;
        say("Review the task before starting.", "Revise a tarefa antes de iniciar.");
    } catch { say("Tab unavailable.", "Aba indisponível."); }
}
field("reference").onclick = () => suggest();

async function menuDraft() {
    if (!chromium || !globalThis.chronaMenu) return;
    try {
        const win = await client.windows.getLastFocused();
        if (!win.focused || win.incognito !== false) return;
        const slot = "draft:" + win.id;
        const draft = (await client.storage.session.get(slot))[slot];
        if (!draft) return;
        await client.storage.session.remove(slot);
        const age = Date.now() - draft.time;
        if (Number.isInteger(draft.tab) && age >= 0 && age <= 5000 && !field("controls").hidden) {
            await suggest(draft.tab);
        }
    } catch { say("Tab unavailable.", "Aba indisponível."); }
}

async function timer(action) {
    const context = await timerTab();
    if (!context) return;
    const {timerKey} = context;
    const title = action === "start" ? field("task").value.trim() : "";
    const project = action === "start" ? field("project").value.trim() : "";
    if (action === "start" && !title) return say("Enter a task.", "Digite uma tarefa.");
    const firefox = client.runtime.getURL("").startsWith("moz-extension:");
    const app = chromium || (firefox ? "org.mozilla.firefox" : "com.apple.Safari");
    const raw = Uint8Array.from(atob(timerKey), c => c.charCodeAt(0));
    const secret = await crypto.subtle.importKey("raw",raw,"AES-GCM",false,["encrypt"]);
    const iv = crypto.getRandomValues(new Uint8Array(12));
    const data = new TextEncoder().encode(JSON.stringify({action,app,timestamp:Date.now(),title,project}));
    const box = await crypto.subtle.encrypt({name:"AES-GCM",iv},secret,data);
    const packet = "timer." + btoa(String.fromCharCode(...iv,...new Uint8Array(box)));
    if (packet.length >= 1024) return say("Shorten the task or project.", "Encurte a tarefa ou o projeto.");
    const answer = await client.runtime.sendNativeMessage(
        chromium ? "local.chrona.timer" : (firefox ? "local.chrona.domains" : "io.github.thiagomiranda3.Chrona"), {packet});
    if (!answer?.received) throw Error("relay");
    say("Request sent. Check the timer in Chrona. Only a timer started from this browser can be stopped here.",
        "Pedido enviado. Confira no Chrona. Só é possível parar o cronômetro iniciado neste navegador.");
}

for (const action of ["start","stop"]) {
    field(action).onclick = async () => {
        field("start").disabled = field("stop").disabled = true;
        try { await timer(action); }
        catch { say("Check Chrona and the browser helper.", "Confira o Chrona e o assistente do navegador."); }
        finally { field("start").disabled = field("stop").disabled = false; }
    };
}
if (!chromium) pairing("key","pair","forget");
pairing("timerKey","pairTimer","forgetTimer");
refreshPanel().then(menuDraft);
