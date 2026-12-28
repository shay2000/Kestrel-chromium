// Hosted runner only. Exercise the embedded browser's own WebUI controls.
// No recording devices, real profiles or raw site content in diagnostics.
import assert from 'node:assert/strict';
import {mkdtempSync,readFileSync,realpathSync,rmSync,writeFileSync} from 'node:fs';
import {execFileSync, spawn} from 'node:child_process';
import {once} from 'node:events';
import {createServer} from 'node:http';
import {createServer as createSecureServer} from 'node:https';
import {setTimeout as delay} from 'node:timers/promises';
import {randomUUID} from 'node:crypto';
import {fixtureProfile,checkPermissions,seedSite,checkSite} from './site-state.mjs';

assert.equal(process.env.RUNNER_ENVIRONMENT, 'github-hosted');
const root = process.argv[2];
assert.equal(root, process.env.RUNNER_TEMP + '/package');
const app = root + '/Kestrel.app';
const binary = execFileSync('plutil', ['-extract','CFBundleExecutable','raw',app+'/Contents/Info.plist'], {encoding:'utf8'}).trim();
const hits = new Map();
const requests = new Map();
const server = createServer((req, res) => {
  const url = 'http://'+req.headers.host+req.url;
  requests.set(url,(requests.get(url)||0)+1);
  if (req.url==='/post-once') {
    req.resume();
    res.setHeader('Content-Type','text/html; charset=utf-8');
    res.setHeader('Cache-Control','no-store');
    res.end(req.method==='POST'?'<title>Submitted once</title>':'<title>Unexpected GET</title>');
    return;
  }
  if (req.url==='/submit' && req.method==='POST') {
    let body = '';
    req.setEncoding('utf8');
    req.on('data',chunk=>{body+=chunk;});
    req.on('end',()=>{
      const valid = new URLSearchParams(body).get('draft')==='東京';
      console.log('fixture_post_utf8_valid',valid);
      res.writeHead(valid?303:400,valid?{Location:'/receipt'}:{});
      res.end();
    });
    return;
  }
  if (req.url==='/resource') {
    const site = 'http://'+req.headers.host;
    hits.set(site,(hits.get(site)||0)+1);
    res.setHeader('Cache-Control','public, max-age=7200');
    res.end('fixture');
    return;
  }
  res.setHeader('Content-Type','text/html; charset=utf-8');
  res.setHeader('Cache-Control','no-store');
  res.end('<title>Site test</title>Fixture');
});
server.listen(0,'127.0.0.1');
await once(server,'listening');
const sites = ['127.0.0.1','localhost'].map(host => 'http://' + host + ':' + server.address().port);

async function wait(label, test) {
  for (let count=0; count<60; count++) {
    const value = await test();
    if (value) return value;
    await delay(250);
  }
  throw Error('Timeout checking '+label);
}

async function connect(port, target=sites[0]+'/start') {
  const page = await wait('fixture page', async () => {
    const response = await fetch('http://127.0.0.1:'+port+'/json/list').catch(()=>null);
    return response && (await response.json()).find(p=>p.type==='page' && p.url===target);
  });
  const url = new URL(page.webSocketDebuggerUrl);
  assert.equal(url.host,'127.0.0.1:'+port);
  const ws = new WebSocket(url);
  await once(ws,'open');
  let id = 0;
  function call(method,params) {
    const serial = ++id;
    return new Promise((resolve,reject)=>{
      const timer = setTimeout(()=>reject(Error(method+' timed out')),10000);
      function receive(event) {
        const msg = JSON.parse(event.data);
        if (msg.id!==serial) return;
        clearTimeout(timer);
        ws.removeEventListener('message',receive);
        if (msg.error || msg.result.exceptionDetails) reject(Error('Failed '+method+' '+(msg.result?.exceptionDetails?.exception?.className || '')));
        else resolve(msg.result);
      }
      ws.addEventListener('message',receive);
      ws.send(JSON.stringify({id:serial,method,params}));
    });
  }
  const evaluate = async expression => (await call('Runtime.evaluate',{expression,awaitPromise:true,returnByValue:true})).result.value;
  async function navigate(url) {
    const result = await call('Page.navigate',{url});
    if (result.errorText) throw Error('Navigation '+result.errorText);
    await delay(800);
    await wait('navigation',()=>evaluate('location.href==='+JSON.stringify(url)+' && document.readyState==="complete"'));
  }
  async function crashFixture() {
    assert.equal(target,sites[1]+'/renderer-test');
    assert(await evaluate('location.href==='+JSON.stringify(target)));
    await call('Inspector.enable',{});
    let crashed = false;
    const observe = event=>{ if (JSON.parse(event.data).method==='Inspector.targetCrashed') crashed=true; };
    ws.addEventListener('message',observe);
    try {
      // A renderer cannot reply to its own termination command.
      ws.send(JSON.stringify({id:++id,method:'Page.crash',params:{}}));
      await wait('renderer exit notification',()=>crashed);
    } finally { ws.removeEventListener('message',observe); }
  }
  return {evaluate,navigate,call,crashFixture,close:()=>ws.close()};
}

