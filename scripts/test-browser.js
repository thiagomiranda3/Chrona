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
    for (const [update,expected] of [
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
    console.log("Verified extension privacy checks, encrypted payloads and native Firefox framing");
})().catch(e=>{console.error(e);process.exitCode=1});
