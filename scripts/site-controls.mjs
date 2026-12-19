// Hosted runner only. Exercise the embedded browser's own WebUI controls.
// No recording devices, real profiles or raw site content in diagnostics.
import assert from 'node:assert/strict';
import {execFileSync, spawn} from 'node:child_process';
import {once} from 'node:events';
import {createServer} from 'node:http';
import {setTimeout as delay} from 'node:timers/promises';
import {randomUUID} from 'node:crypto';
import {fixtureProfile,checkPermissions,seedSite,checkSite} from './site-state.mjs';

assert.equal(process.env.RUNNER_ENVIRONMENT, 'github-hosted');
const root = process.argv[2];
assert.equal(root, process.env.RUNNER_TEMP + '/package');
const app = root + '/Kestrel.app';
const binary = execFileSync('plutil', ['-extract','CFBundleExecutable','raw',app+'/Contents/Info.plist'], {encoding:'utf8'}).trim();
const hits = new Map();
const server = createServer((req, res) => {
  if (req.url==='/resource') {
    const site = 'http://'+req.headers.host;
    hits.set(site,(hits.get(site)||0)+1);
    res.setHeader('Cache-Control','public, max-age=7200');
    res.end('fixture');
    return;
  }
  res.setHeader('Content-Type','text/html');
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

async function connect(port) {
  const page = await wait('fixture page', async () => {
    const response = await fetch('http://127.0.0.1:'+port+'/json/list').catch(()=>null);
    return response && (await response.json()).find(p=>p.type==='page' && p.url.startsWith(sites[0]+'/'));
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
  return {evaluate,navigate,close:()=>ws.close()};
}

async function launch(profile, test) {
  const port = 18000 + Math.floor(Math.random()*10000);
  const child = spawn(app+'/Contents/MacOS/'+binary,['--kestrel-profile='+profile,'--kestrel-desktop-audit',
    '--use-mock-keychain','--remote-debugging-port='+port],{stdio:'ignore'});
  const exited = once(child,'exit');
  try {
    await wait('startup',async()=>{
      assert.equal(child.exitCode,null);
      return fetch('http://127.0.0.1:'+port+'/json/list').catch(()=>false);
    });
    await delay(1500);
    execFileSync('open',['-a',app,sites[0]+'/start']);
    const client = await connect(port);
    try { await test(client); } finally { client.close(); }
  } finally {
    const timeout = setTimeout(()=>child.kill('SIGKILL'),15000);
    try {
      if (child.exitCode===null && child.signalCode===null)
        execFileSync(root+'/ax',[String(child.pid),'native-keycode','12','command']);
      const [code] = await exited;
      assert.equal(code,0,'Expected clean browser shutdown');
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
    await delay(250);
  }
}

async function inspect(client) {
  for (const address of [details(sites[0]),clear]) {
    await client.navigate(address);
    await delay(1600);
    // Diagnostic control identifiers only. Never record page or permission values.
    console.log(await client.evaluate(`(()=>{
      ${controls}
      return all().filter(e=>e.getClientRects().length && (e.matches('settings-checkbox,cr-button,cr-chip,cr-tab-box,cr-radio-button,cr-action-menu,cr-menu-selector,button,cr-icon-button,site-details,site-data,site-data-entry,cr-link-row') || /timeRange|timePeriod|clearStorage/i.test(e.id)))
        .map(e=>[e.tagName,e.id,e.className,e.matches('cr-chip')?e.textContent.trim():'',e.pref?.key||'',e.getRootNode().host?.id].join(':')).slice(-32)
    })()`));
  }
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
try {
  for (const [profile,tokens] of [[other,otherData],[primary,primaryData]]) {
    await launch(profile.id,async client=>{
      for (const [i,site] of sites.entries()) {
        await seedSite(client,site,tokens[i]);
        await delay(700);
      }
      if (profile===other) await inspect(client);
      await verify(client,tokens);
    });
    profile.verifyBookmark();
    for (const site of sites) profile.history(site,true);
  }
  console.log('two_profile_seed_passed');
  await launch(primary.id,async client=>{
    await setPermissions(client,sites[0],'block');
    await checkPermissions(client,sites[0],'denied');
    await checkPermissions(client,sites[1],'prompt');
  });
  await launch(other.id,client=>verify(client,otherData));
  await launch(primary.id,async client=>{
    await checkPermissions(client,sites[0],'denied');
    await setPermissions(client,sites[0],'default');
    await checkPermissions(client,sites[0],'prompt');
  });
  await launch(primary.id,client=>verify(client,primaryData));
  console.log('permission_restart_reset_passed');
} finally {server.close();}