async function launch(profile, test, extraArgs=[]) {
  const port = 18000 + Math.floor(Math.random()*10000);
  const child = spawn(app+'/Contents/MacOS/'+binary,['--kestrel-profile='+profile,'--kestrel-desktop-audit',
    '--use-mock-keychain','--use-fake-device-for-media-stream',...extraArgs,'--remote-debugging-port='+port],{stdio:'ignore'});
  const exited = once(child,'exit');
  try {
    await wait('startup',async()=>{
      assert.equal(child.exitCode,null);
      return fetch('http://127.0.0.1:'+port+'/json/list').catch(()=>false);
    });
    await delay(1500);
    execFileSync('open',['-a',app,sites[0]+'/start']);
    const client = await connect(port);
    try {
      const ax = (...args)=>JSON.parse(execFileSync(root+'/ax',[String(child.pid),...args],
        {encoding:'utf8',timeout:10000,maxBuffer:8*1024*1024}));
      const openPage = url=>{
        assert.equal(url,sites[1]+'/renderer-test');
        execFileSync('open',['-a',app,url]);
        return connect(port,url);
      };
      await test({...client,ax,openPage});
    } catch (error) {
      // Keep the first failure visible even if a modal prompt prevents quit.
      console.error('Site check failed:',error.message);
      execFileSync(root+'/ax',[String(child.pid),'native-keycode','53']);
      throw error;
    } finally { client.close(); }
  } finally {
    const timeout = setTimeout(()=>{
      console.error('Timed out waiting for browser to quit after',test.name || 'profile check');
      child.kill('SIGKILL');
    },15000);
    try {
      if (child.exitCode===null && child.signalCode===null)
        execFileSync(root+'/ax',[String(child.pid),'native-keycode','12','command']);
      const [code,signal] = await exited;
      assert.equal(code,0,'Expected clean browser shutdown, signal '+(signal || 'none'));
    } finally { clearTimeout(timeout); }
  }
}

const controls = `function all(node=document) {
  return [...node.querySelectorAll('*')].flatMap(e=>e.shadowRoot?[e,...all(e.shadowRoot)]:[e]);
}`;
const details = site=>'chrome://settings/content/siteDetails?site='+encodeURIComponent(site);
const clear = 'chrome://settings/clearBrowserData';

async function setPermissions({navigate,evaluate},site,value) {
  await navigate(details(site));
  // Site details renders its dropdowns before the asynchronous origin lookup.
  await delay(1600);
  for (const category of ['media-stream-camera','media-stream-mic','location','notifications']) {
    await wait('site setting '+category,()=>evaluate(`(()=>{
      ${controls}
      const permission=all().find(e=>e.matches('site-details-permission') &&
          e.category===${JSON.stringify(category)} && e.getClientRects().length);
      const select=permission?.shadowRoot?.querySelector('select');
      if (!select || select.disabled || ![...select.options].some(o=>o.value==='${value}')) return false;
      select.value='${value}';
      select.dispatchEvent(new Event('change',{bubbles:true}));
      return true;
    })()`));
    await delay(500);
  }
  await delay(800);
  await wait('settled site controls',()=>evaluate(`(()=>{
    ${controls}
    return ['media-stream-camera','media-stream-mic','location','notifications'].every(category=>
      all().some(e=>e.matches('site-details-permission') && e.category===category &&
        e.shadowRoot?.querySelector('select')?.value==='${value}'));
  })()`));
}

async function click(client,label,selector,match='true') {
  await wait(label,()=>client.evaluate(`(()=>{
    ${controls}
    const matches=all().filter(e=>e.matches(${JSON.stringify(selector)}) &&
      e.getClientRects().length && !e.disabled && (${match}));
    if (matches.length!==1) return false;
    matches[0].click();
    return true;
  })()`));
  await delay(400);
}

