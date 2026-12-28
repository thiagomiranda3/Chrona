// Simulate the browser's page-menu gesture and verify the extension boundary without contacting a service.
const assert = require("node:assert/strict");
const fs = require("node:fs");
const vm = require("node:vm");
const path = require("node:path");
const source = file => fs.readFileSync(path.join(process.argv[2], file), "utf8");
const hooks = {};
const listener = key => ({addListener: handler => {hooks[key] = handler}});
const local = {timerKey: "sample"};
const session = {};
const tab = {id: 51, windowId: 16, active: true, incognito: false,
    url: "https://github.com/team/repo/issues/42?hidden=test", title:"Hidden"};
const win = {id:16, focused:true, incognito:false, tabs:[tab]};
const fields = {};
const field = name => fields[name] ||= {value:""};
let attempts = 0;
let unavailable = false;
const chrome = {
    permissions: {getAll:async()=>({data_collection:["websiteActivity","browsingActivity"]})},
    action: {openPopup: async ({windowId}) => {
        assert.equal(windowId, 16);
        attempts++;
        if (unavailable) throw Error("closed");
    }},
    i18n:{getUILanguage:()=> "pt-BR"},
    windows:{getLastFocused:async()=>win},
    contextMenus:{create: data=>{hooks.menu = data}, onClicked:listener("click")},
    runtime:{getURL:()=>"moz-extension://example",id:"local-fixture",onMessage:listener("review"),onInstalled:listener("install"), sendNativeMessage:async()=>assert.fail("Unexpected timer command")},
    storage:{local:{get:async()=>local},session:{
        set: async value=>Object.assign(session,value),get:async()=>session,remove:async name=>delete session[name]
    }}
};
const inlineFirefox = source("options.js").includes("globalThis.chronaSessionPairing = true;");
if (inlineFirefox) {
    chrome.storage.session.get = async name => typeof name === "string" && name.startsWith("draft:") ? session : local;
    chrome.storage.local = {};
}
const menu = {menuItemId:"chrona-review-task",frameId:0};
const click = (change={})=>hooks.click(menu,{...tab,...change});
(async()=>{
    const firefox = !!JSON.parse(source("manifest.json")).browser_specific_settings;
    const api = firefox ? {browser:chrome} : {chrome};
    vm.runInNewContext(source("menu.js"),api);
    hooks.install();
    assert.equal(hooks.menu.id,menu.menuItemId);
    assert.equal(hooks.menu.documentUrlPatterns.join(),"https://*/*");
    assert.ok(hooks.menu.title.includes("Revisar"));
    await hooks.click({...menu, frameId: 2},tab);
    await hooks.click({menuItemId:"other"},tab);
    for(const change of [{incognito:true},{incognito:undefined},{active:false},{id:-1},{windowId:undefined}])
        await click(change);
    assert.equal(attempts,0);
    unavailable=true;
    await click();
    assert.deepEqual(session,{});
    unavailable=false;
    const popup = {...(firefox ? {browser:chrome} : {chrome}), URL, navigator:{language:"en"},document:{getElementById:field}};
    const open = async () => {
        vm.runInNewContext(source("options.js"), {...popup});
        await new Promise(resolve=>setImmediate(resolve));
    };
    await click();
    assert.deepEqual(Object.keys(session["draft:16"]).sort(),["tab","time"]);
    await open();
    assert.equal(field("task").value,"GitHub #42");
    assert.deepEqual(session,{});
    field("task").value="";
    await open();
    assert.equal(field("task").value,"");
    await click({id:99});
    await open();
    assert.equal(field("task").value,"");
    await click();
    session["draft:16"].time -= 6000;
    await open();
    assert.equal(field("task").value,"");
    await click();
    field("task").value="My own draft";
    await open();
    assert.equal(field("task").value,"My own draft");
    field("task").value="";
    await click();
    delete local.timerKey;
    await open();
    assert.equal(field("task").value,"");
    assert.deepEqual(session,{});
    if (JSON.parse(source("manifest.json")).permissions.includes("scripting")) {
        assert.equal(typeof hooks.review,"function");
        local.timerKey = "sample";
        await open();
        let pinned = 0;
        chrome.scripting = {executeScript:async info=>{
            assert.equal(info.target.tabId,tab.id);
            assert.equal(info.world,"ISOLATED");
            assert.equal(info.args.length,1);
            assert.equal(typeof info.args[0],"boolean");
            assert.equal(info.func.name,"mountChrona");
            pinned++;
            return [{result:true}];
        }};
        let locked = 0;
        if (firefox) {
            assert.ok(inlineFirefox);
            chrome.permissions.request = async()=>false;
            await field("pin").onclick();
            assert.equal(pinned,0);
            chrome.permissions.request = async flags=>flags.data_collection.join() === "browsingActivity";
        } else {
            chrome.storage.local.setAccessLevel = async data=>{assert.equal(data.accessLevel,"TRUSTED_CONTEXTS");locked++};
        }
        tab.incognito=true;
        await field("pin").onclick();
        assert.equal(pinned,0);
        tab.incognito=false;
        await field("pin").onclick();
        assert.equal(pinned,1,field("status").textContent);
        assert.equal(locked,firefox ? 0 : 1);
        const sender = {id:chrome.runtime.id, frameId:0, url:tab.url, tab};
        const count = attempts;
        for (const change of [{id:"other"},{frameId:2},{url:"https://other.example"},{tab:undefined}]) {
            const ret = hooks.review({kind:"review"}, {...sender,...change}, ()=>assert.fail("wrong sender"));
            assert.equal(ret,false);
        }
        assert.equal(hooks.review({kind:"start"},sender,()=>assert.fail("unexpected timer command")),false);
        assert.equal(attempts,count);
        const response = await new Promise(resolve=>hooks.review({kind:"review"},sender,resolve));
        assert.equal(response,true);
        assert.equal(attempts,count+1);
        local.timerKey = "sample";
        await open();
        assert.equal(field("task").value,"GitHub #42");
        assert.deepEqual(session,{});
    } else assert.equal(hooks.review,undefined);
    console.log("Verified optional page menu, private tab rejection and one-use task suggestion");
})().catch(error=>{console.error(error);process.exitCode=1});
