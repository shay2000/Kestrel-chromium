// Exercise Chromium's native save sheet against a local, static article.
import assert from 'node:assert/strict';
import {createServer} from 'node:http';
import {once} from 'node:events';
import {randomUUID} from 'node:crypto';
import {homedir} from 'node:os';
import {join} from 'node:path';
import {pathToFileURL} from 'node:url';
import {lstatSync, readFileSync} from 'node:fs';
import {setTimeout as delay} from 'node:timers/promises';

export async function savePageCheck({call,navigate,evaluate,ax}) {
  assert.equal(process.env.RUNNER_ENVIRONMENT,'github-hosted');
  const name = 'Kestrel-'+randomUUID();
  const marker = 'Meadow archive '+randomUUID();
  const server = createServer((req,res)=>{
    res.setHeader('Content-Type','text/html; charset=utf-8');
    res.end('<!doctype html><title>Meadow</title><article>'+marker+'</article>');
  });
  const paths = ['Downloads','Desktop','Documents',''].flatMap(folder=>
    ['.html','.htm','.mhtml',''].map(ext=>join(homedir(),folder,name+ext)));
  const files = ()=>paths.filter(p=>lstatSync(p,{throwIfNoEntry:false})?.isFile());
  const key = (code,...rest)=>ax('native-keycode',String(code),...rest);
  async function wait(label,condition) {
    for (let i=0;i<24;i++) {
      await delay(350);
      if (condition()) return;
    }
    throw Error(label);
  }
  try {
    server.listen(0,'127.0.0.1');
    await once(server,'listening');
    await navigate('http://127.0.0.1:'+server.address().port+'/article');
    assert.equal(await evaluate("document.querySelector('article').textContent"),marker);
    assert.equal(files().length,0);
    for (const cancel of [true,false]) {
      if (cancel) {
        const action = ax('menu_click_path','File|Save Page As…');
        if (!action.clicked) { key(53); throw Error('Save Page disabled on article'); }
      }
      else key(1,'command');
      await wait('Save sheet absent',()=>ax('enabled','Save').enabled);
      key(0,'command');
      ax('native-key',name);
      key(cancel?53:36);
      await wait('Save sheet still open',()=>!ax('count','Save').count);
      if (cancel) {
        assert.equal(files().length,0);
        console.log('save_page_cancel_passed');
      }
    }
    await wait('Saved article not found',()=>files().some(p=>readFileSync(p).includes(marker)));
    assert.equal(files().length,1);
    console.log('save_page_content_passed');
  } finally {
    server.close();
    server.closeAllConnections();
  }
  await call('Network.enable',{});
  await call('Network.emulateNetworkConditions',{offline:true,latency:0,downloadThroughput:-1,uploadThroughput:-1});
  try {
    await navigate(pathToFileURL(files()[0]).href);
    assert.equal(await evaluate("document.querySelector('article').textContent"),marker);
    console.log('save_page_offline_reopen_passed');
  } finally {
    await call('Network.emulateNetworkConditions',{offline:false,latency:0,downloadThroughput:-1,uploadThroughput:-1});
  }
}
