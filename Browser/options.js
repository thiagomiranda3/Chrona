const field = document.querySelector("#key");
const showStatus = text => document.querySelector("#status").textContent = text;
browser.storage.local.get("key").then(({key}) => showStatus(key ? "Key saved" : "Disconnected"));
document.querySelector("#pair").onclick = async () => {
    const key = field.value.trim();
    if (!/^[A-Za-z0-9+/]{43}=$/.test(key)) return showStatus("Invalid pairing key");
    await browser.storage.local.set({key});
    field.value = "";
    showStatus("Key saved. Activate a public website to send a signal.");
};
document.querySelector("#forget").onclick = async () => {
    await browser.storage.local.remove("key");
    field.value = "";
    showStatus("Disconnected");
};
