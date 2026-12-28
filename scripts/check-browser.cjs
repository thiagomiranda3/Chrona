// Optional developer check. Uses Playwright's Chromium and a disposable home, with no native registration.
const {chromium} = require("playwright");
const {execFileSync} = require("node:child_process");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const {randomBytes} = require("node:crypto");

async function exercise(locale) {
    const home = fs.mkdtempSync(path.join(os.tmpdir(), "chrona-browser-"));
    const extension = path.join(home, "extension");
    let context;
    try {
        execFileSync("python3", ["scripts/chromium.py","build","chrome",extension,"--menu"]);
        context = await chromium.launchPersistentContext(path.join(home, "profile"), {
            channel:"chromium",headless:true,locale,
            env:{...process.env,HOME:home,CFFIXED_USER_HOME:home},
            args:["--disable-extensions-except="+extension,"--load-extension="+extension]
        });
        context.setDefaultTimeout(10000);
        const worker = context.serviceWorkers()[0] || await context.waitForEvent("serviceworker");
        const host = new URL(worker.url()).host;
        assert.match(host,/^[a-p]{32}$/);
        const panel = context.pages()[0];
        await panel.goto("chrome-extension://"+host+"/options.html");
        assert.equal(await panel.locator("html").getAttribute("lang"),locale === "pt-BR" ? locale : "en");
        assert.equal(await panel.locator("#domains").count(),0);
        assert.equal(await panel.locator("#controls").isVisible(),false);
        await panel.fill("#timerKey", "invalid");
        await panel.click("#pairTimer");
        assert.equal(await panel.locator("#controls").isVisible(),false);
        await panel.fill("#timerKey",randomBytes(32).toString("base64"));
        await panel.click("#pairTimer");
        await panel.locator("#controls").waitFor();
        await panel.reload();
        await panel.locator("#controls").waitFor();
        assert.equal(await panel.inputValue("#timerKey"),"");
        const site = await context.newPage();
        await site.route("https://example.test/**", r=>r.fulfill({contentType:"text/html",body:"<title>Private</title>"}));
        await site.goto("https://example.test/private?token=synthetic");
        await site.bringToFront();
        // There has been no activeTab gesture. The worker must not see the page URL.
        const visible = await worker.evaluate(async()=>{
            const [tab] = await chrome.tabs.query({active:true,lastFocusedWindow:true});
            return {url:!!tab.url,title:!!tab.title};
        });
        assert.deepEqual(visible,{url:false,title:false});
        await worker.evaluate(()=>chrome.action.openPopup());
        await panel.waitForFunction(()=>{
            const view = chrome.extension.getViews({type:"popup"})[0];
            return view?.document.getElementById("controls")?.hidden === false;
        });
        assert.equal(await panel.evaluate(()=>chrome.extension.getViews({type:"popup"})[0].document.getElementById("task").value),"");
        await panel.bringToFront();
        await panel.click("#work summary");
        await panel.click("#forgetTimer");
        await panel.locator("#controls").waitFor({state:"hidden"});
        assert.deepEqual(await worker.evaluate(()=>chrome.storage.local.get(null)),{});
        console.log("Chromium",locale,"verified menu worker, popup, activeTab isolation, local pairing and removal");
    } finally {
        await context?.close();
        fs.rmSync(home,{recursive:true,force:true});
    }
}
(async()=>{for(const locale of ["pt-BR","en-US"]) await exercise(locale)})()
    .catch(error=>{ console.error(error);process.exitCode=1; });