async function deleteData(client,range,cancel=false) {
  await client.navigate(clear);
  if (range==='all time') await click(client,'more ranges','#moreButton');
  await click(client,'range',range==='all time'?'.dropdown-item':'cr-chip.time-period-chip',
              'e.textContent.trim().toLowerCase()==='+JSON.stringify(range));
  const wanted = range==='all time' ? ['browsing_history','cookies','cache'] : ['browsing_history'];
  for (const change of [true,false]) {
    const ready=await client.evaluate(`(()=>{
      ${controls}
      const rows=all().filter(e=>e.matches('settings-checkbox') && e.getClientRects().length);
      const keys=${JSON.stringify(wanted)}.map(k=>'browser.clear_data.'+k);
      if (!keys.every(k=>rows.some(row=>row.pref?.key===k))) return false;
      for (const row of rows) {
        if (row.checked!==keys.includes(row.pref?.key)) {
          if (!${change}) return false;
          row.shadowRoot.querySelector('cr-checkbox').click();
        }
      }
      return true;
    })()`);
    assert(ready,'Unexpected data types in Chromium dialog');
    await delay(450);
  }
  await click(client,'dialog action',cancel?'#cancelButton':'#deleteButton');
  await wait('dialog dismissal',()=>client.evaluate(`(()=>{
    ${controls}
    return !all().some(e=>e.id==='deleteBrowsingDataDialog' && e.open);
  })()`));
}

// Only test denials, using Chromium synthetic devices in a disposable profile.
// Never accept a system prompt or request a display source.
async function verifyBlockedMedia(client) {
  for (const kind of ['audio','video']) {
    console.log('Checking blocked synthetic '+kind);
    const rejected = await client.evaluate(`(async()=>{
      try {
        const stream = await navigator.mediaDevices.getUserMedia({${kind}:true});
        stream.getTracks().forEach(track=>track.stop());
        return false;
      } catch(error) {
        return error.name==='NotAllowedError';
      }
    })()`);
    assert(rejected,'Expected browser denial for blocked synthetic '+kind);
  }
}

// Exercise the same Launch Services event sent by a link in another app.
// -W keeps a handle on this launch, and the debugger listener identifies its PID.
async function externalLinks(profile, control) {
  const port = 28000 + Math.floor(Math.random()*8000);
  const urls = ['/cold?q=one%20two','/warm','/pair-a','/pair-b'].map(path=>sites[0]+path);
  const child = spawn('/usr/bin/open',['-n','-W','-a',app,urls[0],'--args',
    '--kestrel-profile='+profile.id,'--kestrel-desktop-audit','--use-mock-keychain',
    '--remote-debugging-port='+port],{stdio:'inherit'});
  const exited = once(child,'exit');
  let pid;
  try {
    await wait('cold launch',async()=>{
      assert.equal(child.exitCode,null);
      return fetch('http://127.0.0.1:'+port+'/json/list').catch(()=>false);
    });
    pid = execFileSync('/usr/sbin/lsof',['-nP','-t','-iTCP:'+port,'-sTCP:LISTEN'],{encoding:'utf8'}).trim();
    assert.match(pid,/^\d+$/);
    assert.equal(execFileSync(root+'/ax',[pid,'benchmark-identity'],{encoding:'utf8'}).trim(),realpathSync(app));
    const targets = async()=> (await (await fetch('http://127.0.0.1:'+port+'/json/list')).json())
      .filter(p=>p.type==='page').map(p=>p.url);
    for (const [first,end] of [[0,1],[1,2],[2,4]]) {
      if (first) execFileSync('open',['-a',app,...urls.slice(first,end)]);
      await wait('external links '+end,async()=>{
        const pages = await targets();
        return urls.slice(0,end).every(url=>pages.includes(url));
      });
    }
    await delay(1500);
    const pages = await targets();
    for (const url of urls) {
      assert.equal(pages.filter(page=>page===url).length,1,'Duplicate tab');
      assert.equal(requests.get(url),1,'Duplicate or missing request for '+url);
    }
  } finally {
    if (/^\d+$/.test(pid)) execFileSync(root+'/ax',[pid,'native-keycode','12','command']);
    const timeout = setTimeout(()=>child.kill(),15000);
    try { assert.equal((await exited)[0],0); } finally { clearTimeout(timeout); }
  }
  for (const url of urls) {
    profile.history(sites[0],true,url);
    control.history(sites[0],false,url);
  }
  console.log('cold_warm_batched_links_and_profile_routing_passed');
}

