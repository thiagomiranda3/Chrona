// Optional developer check. Uses Playwright's Chromium and a disposable home, with no native registration.
const {chromium} = require("playwright");
const {execFileSync} = require("node:child_process");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const {randomBytes} = require("node:crypto");

async function exercise(locale, inline = false, documentPage = false, messagePage = false, sitePage = false) {
    const home = fs.mkdtempSync(path.join(os.tmpdir(), "chrona-browser-"));
    const extension = path.join(home, "extension");
    const origin = sitePage ? "https://studio.example.test" : messagePage ? "https://chrona-fixture.slack.com" : "https://chrona-fixture.atlassian.net";
    let context;
    try {
        execFileSync("python3", ["scripts/chromium.py","build","chrome",extension,inline ? "--inline" : "--menu"]);
        if (inline) {
            // Headless Chromium has no toolbar gesture. Grant only a synthetic, intercepted fixture origin
            // in this disposable copy. The generated package itself must have zero persistent site grants.
            const file = path.join(extension, "manifest.json");
            const manifest = JSON.parse(fs.readFileSync(file, "utf8"));
            assert.equal(manifest.host_permissions,undefined);
            manifest.host_permissions = [origin+"/*"];
            fs.writeFileSync(file,JSON.stringify(manifest));
        }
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
        await panel.fill("#task","Review <b>draft</b>");
        await panel.fill("#project","Design");
        await panel.click("#favorites summary");
        await panel.click("#saveFavorite");
        await panel.locator("#savedTasks").waitFor();
        await panel.reload();
        await panel.click("#favorites summary");
        assert.equal(await panel.locator("#favorite option").textContent(),"Review <b>draft</b> · Design");
        assert.equal(await panel.inputValue("#task"),"");
        await panel.click("#useFavorite");
        assert.equal(await panel.inputValue("#task"),"Review <b>draft</b>");
        assert.equal(await panel.inputValue("#project"),"Design");
        await panel.click("#favorites summary");
        await panel.click("#removeFavorite");
        await panel.locator("#savedTasks").waitFor({state:"hidden"});
        await panel.click("#saveFavorite");
        await panel.locator("#savedTasks").waitFor();
        await panel.reload();
        await panel.locator("#controls").waitFor();
        await panel.click("#work summary");
        await panel.fill("#timerKey",randomBytes(32).toString("base64"));
        await panel.click("#pairTimer");
        await panel.locator("#savedTasks").waitFor({state:"hidden"});
        assert.equal((await worker.evaluate(()=>chrome.storage.local.get(null))).timerFavorites,undefined);
        await panel.fill("#task","Another favorite");
        await panel.fill("#project","Design");
        await panel.click("#favorites summary");
        if (sitePage) {
            await panel.fill("#favoriteSite","https://studio.example.test/path");
            await panel.click("#saveFavorite");
            assert.equal(await panel.isVisible("#savedTasks"),false);
            await panel.fill("#favoriteSite","studio.example.test");
        }
        await panel.click("#saveFavorite");
        await panel.locator("#savedTasks").waitFor();
        await panel.reload();
        await panel.locator("#controls").waitFor();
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
        if (inline) {
            await site.route(origin+"/**",
                route=>route.fulfill({contentType:"text/html",body:"<title>Hidden</title><p>Sample</p>"}));
            const fixturePath = sitePage ? "/private" : messagePage ? "/archives/C12345678/p1234567890123456" : documentPage ? "/wiki/spaces/Hidden/pages/4242/Private+name" : "/browse/TEST-25";
            await site.goto(origin + fixturePath + "?hidden=1#private");
            await panel.evaluate(()=>document.querySelector("#pin").onclick());
            const pin = site.locator("html > div");
            assert.equal(await pin.count(),1,await panel.locator("#status").innerText());
            await panel.evaluate(()=>document.querySelector("#pin").onclick());
            assert.equal(await pin.count(),1);
            assert.equal(await pin.evaluate(e=>e.shadowRoot),null);
            const box = await pin.boundingBox();
            await site.mouse.click(box.x+30,box.y+box.height/2);
        } else {
            await worker.evaluate(()=>chrome.action.openPopup());
        }
        await panel.waitForFunction(()=>{
            const view = chrome.extension.getViews({type:"popup"})[0];
            return view?.document.getElementById("controls")?.hidden === false;
        });
        if (inline) {
            await panel.waitForFunction(expected =>
                chrome.extension.getViews({type:"popup"})[0]?.document.getElementById("task")?.value === expected,
                sitePage ? "Another favorite" : messagePage ? "Slack" : documentPage ? "Confluence" : "Jira TEST-25");
            if (sitePage) {
                assert.equal(await panel.evaluate(()=>chrome.extension.getViews({type:"popup"})[0].document.getElementById("project").value),"Design");
            }
            await site.bringToFront();
            await site.reload();
            assert.equal(await site.locator("html > div").count(),0);
        } else {
            assert.equal(await panel.evaluate(()=>chrome.extension.getViews({type:"popup"})[0].document.getElementById("task").value),"");
        }
        await panel.bringToFront();
        await panel.click("#work summary");
        await panel.click("#forgetTimer");
        await panel.locator("#controls").waitFor({state:"hidden"});
        assert.deepEqual(await worker.evaluate(()=>chrome.storage.local.get(null)),{});
        console.log("Chromium",locale,sitePage ? "site favorite" : messagePage ? "message fixture" : documentPage ? "document fixture" : inline ? "inline fixture" : "original package","verified menu worker, popup, activeTab isolation, local pairing and removal");
    } finally {
        await context?.close();
        fs.rmSync(home,{recursive:true,force:true});
    }
}
(async()=>{for(const locale of ["pt-BR","en-US"]) {await exercise(locale);await exercise(locale,true);await exercise(locale,true,true);await exercise(locale,true,false,true);await exercise(locale,true,false,false,true)}})()
    .catch(error=>{ console.error(error);process.exitCode=1; });
