// Exercise Chromium's native save sheet against a local, static article.
import assert from 'node:assert/strict';
import {createServer} from 'node:http';
import {once} from 'node:events';
import {randomUUID} from 'node:crypto';
import {homedir} from 'node:os';
import {join} from 'node:path';
import {execFileSync} from 'node:child_process';
import {lstatSync, readFileSync} from 'node:fs';
import {setTimeout as delay} from 'node:timers/promises';

export async function savePageCheck({navigate,evaluate,ax}) {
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
  // Kestrel deliberately rejects file: navigations from a web page.
  // Verify portability using a separate offline reader with script execution
  // disabled and read permission scoped to this single synthetic document.
  execFileSync('swift',['-e',`
    import WebKit
    import AppKit
    let app = NSApplication.shared
    let file = URL(fileURLWithPath: CommandLine.arguments[1])
    let config = WKWebViewConfiguration()
    config.websiteDataStore = .nonPersistent()
    config.defaultWebpagePreferences.allowsContentJavaScript = false
    let reader = WKWebView(frame: CGRect(x: 0, y: 0, width: 800, height: 600), configuration: config)
    final class Delegate: NSObject, WKNavigationDelegate {
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            webView.evaluateJavaScript("document.querySelector('article').textContent") { value, _ in
                exit(value as? String == CommandLine.arguments[2] ? 0 : 1)
            }
        }
    }
    let delegate = Delegate()
    reader.navigationDelegate = delegate
    reader.loadFileURL(file, allowingReadAccessTo: file)
    RunLoop.main.run(until: Date().addingTimeInterval(15))
    exit(2)
  `,files()[0],marker],{timeout:60000});
  console.log('save_page_offline_webkit_reopen_passed');
}