// No microphone, camera, network signalling service or external ICE server.
// Require decoded moving frames at the remote end, not only codec advertising.
async function localMeeting({evaluate}) {
  const result = await evaluate(`(async()=>{
    const canvas = document.createElement('canvas');
    canvas.width = 320;
    canvas.height = 180;
    const paint = canvas.getContext('2d');
    let frame = 0;
    const timer = setInterval(()=>{
      paint.fillStyle = ++frame%2 ? '#bc064a' : '#0568cd';
      paint.fillRect(0,0,320,180);
    },75);
    const stream = canvas.captureStream(12);
    const sender = new RTCPeerConnection({iceServers:[]});
    const receiver = new RTCPeerConnection({iceServers:[]});
    const video = document.createElement('video');
    video.muted = true;
    video.autoplay = true;
    document.body.append(video);
    const errors = [];
    const candidates = [];
    const pending = [];
    try {
      for (const [from,to] of [[sender,receiver],[receiver,sender]]) {
        from.onicecandidate = ({candidate})=>{
          if (!candidate) return;
          candidates.push({type:candidate.type,mdns:candidate.address?.endsWith('.local')});
          const add = ()=>to.addIceCandidate(candidate).catch(e=>errors.push(e.name));
          if (to.remoteDescription) add();
          else pending.push(add);
        };
      }
      receiver.ontrack = e => { video.srcObject = e.streams[0]; };
      const track = stream.getVideoTracks()[0];
      const outbound = sender.addTrack(track,stream);
      const offer = await sender.createOffer();
      await sender.setLocalDescription(offer);
      await receiver.setRemoteDescription(offer);
      const answer = await receiver.createAnswer();
      await receiver.setLocalDescription(answer);
      await sender.setRemoteDescription(answer);
      await Promise.all(pending.map(add=>add()));
      let initial = null;
      for (let i=0;i<60;i++) {
        await new Promise(resolve=>setTimeout(resolve,100));
        const stats = await receiver.getStats();
        const inbound = [...stats.values()].find(r=>r.type==='inbound-rtp' && r.kind==='video');
        if (!(inbound?.framesDecoded >= 3 && video.videoWidth===320)) continue;
        if (initial===null) {
          initial = inbound.framesDecoded;
          const replacement = track.clone();
          stream.addTrack(replacement);
          await outbound.replaceTrack(replacement);
          track.stop();
        } else if (inbound.framesDecoded >= initial+6) {
          return {codec:stats.get(inbound.codecId)?.mimeType,decoded:inbound.framesDecoded,
            switched:outbound.track!==track && track.readyState==='ended',errors};
        }
      }
      return {state:receiver.connectionState,ice:receiver.iceGatheringState,candidates,errors};
    } finally {
      clearInterval(timer);
      stream.getTracks().forEach(track=>track.stop());
      sender.close();
      receiver.close();
      video.srcObject = null;
      video.remove();
    }
  })()`);
  console.log('loopback_call',JSON.stringify(result));
  return result;
}

// Use an untrusted, one-day certificate confined to this process. Never
// install a root, alter the keychain or override Chromium's certificate checks.
async function certificateDenial({call,navigate}) {
  const dir = mkdtempSync(root+'/loopback-tls-');
  let server;
  try {
    writeFileSync(dir+'/req.cnf', [
      '[req]', 'distinguished_name=subject', 'prompt=no', 'x509_extensions=local',
      '[subject]', 'CN=127.0.0.1', '[local]', 'subjectAltName=IP:127.0.0.1'
    ].join('\n')+'\n');
    execFileSync('/usr/bin/openssl',['req','-config',dir+'/req.cnf','-x509','-newkey','rsa:2048',
      '-nodes','-days','1','-keyout',dir+'/key','-out',dir+'/cert'],{stdio:'ignore'});
    let hits = 0;
    server = createSecureServer({key:readFileSync(dir+'/key'),cert:readFileSync(dir+'/cert')},
      (_,res)=>{ hits++; res.end('untrusted'); });
    server.listen(0,'127.0.0.1');
    await once(server,'listening');
    const url = 'https://127.0.0.1:'+server.address().port+'/untrusted';
    const result = await call('Page.navigate',{url});
    console.log('untrusted_navigation',result.errorText);
    assert.equal(result.errorText,'net::ERR_CERT_AUTHORITY_INVALID');
    await delay(1200);
    assert.equal(hits,0,'Untrusted HTTPS content received a request');
    await navigate(sites[0]+'/after-tls');
    assert.equal(requests.get(sites[0]+'/after-tls'),1);
    console.log('certificate_denial_and_safe_navigation_passed');
  } finally {
    server?.close();
    server?.closeAllConnections();
    rmSync(dir,{recursive:true,force:true});
  }
}

