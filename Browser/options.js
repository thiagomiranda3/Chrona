const chromium = globalThis.chronaTarget;
const timerOnly = !!chromium || globalThis.chronaFirefoxTimer === true;
const client = chromium ? globalThis.chrome : globalThis.browser;
const field = id => document.getElementById(id);
const pt = navigator.language.toLowerCase().startsWith("pt");
const say = (english, portuguese) => { field("status").textContent = pt ? portuguese : english; };
if (pt) {
    document.documentElement.lang = "pt-BR";
    document.querySelectorAll("[data-pt]").forEach(label => { label.textContent = label.dataset.pt; });
}

const gecko = !chromium && client.runtime.getURL("").startsWith("moz-extension:");
// In the optional Firefox inline build, keep pairing data in extension-only session storage.
const pairStore = gecko && globalThis.chronaSessionPairing ? client.storage.session : client.storage.local;
if (gecko) field("consent").hidden = false;
async function authorized(scope) {
    if (!gecko) return true;
    try { return (await client.permissions.getAll()).data_collection?.includes(scope) === true; }
    catch { return false; }
}
async function permit(scope) {
    if (!gecko) return true;
    try {
        if (await client.permissions.request({data_collection:[scope]})) return true;
    } catch {}
    say("Firefox permission required.", "Permissão do Firefox necessária.");
    return false;
}

// Explicit local favorites only. Selecting a row never contacts a tab or starts a timer.
const maxFavorites = 8;
let favorites = [];
let favoriteBusy = false;
let pairingRevision = 0;
function validSite(site) {
    if (typeof site !== "string" || site.length > 253 || !site.includes(".")) return false;
    const labels = site.split(".");
    return /^[a-z]/.test(labels.at(-1)) &&
        labels.every(label => /^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$/.test(label));
}
function validFavorite(item) {
    return typeof item?.task === "string" && !!item.task.trim() && typeof item.project === "string" &&
        (item.site === undefined || validSite(item.site)) &&
        [item.task,item.project].every(value => value.length <= 200 && !/[\u0000-\u001f\u007f]/.test(value));
}
function readFavorites(value) {
    if (!Array.isArray(value)) return [];
    return value.slice(0,maxFavorites).filter(validFavorite).map(({task,project,site})=>site ? {task,project,site} : {task,project});
}
function showFavorites(value) {
    favorites = readFavorites(value);
    const select = field("favorite");
    select.textContent = "";
    for (const [index,item] of favorites.entries()) {
        const option = document.createElement("option");
        option.textContent = [item.task,item.project,item.site].filter(Boolean).join(" · ");
        option.value = String(index);
        select.appendChild(option);
    }
    field("savedTasks").hidden = favorites.length === 0;
    field("favoriteCount").textContent = favorites.length + " / " + maxFavorites;
}
function clearTimerFields() {
    field("task").value = "";
    field("project").value = "";
    field("favoriteSite").value = "";
    field("favorites").open = false;
    showFavorites([]);
}
async function favoriteAction(action) {
    if (favoriteBusy || field("controls").hidden || client.extension?.inIncognitoContext) return;
    favoriteBusy = true;
    const revision = pairingRevision;
    const index = field("favorite").selectedIndex;
    const selected = favorites[index];
    const site = field("favoriteSite").value.trim().toLowerCase();
    const task = field("task").value.trim();
    const project = field("project").value.trim();
    try {
        const saved = await pairStore.get(["timerKey","timerFavorites"]);
        if (!saved.timerKey || !await authorized("websiteActivity")) {
            clearTimerFields();
            return await refreshPanel();
        }
        if (revision !== pairingRevision) return;
        const latest = readFavorites(saved.timerFavorites);
        if (action === "save") {
            if (!validFavorite({task,project})) return say("Enter a task first.", "Digite uma tarefa primeiro.");
            if (site && !validSite(site))
                return say("Use a hostname like studio.example.com.", "Use um domínio como studio.example.com.");
            if (site && latest.some(item => item.site === site))
                return say("Remove this site’s favorite first.", "Remova primeiro o favorito deste site.");
            if (latest.some(item => item.task === task && item.project === project && (item.site || "") === site))
                return say("Already saved.", "Já está nos favoritos.");
            if (latest.length >= maxFavorites) return say("Remove a favorite first.", "Remova um favorito primeiro.");
            latest.unshift(site ? {task,project,site} : {task,project});
        } else {
            if (!selected || selected.task !== latest[index]?.task || selected.project !== latest[index]?.project || selected.site !== latest[index]?.site) {
                showFavorites(latest);
                return say("Favorites changed. Choose again.", "Os favoritos mudaram. Escolha novamente.");
            }
            if (action === "use") {
                field("task").value = selected.task;
                field("project").value = selected.project;
                field("favorites").open = false;
                field("task").focus();
                return say("Review before starting.", "Revise antes de iniciar.");
            }
            latest.splice(index,1);
        }
        if (latest.length) await pairStore.set({timerFavorites:latest});
        else await pairStore.remove("timerFavorites");
        const current = await pairStore.get(["timerKey","timerFavorites"]);
        if (!current.timerKey || current.timerKey !== saved.timerKey || !await authorized("websiteActivity")) {
            clearTimerFields();
            if (!current.timerKey || JSON.stringify(current.timerFavorites) === JSON.stringify(latest)) await pairStore.remove("timerFavorites");
            return await refreshPanel();
        }
        if (action === "save") field("favoriteSite").value = "";
        showFavorites(current.timerFavorites);
        if (action === "save") say("Saved in this browser.", "Salvo neste navegador.");
        else say("Favorite removed.", "Favorito removido.");
    } catch {
        say("Could not access favorites.", "Não foi possível acessar os favoritos.");
    } finally { favoriteBusy = false; }
}
for (const action of ["save","use","remove"]) field(action + "Favorite").onclick = () => favoriteAction(action);

