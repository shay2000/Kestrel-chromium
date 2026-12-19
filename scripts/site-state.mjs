// Synthetic loopback state only. Never include observed values in failures.
import {execFileSync} from 'node:child_process';
import {randomUUID} from 'node:crypto';
import {writeFileSync} from 'node:fs';
import {homedir} from 'node:os';
import {setTimeout as delay} from 'node:timers/promises';

export const permissions = ['camera','microphone','geolocation','notifications'];
const bookmarkKey = 'kestrel.browser.bookmarks.v1';
const bundle = 'com.shayprasad.Kestrel';

export function fixtureProfile(root) {
  const id = randomUUID().toUpperCase();
  const suite = bundle+'.profile.'+id;
  const seed = root+'/'+id+'.json';
  const bookmark = [{id:randomUUID().toUpperCase(),title:'Keep',urlString:'https://bookmark.invalid/'}];
  const plist = seed+'.plist';
  writeFileSync(plist, `<plist version="1.0"><dict><key>${bookmarkKey}</key><data>${Buffer.from(JSON.stringify(bookmark)).toString('base64')}</data></dict></plist>`);
  execFileSync(root+'/prefs',[suite,plist]);
  function verifyBookmark() {
    const exported = seed+'.out';
    execFileSync(root+'/prefs',[suite,'--export',exported]);
    const observed = JSON.parse(execFileSync('python3',['-c',
      'import plistlib,sys;sys.stdout.buffer.write(plistlib.load(open(sys.argv[1],"rb"))[sys.argv[2]])',
      exported,bookmarkKey]));
    if (observed.length!==1 || !Object.keys(bookmark[0]).every(k=>observed[0][k]===bookmark[0][k]))
      throw Error('Unrelated bookmark changed');
  }
  function history(site, present, path='/seed') {
    const db = homedir()+'/Library/Application Support/'+bundle+'/Profiles/'+id+'/CefSwift/Default/History';
    const address = new URL(path,site);
    if (!['127.0.0.1','localhost'].includes(address.hostname)) throw Error('Expected local fixture');
    const count = execFileSync('sqlite3',['-readonly',db,
      "SELECT COUNT(*) FROM urls WHERE url='"+address.href+"';"],{encoding:'utf8'});
    if (Boolean(Number(count))!==present) {
      const rows=execFileSync('sqlite3',['-readonly',db,
        "SELECT COUNT(*) FROM urls WHERE url LIKE '"+address.origin+"/%';"],{encoding:'utf8'});
      throw Error('Visit history mismatch for '+address.hostname+' (fixture count '+rows.trim()+')');
    }
  }
  return {id,verifyBookmark,history};
}

export async function checkPermissions({navigate,evaluate}, site, expected) {
  await navigate(site+'/permissions');
  for (let attempt=0;attempt<12;attempt++) {
    const ok = await evaluate(`Promise.all(${JSON.stringify(permissions)}.map(async name=>
      (await navigator.permissions.query({name})).state===${JSON.stringify(expected)}))`);
    if (ok.every(Boolean)) return;
    if (attempt===11) throw Error('Browser permission mismatch for '+permissions.filter((_,i)=>!ok[i]).join(', '));
    await delay(250);
  }
}

export async function seedSite({navigate,evaluate},site,token,path='/seed') {
  await navigate(site+path);
  await evaluate(`(async()=> {
    const token=${JSON.stringify(token)};
    document.cookie='sample='+token+'; Max-Age=7200; Path=/';
    localStorage.setItem('sample',token);
    await (await fetch('/resource')).text();
  })()`);
  await delay(300);
}

export async function checkSite({navigate,evaluate},site,token,hits,cached) {
  await navigate(site+'/verify');
  const before = hits.get(site) || 0;
  const matches = await evaluate(`(async()=>{
    const token=${JSON.stringify(token)};
    const cookie = document.cookie.split('; ').find(s=>s.startsWith('sample='))?.slice(7) ?? null;
    const response = await fetch('/resource');
    return (await response.text())==='fixture' && cookie===token && localStorage.getItem('sample')===token;
  })()`);
  if (!matches) throw Error('Cookie or site storage mismatch');
  if ((hits.get(site)||0)-before !== (cached?0:1)) throw Error('Unexpected cache request count');
}