async function cancelRepost({evaluate,navigate,ax}) {
  // Drive Kestrel's real shortcut. DevTools reload has different POST rules.
  const reload = ()=>ax('native-keycode','15','command');
  const get = sites[0]+'/get-control';
  const post = sites[0]+'/post-once';
  await navigate(get);
  reload();
  await wait('reload shortcut on GET',()=>requests.get(get)===2);
  await wait('reloaded form',()=>evaluate('document.readyState==="complete"').catch(()=>false));
  await evaluate(`document.body.innerHTML='<form action="/post-once" method="post"><input name="test" value="once"></form>';
    document.querySelector('form').requestSubmit(); true`);
  await wait('POST response',()=>evaluate('document.title==="Submitted once"').catch(()=>false));
  await evaluate('window.unsavedDraft="keep"; true');
  reload();
  const promptVisible = ()=>ax('dump').some(row=>[row.AXTitle,row.AXValue,row.AXDescription]
    .some(text=>/resubmit|resend|send again|form resubmission/i.test(text)));
  const modal = await wait('form resubmission prompt',()=>{
    assert.equal(requests.get(post),1,'Reload repeated or replaced a POST without consent');
    return promptVisible();
  });
  ax('native-keycode','53');
  await wait('form resubmission prompt to close',()=>!promptVisible());
  await delay(1000);
  console.log('post_reload_result',JSON.stringify({observedPrompt:modal,requests:requests.get(post)}));
  assert.equal(requests.get(post),1,'Reload repeated or replaced a POST without consent');
  assert(await evaluate('location.pathname==="/post-once" && window.unsavedDraft==="keep"'));
  await navigate(sites[0]+'/after-cancel');
  assert.equal(requests.get(post),1);
  console.log('post_reload_escape_no_duplicate_passed');
}

async function cancelExternal({evaluate,call,ax,navigate}) {
  await navigate(sites[0]+'/external-link');
  const position = await evaluate(`(() => {
    document.body.innerHTML = '<a href="mailto:">Write a draft</a>';
    window.draft = 'unchanged';
    const rect = document.querySelector('a').getBoundingClientRect();
    return {x:rect.x+rect.width/2,y:rect.y+rect.height/2};
  })()`);
  const visible = ()=>ax('count','Open Link').count > 0;
  await evaluate("document.querySelector('a').click();true");
  await delay(500);
  assert(!visible(),'Programmatic click should not prompt');
  for (const type of ['mousePressed','mouseReleased']) {
    await call('Input.dispatchMouseEvent',{type,...position,button:'left',clickCount:1});
  }
  await wait('external link confirmation',visible);
  ax('native-keycode','53');
  await wait('external link dismissed',()=>!visible());
  assert(await evaluate('window.draft==="unchanged"'));
  assert.equal(requests.get(sites[0]+'/external-link'),1);
  console.log('external_link_cancel_without_navigation_passed');
}

async function rendererRecovery({evaluate,ax,openPage}) {
  // Two sites in two tabs. Only the foreground loopback fixture is stopped.
  const url = sites[1]+'/renderer-test';
  await evaluate('window.survivingDraft="keep"; true');
  const victim = await openPage(url);
  try {
    await wait('foreground fixture',()=>victim.evaluate(
      'document.visibilityState==="visible" && document.readyState==="complete" && document.title==="Site test"'));
    await victim.crashFixture();
    assert(await evaluate('window.survivingDraft==="keep"'));
    await delay(1000);
    assert.equal(requests.get(url),1,'Crashed page reloaded without user action');
    ax('native-keycode','15','command');
    await wait('recover renderer on explicit reload',()=>requests.get(url)===2);
    await wait('recovered document',()=>victim.evaluate(
      'document.readyState==="complete" && document.title==="Site test"').catch(()=>false));
    assert(await evaluate('window.survivingDraft==="keep"'));
    assert.equal(requests.get(url),2);
    console.log('isolated_renderer_reload_and_surviving_tab_passed');
  } finally { victim.close(); }
}