async function refreshPanel() {
    const domainSlot = gecko ? "firefoxDomainKey" : "key";
    const saved = await pairStore.get(timerOnly ? ["timerKey","timerFavorites"] : [domainSlot,"timerKey","timerFavorites"]);
    let timerKey = saved.timerKey;
    let key = !timerOnly && saved[domainSlot];
    if (timerKey && !await authorized("websiteActivity")) timerKey = undefined;
    if (key && !await authorized("browsingActivity")) key = undefined;
    field("controls").hidden = !timerKey;
    if (timerKey && !client.extension?.inIncognitoContext) showFavorites(saved.timerFavorites);
    else clearTimerFields();
    field("work").open = timerOnly && !timerKey;
    if (timerOnly) return say(timerKey ? "Timer key saved" : "Timer off", timerKey ? "Chave salva" : "Cronômetro desconectado");
    field("domains").open = !timerKey && !key;
    const state = enabled => enabled ? (pt ? "chave salva" : "key saved") : (pt ? "desconectado" : "off");
    say("Timer " + state(timerKey) + " · Domains " + state(key),
        "Cronômetro " + state(timerKey) + " · Domínios " + state(key));
}

function pairing(slot, pair, forget) {
    field(pair).onclick = async () => {
        const key = field(slot).value.trim();
        if (!/^[A-Za-z0-9+/]{43}=$/.test(key)) return say("Invalid key", "Chave inválida");
        if (!await permit(slot === "key" ? "browsingActivity" : "websiteActivity")) return;
        if (slot === "timerKey") {
            await pairStore.remove("timerFavorites");
            clearTimerFields();
        }
        if (slot === "key" && gecko) {
            await pairStore.remove("key");
            await pairStore.set({firefoxDomainKey:key});
        } else {
            await pairStore.set({[slot]:key});
        }
        field(slot).value = "";
        await refreshPanel();
    };
    field(forget).onclick = async () => {
        if (slot === "key" && gecko) await pairStore.remove("firefoxDomainKey");
        if (slot === "timerKey") {
            clearTimerFields();
            await pairStore.remove("timerFavorites");
        }
        await pairStore.remove(slot);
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
        const type = path.match(/^\/(document|spreadsheets|presentation|forms|drawings)\/(?:u\/\d+\/)?d\/(?:e\/)?[\w-]+(?:\/|$)/)?.[1];
        if (type) return {document:"Google Docs", spreadsheets:"Google Sheets", presentation:"Google Slides", forms:"Google Forms", drawings:"Google Drawings"}[type];
    }
    if (host === "drive.google.com" && /^\/file\/d\/[\w-]+\/(?:view|preview)\/?$/.test(path)) return "Google Drive";
    if (host === "www.figma.com" || host === "figma.com") {
        const type = path.match(/^\/(design|file|proto|board)\/[\w-]{6,128}(?:\/[^/]*)?\/?$/)?.[1];
        if (type) return type === "board" ? "FigJam" : "Figma";
    }
    if (host === "miro.com" && /^\/app\/board\/[\w-]{6,128}={0,2}\/?$/.test(path)) return "Miro";
    if (host === "www.canva.com" && /^\/design\/[\w-]{6,128}\/(?:[\w-]+\/)?(?:edit|view)\/?$/.test(path)) return "Canva";
    if (/^[a-z0-9-]+\.atlassian\.net$/.test(host) &&
        /^\/wiki\/spaces\/[^/]+\/pages\/\d+(?:\/[^/]*)?\/?$/.test(path)) return "Confluence";
    // These services suggest a label only. Ignore fragments, query strings, workspace,
    // conversation IDs and message IDs. No title or document content is read.
    if (/^[a-z0-9-]+\.slack\.com$/.test(host) &&
        /^\/archives\/[CDG][A-Z0-9]{6,19}\/p\d{14,20}\/?$/.test(path)) return "Slack";
    if (host === "teams.microsoft.com" &&
        /^\/l\/message\/19(?::|%3a)[\w-]{6,180}(?:@|%40)(?:thread\.(?:tacv2|v2)|unq\.gbl\.spaces)\/\d{10,20}\/?$/i.test(path))
        return "Microsoft Teams";
    if (host === "mail.google.com" && /^\/mail\/(?:u\/\d+\/?)?$/.test(path)) return "Gmail";
    if (host === "chat.google.com" && /^\/(?:u\/\d+\/)?(?:app\/)?(?:room|dm|space)\/[\w-]+(?:\/[\w-]+){0,2}\/?$/.test(path))
        return "Google Chat";
    if (host === "calendar.google.com" &&
        /^\/calendar\/(?:u\/\d+\/)?r(?:\/(?:eventedit|day|week|month|agenda)(?:\/[\w-]+){0,3})?\/?$/.test(path))
        return "Google Calendar";
    if (["outlook.office.com","outlook.office365.com","outlook.live.com"].includes(host)) {
        if (/^\/mail\/(?:\d+\/)?(?:inbox|sentitems|drafts|deeplink)(?:\/|$)/i.test(path)) return "Outlook";
        if (/^\/calendar\/(?:\d+\/)?(?:view|item|deeplink)(?:\/|$)/i.test(path)) return "Outlook Calendar";
    }
    // Meeting links may include invitations. Never copy a meeting code, tenant or passcode.
    if (host === "meet.google.com" && /^\/[a-z]{3}-[a-z]{4}-[a-z]{3}\/?$/.test(path)) return "Google Meet";
    if (/^(?:[a-z0-9-]+\.)?zoom\.us$/.test(host) && /^\/j\/\d{9,11}\/?$/.test(path)) return "Zoom";
    if (host === "teams.microsoft.com" && /^\/l\/meetup-join\/[^/]+\/\d+\/?$/.test(path)) return "Microsoft Teams";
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

// Only a user-requested draft can match a custom site. Never collect domains into favorites.
function siteFavorite(raw, saved) {
    if (!saved || client.extension?.inIncognitoContext) return;
    let url;
    try { url = new URL(raw); } catch { return; }
    if (url.protocol !== "https:" || url.username || url.password || url.port) return;
    const matches = readFavorites(saved).filter(item => item.site === url.hostname);
    if (matches.length === 1) return matches[0];
}

async function timerTab(withSites = false) {
    if (!await authorized("websiteActivity")) {
        say("Pair the timer again in Firefox.", "Pareie o cronômetro novamente no Firefox.");
        return;
    }
    const revision = pairingRevision;
    const {timerKey,timerFavorites} = await pairStore.get(withSites ? ["timerKey","timerFavorites"] : "timerKey");
    const win = await client.windows.getLastFocused({populate:true}).catch(() => null);
    const tab = win?.tabs?.find(item => item.active === true);
    if (revision === pairingRevision && timerKey && win?.focused === true && win.incognito === false && tab?.incognito === false &&
        tab.windowId === win.id && /^https?:\/\//i.test(tab.url || "")) return {tab,timerKey,sites:withSites ? timerFavorites : undefined};
    say("Use a regular web tab with the timer paired.", "Use uma aba comum da web com o cronômetro pareado.");
}

async function suggest(expectedTab) {
    try {
        const context = await timerTab(true);
        if (!context || (expectedTab !== undefined && expectedTab !== context.tab.id)) return;
        if (expectedTab !== undefined && field("task").value) return;
        const reference = taskReference(context.tab.url);
        if (!reference) {
            const match = siteFavorite(context.tab.url,context.sites);
            if (match) {
                if (field("task").value || field("project").value)
                    return say("Clear the draft to use this site’s favorite.", "Limpe o rascunho para usar o favorito deste site.");
                field("task").value = match.task;
                field("project").value = match.project;
                return say("Review the site favorite before starting.", "Revise o favorito do site antes de iniciar.");
            }
        }
        if (!reference) return say("No supported work page on this tab.", "Nenhuma página de trabalho reconhecida nesta aba.");
        const input = field("task");
        const current = input.value.trim();
        const next = current === reference || current.startsWith(reference + " ") ? current :
            [reference,current].filter(Boolean).join(" ");
        if (next.length > 200) return say("Shorten the task first.", "Encurte a tarefa primeiro.");
        input.value = next;
        say("Review the task before starting.", "Revise a tarefa antes de iniciar.");
    } catch { say("Tab unavailable.", "Aba indisponível."); }
}
field("reference").onclick = async () => {
    if (await permit("browsingActivity")) await suggest();
};

async function menuDraft() {
    if (!timerOnly || !globalThis.chronaMenu) return;
    try {
        const win = await client.windows.getLastFocused();
        if (!win.focused || win.incognito !== false) return;
        const slot = "draft:" + win.id;
        const draft = (await client.storage.session.get(slot))[slot];
        if (!draft) return;
        await client.storage.session.remove(slot);
        const age = Date.now() - draft.time;
        if (Number.isInteger(draft.tab) && age >= 0 && age <= 5000 && !field("controls").hidden) {
            if (await authorized("browsingActivity")) await suggest(draft.tab);
            else say("Choose Suggest task to enable references.", "Escolha Sugerir tarefa para habilitar referências.");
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
    if (!await authorized("websiteActivity")) return;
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
if (!timerOnly) pairing("key","pair","forget");
pairing("timerKey","pairTimer","forgetTimer");
client.storage.onChanged?.addListener(changes => {
    if (changes.timerKey) {
        pairingRevision++;
        clearTimerFields();
        refreshPanel().catch(() => { field("controls").hidden = true; });
    }
});
refreshPanel().then(menuDraft);
