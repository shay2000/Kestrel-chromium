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
    '--use-mock-keychain','--use-fake-device-for-media-stream','--remote-debugging-port='+port],{stdio:'ignore'});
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
      await test(client);
    } catch (error) {
      // Keep the first failure visible even if a modal prompt prevents quit.
      console.error('Site check failed:',error.message);
      execFileSync(root+'/ax',[String(child.pid),'native-keycode','53']);
      throw error;
    } finally { client.close(); }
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
      await verify(client,tokens);
    });
    profile.verifyBookmark();
    for (const site of sites) profile.history(site,true);
  }
  console.log('two_profile_seed_passed');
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
} finally {server.close();}
