// Optional Playwright check of the actual inline control in a Firefox document.
// Extension APIs are simulated here. Run test-chromium.py separately for packaging and menu checks.
const { firefox } = require("playwright");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const vm = require("node:vm");

async function exercise(context, pt) {
    const site = await context.newPage();
    site.setDefaultTimeout(6000);
    const url = "https://chrona-fixture.atlassian.net/browse/TEST-25";
    await site.route("**/*", route => route.request().url() === url
        ? route.fulfill({contentType:"text/html",body:"<!DOCTYPE html><title>Private fixture</title>"})
        : route.abort());
    await site.goto(url);
    await site.evaluate(()=>{
        window.messages = [];
        window.browser = {runtime:{sendMessage:async message=>{
            window.messages.push(message);
            return window.available;
        }}};
        window.available = true;
    });
    const fixture = {field:()=>({})};
    vm.runInNewContext(fs.readFileSync("Browser/chromium-inline.js","utf8"),fixture);
    for (let i = 0; i < 2; i++) assert.equal(await site.evaluate(fixture.mountChrona,pt),true);
    const host = site.locator("html > div");
    assert.equal(await host.count(),1);
    assert.equal(await host.evaluate(e=>e.shadowRoot),null);
    const box = await host.boundingBox();
    await site.mouse.click(box.x+25,box.y+box.height/2);
    assert.deepEqual(await site.evaluate(()=>messages),[{kind:"review"}]);
    await site.evaluate(()=>window.available=false);
    await site.keyboard.press("Enter");
    assert.deepEqual(await site.evaluate(()=>messages),[{kind:"review"},{kind:"review"}]);
    await site.keyboard.press("Tab");
    await site.keyboard.press("Space");
    assert.equal(await host.count(),0);
    assert.equal(await site.evaluate(fixture.mountChrona,pt),true);
    await site.reload();
    assert.equal(await host.count(),0);
    console.log("Firefox",pt ? "pt-BR" : "en-US","verified inline controls, keyboard, dismissal and reload with a simulated extension API");
}
(async()=>{
    const home = fs.mkdtempSync(path.join(os.tmpdir(),"chrona-firefox-"));
    let browser;
    try {
        // Create ordinary fixture folders before macOS provisions protected home folders.
        for (const name of ["Downloads","Library/Application Support","Library/Caches","Library/Preferences"]) {
            fs.mkdirSync(path.join(home,name),{recursive:true});
        }
        browser = await firefox.launch({headless:true,env:{...process.env,HOME:home,CFFIXED_USER_HOME:home}});
        for(const locale of ["pt-BR","en-US"]) {
            const context = await browser.newContext({locale});
            try { await exercise(context,locale==="pt-BR"); }
            finally { await context.close(); }
        }
    } finally {
        await browser?.close();
        await fs.promises.rm(home,{recursive:true,force:true,maxRetries:5,retryDelay:100});
    }
})().catch(error=>{console.error(error);process.exitCode=1});
