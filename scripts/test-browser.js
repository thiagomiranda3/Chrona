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
let grants = ["websiteActivity", "browsingActivity"];
let revoked;
let domainsPaired = true;
const browser={
    permissions:{onRemoved:{addListener:f=>{revoked=f}},
        getAll:async()=>({data_collection:grants}),request:async({data_collection})=>grants.includes(data_collection[0])},
    tabs:{onActivated:on,onUpdated:on},
    storage:{onChanged:on,local:{get: async()=>({key:key.toString("base64"),firefoxDomainKey:domainsPaired ? key.toString("base64") : undefined})}},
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
    const element = id => fields[id] ||= {value:"",selectedIndex:0,appendChild(){},focus(){}};
    const document = {createElement:()=>({}),getElementById:element,documentElement:{},querySelectorAll:()=>[]};
    const timerKey = randomBytes(32);
    const settings = {timerKey:timerKey.toString("base64")};
    const relay = [];
    let destination;
    const api = {...browser, storage:{local:{
        get:async()=>settings,set:async data=>Object.assign(settings,data),remove:async slot=>delete settings[slot]
    }},runtime:{...browser.runtime,sendNativeMessage:async(id,msg)=>{destination=id;relay.push(msg);return {received:true}}}};
    if(chromium) api.runtime.getURL = () => "chrome-extension://" + "b".repeat(32) + "/";
    const popupSource = fs.readFileSync(process.argv[3] || "Browser/options.js","utf8");
    if (popupSource.includes("globalThis.chronaSessionPairing = true;")) {
        api.storage.session = api.storage.local;
        api.storage.local = {};
    }
    vm.runInNewContext(popupSource,
        {...env,browser:chromium ? undefined : api,chrome:chromium ? api : undefined,
            document,navigator:{language:"pt-BR"}});
    await new Promise(resolve=>setImmediate(resolve));
    element("task").value="Desenho"; element("project").value="Design";
    {
        for (let i=0; i<2; i++) await element("saveFavorite").onclick();
        assert.deepEqual(JSON.parse(JSON.stringify(settings.timerFavorites)),[{task:"Desenho",project:"Design"}]);
        element("task").value = "Different";
        element("project").value = "";
        await element("useFavorite").onclick();
        assert.equal(element("task").value,"Desenho");
        assert.equal(element("project").value,"Design");
        assert.equal(relay.length,0);
        await element("removeFavorite").onclick();
        assert.equal(settings.timerFavorites,undefined);
        for(let i=0;i<10;i++){
            element("task").value="Task " + i;
            await element("saveFavorite").onclick();
        }
        assert.equal(settings.timerFavorites.length,8);
        assert.equal(relay.length,0);
        await element("forgetTimer").onclick();
        assert.equal(settings.timerFavorites,undefined);
        assert.equal(element("task").value,"");
        element("timerKey").value=timerKey.toString("base64");
        await element("pairTimer").onclick();
        element("task").value="Desenho";
        element("project").value="Design";
    }
    for (const change of [{incognito:true},{incognito:undefined},{incognito:false,url:"file:///tmp/skip"}]){
        Object.assign(tab,change);
        await element("start").onclick();
        assert.equal(relay.length,0);
    }
    const draft = element("task");
    const suggest = () => element("reference").onclick();
    tab.title="Private title";
    tab.incognito=false;
    {
        const site = element("favoriteSite");
        for(const bad of ["http://work.example","work.example:444","work.example/path","user@work.example","*.example",
            "work..example","127.0.0.1","team.example?x=1","-bad.example","bad-.example","a".repeat(64)+".example"]){
            site.value=bad;
            await element("saveFavorite").onclick();
            assert.equal(settings.timerFavorites,undefined);
        }
        site.value="  WORK.Example ";
        await element("saveFavorite").onclick();
        assert.equal(site.value,"");
        assert.deepEqual(JSON.parse(JSON.stringify(settings.timerFavorites)),[{task:"Desenho",project:"Design",site:"work.example"}]);
        site.value="work.example";
        draft.value="Other";
        await element("saveFavorite").onclick();
        assert.equal(settings.timerFavorites.length,1);
        tab.url="https://work.example/private?code=secret";
        await suggest();
        assert.equal(draft.value,"Other");
        draft.value="";
        await suggest();
        assert.equal(draft.value,"");
        element("project").value="";
        for(const url of ["https://sub.work.example","https://work.example.test","http://work.example/",
            "https://user@work.example/","https://work.example:444/"]) {
            tab.url=url;
            await suggest();
            assert.equal(draft.value,"");
        }
        tab.url="https://work.example/private?code=secret";
        tab.incognito=true;
        await suggest();
        assert.equal(draft.value,"");
        tab.incognito=false;
        await suggest();
        assert.equal(draft.value,"Desenho");
        assert.equal(element("project").value,"Design");
        assert.equal(relay.length,0);
        await element("removeFavorite").onclick();
        assert.equal(settings.timerFavorites,undefined);
        site.value="github.com";
        await element("saveFavorite").onclick();
        draft.value="";
        element("project").value="";
        tab.url="https://github.com/org/repo/issues/25";
        await suggest();
        assert.equal(draft.value,"GitHub #25");
        assert.equal(element("project").value,"");
        await element("forgetTimer").onclick();
        assert.equal(settings.timerFavorites,undefined);
        assert.equal(site.value,"");
        element("timerKey").value=timerKey.toString("base64");
        await element("pairTimer").onclick();
        element("project").value="Design";
    }
    for (const [hostAndPath,id] of [
        ["github.com/org/app/issues/42","GitHub #42"], ["github.com/org/app/pull/28/files","GitHub PR #28"],
        ["gitlab.com/team/group/app/-/issues/7","GitLab #7"], ["gitlab.com/a/b/-/merge_requests/39","GitLab !39"],
        ["bitbucket.org/a/b/pull-requests/2","Bitbucket PR #2"], ["bitbucket.org/a/b/issues/9/title","Bitbucket #9"],
        ["team.atlassian.net/browse/PROJ-4","Jira PROJ-4"],["linear.app/example/issue/EN-88/private","Linear EN-88"],
        ["trello.com/c/abc123AB/private","Trello abc123AB"], ["app.clickup.com/t/213/PRO-19","ClickUp PRO-19"],
        ["app.asana.com/0/111/728/f","Asana 728"],["app.asana.com/1/34/project/88/task/77","Asana 77"],
        ["dev.azure.com/team/example/_workitems/edit/34","Azure DevOps #34"],
        ["demo.youtrack.cloud/issue/PRO-37/private","YouTrack PRO-37"],
        ["team.zendesk.com/agent/tickets/91","Zendesk #91"],
        ["app.shortcut.com/team/story/98/private","Shortcut #98"],
        ["team.monday.com/boards/73/pulses/156","monday.com #156"],
        ["secure.helpscout.net/conversation/789/123/","Help Scout #789"],
        ["3.basecamp.com/321/buckets/222/todos/123","Basecamp #123"],
        ["company.freshdesk.com/a/tickets/125","Freshdesk #125"],
        ["team.sentry.io/issues/987/","Sentry #987"],
        ["docs.google.com/drawings/d/private-ID_9/edit","Google Drawings"],
        ["drive.google.com/file/d/private-ID_9/view","Google Drive"],
        ["www.figma.com/design/privateKey/secret-project","Figma"],
        ["figma.com/proto/privateKey/preview","Figma"],
        ["www.figma.com/board/privateKey/brainstorm","FigJam"],
        ["miro.com/app/board/privateID_9=/","Miro"],
        ["www.canva.com/design/privateKey/edit","Canva"],
        ["www.canva.com/design/privateKey/grantCode/view","Canva"],
        ["example.atlassian.net/wiki/spaces/PRIVATE/pages/123456789/Internal+plan","Confluence"],
        ["chrona-fixture.slack.com/archives/C12345678/p1234567890123456","Slack"],
        ["teams.microsoft.com/l/message/19:privateTeam1234@thread.tacv2/1234567890123","Microsoft Teams"],
        ["teams.microsoft.com/l/message/19%3AprivateTeam%40unq.gbl.spaces/1234567890123","Microsoft Teams"],
        ["mail.google.com/mail/u/1/","Gmail"],
        ["chat.google.com/room/secretGroup/secretMessage","Google Chat"],
        ["chat.google.com/u/0/app/dm/secretChat","Google Chat"],
        ["calendar.google.com/calendar/r/eventedit","Google Calendar"],
        ["calendar.google.com/calendar/u/1/r/week/2027/3/21","Google Calendar"],
        ["outlook.office.com/mail/inbox/id/privateMessage","Outlook"],
        ["outlook.live.com/mail/0/drafts","Outlook"],
        ["outlook.office365.com/calendar/view/week","Outlook Calendar"],
        ["meet.google.com/abc-defg-hij","Google Meet"],
        ["zoom.us/j/12345678901","Zoom"], ["example.zoom.us/j/123456789","Zoom"],
        ["teams.microsoft.com/l/meetup-join/demo%40thread/0","Microsoft Teams"],
        ["docs.google.com/document/d/private-ID_9/edit","Google Docs"],
        ["docs.google.com/spreadsheets/u/0/d/private/edit","Google Sheets"],
        ["docs.google.com/presentation/d/private/present","Google Slides"],
        ["docs.google.com/forms/d/e/private/viewform","Google Forms"],
        ["airtable.com/app1234567890ABcd/tblPrivate/viwSecret","Airtable"],
        ["www.notion.so/team/Client-Name-0123456789abcdef0123456789abcdef","Notion"],
        ["demo.notion.site/0123456789abcdef0123456789abcdef","Notion"]
    ]) {
        draft.value="Review";
        tab.url="https://" + hostAndPath + "?q=secret#private";
        await suggest();
        await suggest();
        assert.equal(draft.value,id+" Review");
        assert.equal(relay.length,0);
    }
    draft.value="Desenho";
    for (const raw of ["https://github.com.example/org/app/issues/42","https://foo@github.com/org/app/issues/42",
        "https://team.atlassian.net.evil.test/browse/PROJ-4","http://github.com/org/app/issues/42",
        "https://app.clickup.com/t/private%20name", "https://github.com/org/app/issues/42/extra",
        "https://airtable.com/shr1234567890ABcd", "https://docs.google.com/document/create",
        "https://www.figma.com.example/design/privateKey/title", "https://figma.com/files/recent",
        "https://miro.com/app/dashboard", "https://www.canva.com/design/create",
        "https://company.slack.com.invalid/archives/C12345678/p1234567890123456",
        "https://slack.com/archives/C12345678/p1234567890123456", "https://company.slack.com/archives/C12345678",
        "https://teams.microsoft.com/l/message/19:privateTeam@thread.tacv2/secret",
        "https://mail.google.com/mail/feed/atom", "https://chat.google.com/settings",
        "https://calendar.google.com/calendar/r/settings", "https://calendar.google.com.example/calendar/r/week",
        "https://outlook.office.com/mail/settings", "https://outlook.office.com.example/mail/inbox",
        "https://meet.google.com/landing", "https://drive.google.com/drive/u/0/home",
        "https://example.zoom.us/profile", "https://zoom.us/j/1234", "https://example.zoom.us.test/j/123456789",
        "https://teams.microsoft.com/l/chat/0/0", "https://example.atlassian.net/wiki/spaces/S/pages/private",
        "https://www.notion.so/settings", "https://notion.so.example/0123456789abcdef0123456789abcdef",
        "https://secure.helpscout.net/conversation/10/secret", "https://team.freshdesk.com/a/tickets/private",
        "https://docs.google.com.other/document/d/private/edit","https://example.com/?next=github.com/org/app/issues/9"]) {
        tab.url=raw;
        await suggest();
        assert.equal(draft.value,"Desenho");
    }
    tab.url="https://github.com/org/app/issues/42";
    for(const flags of [{incognito:true},{incognito:undefined},{incognito:false,active:false}]) {
        Object.assign(tab,flags);
        await suggest();
        assert.equal(draft.value,"Desenho");
    }
    tab.active=true;
    draft.value="X".repeat(196);
    await suggest();
    assert.equal(draft.value.length,196);
    assert.equal(relay.length,0);
    draft.value="Desenho";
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
    if (!chromium && process.argv[3]) {
        let revokeTimer;
        const removed = [];
        const storage = {remove:async names=>removed.push([...names])};
        const source = require("node:path").join(require("node:path").dirname(process.argv[3]),"revoke.js");
        vm.runInNewContext(fs.readFileSync(source,"utf8"),{browser:{
            permissions:{onRemoved:{addListener:fn=>{revokeTimer=fn}}},
            storage:{local:storage,session:storage}
        }});
        await revokeTimer({data_collection:["browsingActivity"]});
        assert.equal(removed.length,0);
        await revokeTimer({data_collection:["websiteActivity"]});
        assert.deepEqual(removed,[["timerKey","timerFavorites"],["timerKey","timerFavorites"]]);
    }
    if (!chromium) {
        domainsPaired = false;
        await env.publish();
        assert.equal(packets.length,0);
        domainsPaired = true;
        grants = [];
        await element("start").onclick();
        assert.equal(relay.length,0);
        await env.publish();
        assert.equal(packets.length,0);
        await element("forgetTimer").onclick();
        element("timerKey").value=timerKey.toString("base64");
        await element("pairTimer").onclick();
        assert.equal(settings.timerKey,undefined);
        grants = ["websiteActivity"];
        await element("pairTimer").onclick();
        assert.equal(settings.timerKey,timerKey.toString("base64"));
        tab.url="https://github.com/team/demo/issues/42";
        draft.value="";
        await suggest();
        assert.equal(draft.value,"");
        const removed=[];
        browser.storage.local.remove=async name=>removed.push(name);
        revoked({data_collection:["websiteActivity","browsingActivity"]});
        assert.deepEqual(removed,["firefoxDomainKey","key","timerKey","timerFavorites"]);
        if (!process.argv[3]) {
            element("key").value=key.toString("base64");
            await element("pair").onclick();
            assert.equal(settings.firefoxDomainKey,undefined);
            grants = ["browsingActivity"];
            await element("pair").onclick();
            assert.equal(settings.firefoxDomainKey,key.toString("base64"));
            assert.equal(settings.key,undefined);
            await element("forget").onclick();
            assert.equal(settings.firefoxDomainKey,undefined);
        }
    }
    assert.equal(settings.key,undefined);
    await element("forgetTimer").onclick();
    await element("start").onclick();
    assert.equal(relay.length,0);
    console.log(chromium || "Verified extension privacy, independent timer consent, encrypted messages and native Firefox framing");
})().catch(e=>{console.error(e);process.exitCode=1});
