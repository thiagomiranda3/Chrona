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

async function timer(action) {
    const {timerKey} = await client.storage.local.get("timerKey");
    const win = await client.windows.getLastFocused({populate:true}).catch(() => null);
    const tab = win?.tabs?.find(item => item.active === true);
    if (!timerKey || win?.focused !== true || win.incognito !== false || tab?.incognito !== false ||
        tab.windowId !== win.id || !/^https?:\/\//i.test(tab.url || "")) {
        return say("Use a public web tab with the timer paired.", "Use uma aba pública da web com o cronômetro pareado.");
    }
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
refreshPanel();