async function meetingReplay() {
  let fallback = false;
  await launch(fixtureProfile(root).id,async client=>{
    const result = await localMeeting(client);
    // Preserve evidence for the normal configuration. Only an isolated
    // discovery failure may use direct ICE. Decode and switch failures fail.
    fallback = result.state==='new' && result.ice==='complete' && result.errors.length===0 &&
      result.candidates.length>0 && result.candidates.every(c=>c.type==='host' && c.mdns);
    if (!fallback) {
      assert(result.decoded>=9 && result.switched && result.errors.length===0);
      console.log('default_discovery_video_passed');
    }
  });
  if (fallback) {
    console.log('default_discovery_unavailable_mdns');
    await launch(fixtureProfile(root).id,async client=>{
      const result = await localMeeting(client);
      assert(result.decoded>=9 && result.switched && result.errors.length===0);
      console.log('isolated_direct_candidates_video_passed');
    },['--allow-loopback-in-peer-connection','--disable-features=WebRtcHideLocalIpsWithMdns']);
  }
}

async function inputAndForm({call,evaluate}) {
  await evaluate(`document.body.innerHTML = '<form accept-charset="UTF-8" method="post" action="/submit"><input name="draft"></form>';
    document.querySelector('input').focus(); true`);
  await call('Input.imeSetComposition',{text:'とう',selectionStart:2,selectionEnd:2});
  assert(await evaluate("document.querySelector('input').value==='とう'"));
  await call('Input.insertText',{text:'東京'});
  assert(await evaluate("document.querySelector('input').value==='東京'"));
  await evaluate("document.querySelector('form').requestSubmit();true");
  await wait('POST redirect',()=>evaluate("location.pathname==='/receipt' && document.readyState==='complete'").catch(()=>false));
  await call('Page.reload',{ignoreCache:true});
  await wait('receipt reload',()=>requests.get(sites[0]+'/receipt')===2);
  assert.equal(requests.get(sites[0]+'/submit'),1);
  console.log('ime_commit_and_post_redirect_reload_passed');
}

async function pageControls({evaluate,call}) {
  const popup = await evaluate("window.open('/unrequested')===null");
  await delay(500);
  assert(popup && !requests.has(sites[0]+'/unrequested'),'Unexpected script popup');
  const media = await evaluate(`(async()=>{
    const video = document.createElement('video');
    const track = video.addTextTrack('captions','Fixture','en');
    track.mode = 'showing';
    track.addCue(new VTTCue(0,1,'Fixture'));
    const codecs = RTCRtpSender.getCapabilities('video').codecs.map(c=>c.mimeType);
    const player = ['video/webm; codecs="vp8"', 'video/mp4; codecs="avc1.42E01E"'].map(t=>video.canPlayType(t));
    const available = !!navigator.requestMediaKeySystemAccess;
    return {captions:track.cues[0].text==='Fixture',codecs,player,emeAPI:available};
  })()`);
  assert(media.captions && media.codecs.includes('video/VP8') && media.player[0]);
  console.log('popup_and_media_capabilities_passed',JSON.stringify(media));
  await call('Emulation.setEmulatedMedia',{features:[{name:'prefers-contrast',value:'more'}]});
  assert(await evaluate("matchMedia('(prefers-contrast: more)').matches"));
  await call('Emulation.setEmulatedMedia',{features:[]});
  await call('Network.enable',{});
  const network = offline=>call('Network.emulateNetworkConditions',
    {offline,latency:0,downloadThroughput:-1,uploadThroughput:-1});
  await network(true);
  try {
    assert(await evaluate("fetch('/offline').then(()=>false,()=>true)"));
    assert(!requests.has(sites[0]+'/offline'));
  } finally { await network(false); }
  assert(await evaluate("fetch('/offline').then(r=>r.ok)"));
  assert.equal(requests.get(sites[0]+'/offline'),1);
  console.log('contrast_and_network_recovery_passed');
}

async function documentChecks() {
  const {savePageCheck} = await import('./save-page-check.mjs');
  const {dropCheck} = await import('./drop-check.mjs');
  const {pdfCheck} = await import('./pdf-check.mjs');
  const errors = [];
  for (const test of [dropCheck, savePageCheck, pdfCheck]) {
    try { await launch(fixtureProfile(root).id,test); }
    catch (error) {
      console.error(test.name,error.message);
      errors.push(error);
    }
  }
  if (errors.length) throw new AggregateError(errors,'Document checks failed');
}

