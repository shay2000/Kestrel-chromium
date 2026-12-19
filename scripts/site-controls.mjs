// Hosted runner only. Exercise the embedded browser's own WebUI controls.
// No recording devices, real profiles or raw site content in diagnostics.
import assert from 'node:assert/strict';
import {execFileSync, spawn} from 'node:child_process';
import {once} from 'node:events';
import {createServer} from 'node:http';
import {setTimeout as delay} from 'node:timers/promises';
import {randomUUID} from 'node:crypto';
import {writeFileSync} from 'node:fs';

assert.equal(process.env.RUNNER_ENVIRONMENT, 'github-hosted');
const root = process.argv[2];
assert.equal(root, process.env.RUNNER_TEMP + '/package');
const app = root + '/Kestrel.app';
const binary = execFileSync('plutil', ['-extract','CFBundleExecutable','raw',app+'/Contents/Info.plist'], {encoding:'utf8'}).trim();
const server = createServer((req, res) => {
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
    child.kill('SIGTERM');
    await exited;
  }
}

const controls = `function all(node=document) {
  return [...node.querySelectorAll('*')].flatMap(e=>e.shadowRoot?[e,...all(e.shadowRoot)]:[e]);
}`;
const details = site=>'chrome://settings/content/siteDetails?site='+encodeURIComponent(site);
const clear = 'chrome://settings/clearBrowserData';
try {
  await launch(randomUUID().toUpperCase(),async ({navigate,evaluate})=>{
    for (const address of [details(sites[0]),clear]) {
      await navigate(address);
      console.log(await evaluate(`(()=>{ ${controls}
        return all().filter(e=>e.getClientRects().length && e.matches('select,cr-button,cr-checkbox,cr-toggle,site-details-permission,settings-checkbox,cr-dialog,settings-dropdown-menu'))
          .map(e=>[e.tagName,e.id,e.category||'',e.getRootNode().host?.id].join(':'))
      })()`));
    }
  });
} finally {server.close();}
