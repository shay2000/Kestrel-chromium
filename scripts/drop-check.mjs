// Exercise Chromium's drag pipeline with disposable files only. This is a
// renderer drop test, separate from native Finder and file-picker coverage.
import assert from 'node:assert/strict';
import {once} from 'node:events';
import {mkdtempSync,rmSync,writeFileSync} from 'node:fs';
import {createServer} from 'node:http';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {setTimeout as delay} from 'node:timers/promises';

const pair = new Map([
  ['Résumé 東京.txt',Buffer.from('First test file\0\n')],
  ['مرحبا 🪶.txt',Buffer.from('Second test file\n東京')],
]);
const decoy = 'Unselected.txt';

const page = `<!doctype html><meta charset="utf-8"><title>Local drop test</title>
<style>main { position:fixed; inset:10%; background:#edf5f7; font:24px system-ui; }</style>
<main>Drop two attachments here</main>
<script>
const target = document.querySelector('main');
const expected = ${JSON.stringify([...pair.keys()])};
window.report = {enters:0,overs:0,drops:0,status:'ready'};
for (const type of ['dragenter','dragover']) {
  target.addEventListener(type,event=>{
    event.preventDefault();
    if (!event.isTrusted || !event.dataTransfer.types.includes('Files')) return;
    report[type==='dragenter'?'enters':'overs']++;
    event.dataTransfer.dropEffect = 'copy';
  });
}
target.addEventListener('drop',async event=>{
  event.preventDefault();
  report.drops++;
  if (!event.isTrusted) return;
  const files = [...event.dataTransfer.files];
  const names = files.map(file=>file.name.normalize('NFC'));
  if (files.length!==expected.length || !expected.every(name=>names.includes(name))) {
    report.status = 'rejected';
    return;
  }
  report.status = 'sending';
  for (const [index,file] of files.entries()) {
    const response = await fetch('/receive?name='+encodeURIComponent(names[index]),{method:'POST',body:file});
    if (!response.ok) { report.status='failed'; return; }
  }
  report.status = 'received';
});
</script>`;

export async function dropCheck({evaluate,call,navigate}) {
  const folder = mkdtempSync(join(tmpdir(),'kestrel-drop-'));
  const posts = [];
  const server = createServer((req,res)=>{
    const url = new URL(req.url,'http://127.0.0.1');
    if (req.method==='GET' && url.pathname==='/drop') {
      res.writeHead(200,{'Content-Type':'text/html; charset=utf-8','Cache-Control':'no-store'});
      return res.end(page);
    }
    if (req.method!=='POST') { res.writeHead(404); return res.end(); }
    const name = url.searchParams.get('name');
    const expected = pair.get(name);
    posts.push(name);
    if (url.pathname!=='/receive' || !expected || req.headers['content-length']!==String(expected.length)) {
      req.resume();
      res.writeHead(400);
      return res.end();
    }
    const chunks = [];
    req.on('data',chunk=>chunks.push(chunk));
    req.on('end',()=>{
      res.writeHead(Buffer.concat(chunks).equals(expected)?204:400);
      res.end();
    });
  });
  try {
    for (const [name,data] of pair) writeFileSync(join(folder,name),data);
    writeFileSync(join(folder,decoy),'Decoy must not be uploaded');
    server.listen(0,'127.0.0.1');
    await once(server,'listening');
    const url = 'http://127.0.0.1:'+server.address().port+'/drop';
    await navigate(url);
    const [first,second] = pair.keys();
    async function drag(names,cancel=false) {
      const point = await evaluate(`(()=>{
        const x = Math.floor(innerWidth/2), y = Math.floor(innerHeight/2);
        return location.href===${JSON.stringify(url)} && document.elementFromPoint(x,y)===document.querySelector('main')
          ? {x,y} : null;
      })()`);
      assert(point,'Local drop zone is not visible');
      const data = {items:[],files:names.map(name=>join(folder,name)),dragOperationsMask:1};
      for (const type of ['dragEnter','dragOver',cancel?'dragCancel':'drop']) {
        await call('Input.dispatchDragEvent',{type,...point,data});
      }
    }
    await drag([first,second],true);
    await delay(250);
    const cancelled = await evaluate('window.report');
    assert(cancelled.enters && cancelled.overs && !cancelled.drops && cancelled.status==='ready');
    assert.equal(posts.length,0,'Cancelled drag sent data');
    await drag([first,decoy]);
    const rejected = await evaluate('window.report');
    assert(rejected.drops===1 && rejected.status==='rejected');
    assert.equal(posts.length,0,'Decoy caused a partial upload');
    await drag([second,first]);
    for (let i=0;i<50;i++) {
      const state = await evaluate('window.report');
      assert.notEqual(state.status,'failed','Received file bytes differ');
      if (state.drops===2 && state.status==='received') {
        assert.deepEqual(posts.sort(),[first,second].sort());
        console.log('drop_cancel_decoy_and_unicode_pair_passed');
        return;
      }
      await delay(100);
    }
    throw Error('Timed out waiting for dropped files');
  } finally {
    server.close();
    server.closeAllConnections();
    rmSync(folder,{recursive:true,force:true});
  }
}