const primary = fixtureProfile(root);
const other = fixtureProfile(root);
const primaryData = sites.map(()=>randomUUID());
const otherData = sites.map(()=>randomUUID());
async function verify(client, tokens) {
  for (const [i,site] of sites.entries()) {
    await checkPermissions(client,site,'prompt');
    await checkSite(client,site,tokens[i],hits,true);
  }
}
async function siteChecks() {
  for (const [profile,tokens] of [[other,otherData],[primary,primaryData]]) {
    await launch(profile.id,async client=>{
      for (const [i,site] of sites.entries()) {
        await seedSite(client,site,tokens[i]);
        await delay(700);
      }
      await verify(client,tokens);
    });
    profile.verifyBookmark();
    for (const site of sites) profile.history(site,true);
  }
  console.log('two_profile_seed_passed');
  await externalLinks(primary,other);
  await launch(primary.id,async client=>{
    await pageControls(client);
    await inputAndForm(client);
  });
  for (const [target,control,tokens,controlTokens,index] of [
    [primary,other,primaryData,otherData,0],
    [other,primary,otherData,primaryData,1],
  ]) {
    const site=sites[index];
    await launch(target.id,async client=>{
      await setPermissions(client,site,'block');
      await checkPermissions(client,site,'denied');
      await checkPermissions(client,sites[1-index],'prompt');
    });
    await launch(control.id,client=>verify(client,controlTokens));
    await launch(target.id,async client=>{
      await checkPermissions(client,site,'denied');
      await verifyBlockedMedia(client);
      await setPermissions(client,site,'default');
      await checkPermissions(client,site,'prompt');
    });
    await launch(target.id,client=>verify(client,tokens));
    console.log('blocked_media_and_profile_isolation_passed',index);
  }
  console.log('permission_restart_reset_passed');
  await launch(primary.id,async client=>{
    await deleteData(client,'all time',true);
    await verify(client,primaryData);
    await client.navigate(details(sites[0]));
    await click(client,'one site','#clearStorage');
    await click(client,'confirm storage','#confirmClearStorage .action-button');
    await delay(1500);
    await checkSite(client,sites[0],null,hits,true);
    await checkSite(client,sites[1],primaryData[1],hits,true);
  });
  for (const site of sites) primary.history(site,true);
  primary.verifyBookmark();
  console.log('cancel_and_site_deletion_passed');

  if (process.env.AGE_FIXTURE==='true') {
    console.log('Waiting until the first visits fall outside the 15 minute interval');
    await delay(16*60*1000);
  }
  await launch(primary.id,async client=>{
    await seedSite(client,sites[0],primaryData[0],'/recent');
    await delay(800);
  });
  primary.history(sites[0],true,'/recent');
  await launch(primary.id,async client=>{
    await deleteData(client,'last 15 min');
    await verify(client,primaryData);
  });
  primary.history(sites[0],false,'/recent');
  for (const site of sites) primary.history(site,process.env.AGE_FIXTURE==='true');
  primary.verifyBookmark();
  console.log('history_range_passed',process.env.AGE_FIXTURE==='true'?'aged control':'recent only');
  await launch(primary.id,async client=>{
    await deleteData(client,'all time');
    for (const site of sites) await checkSite(client,site,null,hits,false);
  });
  for (const site of sites) primary.history(site,false);
  primary.verifyBookmark();
  await launch(other.id,client=>verify(client,otherData));
  other.verifyBookmark();
  for (const site of sites) other.history(site,true);
  console.log('all_time_and_untouched_profile_passed');
  // Collect independent failures on separate profiles, so e.g. a renderer
  // regression cannot mask a second POST or TLS regression.
  const errors = [];
  for (const test of [meetingReplay,certificateDenial,cancelRepost,cancelExternal,rendererRecovery]) {
    try {
      if (test===meetingReplay) await meetingReplay();
      else await launch(fixtureProfile(root).id,test);
    } catch (error) {
      console.error(test.name,error.message);
      errors.push(error);
    }
  }
  if (errors.length) throw new AggregateError(errors,'One or more isolated site checks failed');
}

try {
  if (process.env.DOCUMENTS_ONLY==='true') await documentChecks();
  else await siteChecks();
} finally {server.close();}
