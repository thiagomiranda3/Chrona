const assert = require("node:assert/strict");
const fs = require("node:fs");
const vm = require("node:vm");
const { webcrypto, randomBytes, createDecipheriv } = require("node:crypto");
const {spawnSync}=require("node:child_process");
const on = {addListener(){}};
const key = randomBytes(32);
const tab = {active:true, incognito:false,windowId:3, url:"https://news.example.org/path?token=secret"};
const win = {tabs:[tab],focused:true,incognito:false,id:3};
const packets=[];
const browser={
    tabs:{onActivated:on,onUpdated:on},
    storage:{onChanged:on,local:{get: async()=>({key:key.toString("base64")})}},
    windows:{getLastFocused:async()=>win,onFocusChanged:on},
    runtime:{getURL:()=>"moz-extension://example",sendNativeMessage:async(id,message)=>packets.push(message)}
};
const env={browser,crypto:webcrypto,URL,atob,btoa,TextEncoder,Uint8Array,setTimeout(){},clearTimeout(){}};
vm.runInNewContext(fs.readFileSync("Browser/background.js","utf8"),env);
(async()=>{
    const chromium = process.argv[4];
    if (!chromium) for (const [update,expected] of [
        [{}, "news.example.org"],[{incognito:true},""],[{incognito:undefined},""],
        [{incognito:false,url:"file:///tmp/data"},""],[{url:"https://example.com",active:false},""]
    ]){
        Object.assign(tab,update);
        await env.publish();
        const message=packets.pop();
        const data=Buffer.from(message.packet,"base64");
        const reader=createDecipheriv("aes-256-gcm",key,data.subarray(0,12));
        reader.setAuthTag(data.subarray(-16));
        const decoded=JSON.parse(Buffer.concat([reader.update(data.subarray(12,-16)),reader.final()]));
        assert.deepEqual(Object.keys(decoded).sort(),["app","host","timestamp"]);
        assert.equal(decoded.host,expected);
        if(expected){
            const json=Buffer.from(JSON.stringify(message));
            const size=Buffer.alloc(4);
            size.writeUInt32LE(json.length);
            const out=spawnSync(process.argv[2],["manifest","domains@chrona.local"],{input:Buffer.concat([size,json])});
            assert.equal(out.status,0);
            assert.equal(JSON.parse(out.stdout.subarray(4)).received,true);
        }
    }
    tab.active=true;
    assert.equal(env.hostname({...win,focused:false},tab),"");
    assert.equal(env.hostname({...win,incognito:true},tab),"");
    const fields = {};
    const element = id => fields[id] ||= {value:""};
    const document = {getElementById:element,documentElement:{},querySelectorAll:()=>[]};
    const timerKey = randomBytes(32);
    const settings = {timerKey:timerKey.toString("base64")};
    const relay = [];
    let destination;
    const api = {...browser, storage:{local:{
        get:async()=>settings,set:async data=>Object.assign(settings,data),remove:async slot=>delete settings[slot]
    }},runtime:{...browser.runtime,sendNativeMessage:async(id,msg)=>{destination=id;relay.push(msg);return {received:true}}}};
    if(chromium) api.runtime.getURL = () => "chrome-extension://" + "b".repeat(32) + "/";
    vm.runInNewContext(fs.readFileSync(process.argv[3] || "Browser/options.js","utf8"),
        {...env,browser:chromium ? undefined : api,chrome:chromium ? api : undefined,
            document,navigator:{language:"pt-BR"}});
    element("task").value="Desenho"; element("project").value="Design";
    for (const change of [{incognito:true},{incognito:undefined},{incognito:false,url:"file:///tmp/skip"}]){
        Object.assign(tab,change);
        await element("start").onclick();
        assert.equal(relay.length,0);
    }
    tab.url="https://example.org/confidential";tab.title="Private";
    for (const action of ["start","stop"]){
        await element(action).onclick();
        const msg=relay.pop();
        assert.ok(msg.packet.startsWith("timer."));
        const payload=Buffer.from(msg.packet.slice(6),"base64");
        const open=createDecipheriv("aes-256-gcm",timerKey,payload.subarray(0,12));
        open.setAuthTag(payload.subarray(-16));
        const item=JSON.parse(Buffer.concat([open.update(payload.subarray(12,-16)),open.final()]));
        assert.deepEqual(Object.keys(item).sort(),["action","app","project","timestamp","title"]);
        assert.equal(item.title,action==="start"?"Desenho":"");
        assert.equal(item.project,action==="start"?"Design":"");
        assert.equal(item.action,action);
        assert.equal(item.app,chromium || "org.mozilla.firefox");
        assert.equal(destination, chromium ? "local.chrona.timer" : "local.chrona.domains");
        const raw = Buffer.from(JSON.stringify(msg));
        const size = Buffer.alloc(4);size.writeUInt32LE(raw.length);
        const args=chromium ? [api.runtime.getURL()] : ["manifest","domains@chrona.local"];
        const host=spawnSync(process.argv[2],args,{input:Buffer.concat([size,raw])});
        assert.equal(host.status,0);
        assert.equal(JSON.parse(host.stdout.subarray(4)).received,true);
        if(chromium) {
            const invalid = ["chrome-extension://a/",api.runtime.getURL()+"extra",api.runtime.getURL()+"\n"];
            for(const origin of invalid) {
                assert.equal(spawnSync(process.argv[2],[origin],{input:Buffer.concat([size,raw])}).status,1);
            }
            const nonTimer = Buffer.from(JSON.stringify({packet:msg.packet.slice(6)}));
            size.writeUInt32LE(nonTimer.length);
            assert.equal(spawnSync(process.argv[2],args,{input:Buffer.concat([size,nonTimer])}).status,1);
        }
    }
    assert.equal(settings.key,undefined);
    await element("forgetTimer").onclick();
    await element("start").onclick();
    assert.equal(relay.length,0);
    console.log(chromium || "Verified extension privacy, independent timer consent, encrypted messages and native Firefox framing");
})().catch(e=>{console.error(e);process.exitCode=1});
