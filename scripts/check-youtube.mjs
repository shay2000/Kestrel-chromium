// Disposable hosted Mac. Only observe the requested video, never act on
// consent, authentication, verification or advertising screens.
import {execFileSync} from 'node:child_process';
import {setTimeout as wait} from 'node:timers/promises';
import {writeFileSync} from 'node:fs';

if (process.env.RUNNER_ENVIRONMENT !== 'github-hosted' || process.platform !== 'darwin')
    throw Error('Hosted macOS fixture only');
const [app, out] = process.argv.slice(2);
const id = 'jNQXAC9IVRw';
const target = 'https://www.youtube.com/watch?v=' + id;
const port = 9276;
let socket, result = {status: 'unverified', reason: 'No watch page'};
const deadline = setTimeout(() => process.exit(2), 75000);

async function sample() {
    // Count presented frames as well as elapsed time. Ignore preroll ads.
    const expression = `(() => {
        if (location.origin !== 'https://www.youtube.com' ||
            new URL(location.href).searchParams.get('v') !== '${id}') return {reason:'Redirect'};
        if (/sign in to confirm you.re not a bot/i.test(document.body?.innerText ?? ''))
            return {reason:'YouTube requires sign-in'};
        const player=document.querySelector('#movie_player');
        const video=player?.querySelector('video');
        if (player?.classList.contains('ad-showing')) return {reason:'Ad'};
        if (document.querySelector('ytd-consent-bump-v2-lightbox, tp-yt-paper-dialog[opened]'))
            return {reason:'Dialog'};
        if (document.querySelector('.ytp-error, ytd-player-error-message-renderer'))
            return {reason:'Player error'};
        if (!video || player.getVideoData?.().video_id !== '${id}') return {reason:'Player unavailable'};
        if (video.paused && !video.ended) { video.muted=true; video.play().catch(()=>{}); }
        return {seconds:video.currentTime,frames:video.getVideoPlaybackQuality().totalVideoFrames,
            paused:video.paused, width:video.videoWidth};
    })()`;
    return new Promise((resolve,reject) => {
        const timer = setTimeout(() => reject(Error('Player timeout')),5000);
        socket.onmessage = event => {
            const packet = JSON.parse(event.data);
            if (packet.id !== 1) return;
            clearTimeout(timer);
            resolve(packet.result?.result?.value ?? {reason:'No player state'});
        };
        socket.send(JSON.stringify({id:1,method:'Runtime.evaluate',params:{expression,returnByValue:true,userGesture:true}}));
    });
}

try {
    execFileSync('open',['-n','-a',app,'--args','--use-mock-keychain','--remote-debugging-port='+port]);
    await wait(7000);
    execFileSync('open',['-a',app,target]);
    let first;
    for (let i=0;i<40;i++) {
        await wait(1000);
        if (!socket) {
            const pages = await (await fetch('http://127.0.0.1:'+port+'/json/list')).json();
            const page = pages.find(p => p.type==='page' && p.url.startsWith(target));
            if (!page) continue;
            const url = new URL(page.webSocketDebuggerUrl);
            if (url.host !== '127.0.0.1:'+port || url.protocol !== 'ws:') throw Error('Expected loopback page');
            socket = new WebSocket(url);
            await new Promise((resolve,reject) => {socket.onopen=resolve;socket.onerror=reject});
        }
        const state = await sample();
        result.reason = state.reason ?? 'No sustained playback';
        if (state.reason === 'YouTube requires sign-in') break;
        if (state.reason || state.paused || !state.width) { first = undefined; continue; }
        first ??= state;
        if (state.seconds-first.seconds >= 2 && state.frames-first.frames >= 20) {
            result = {status:'passed',first,last:state};
            break;
        }
    }
} finally {
    clearTimeout(deadline);
    socket?.close();
    console.log('YouTube playback',JSON.stringify(result));
    writeFileSync(out+'.json',JSON.stringify(result));
    execFileSync('screencapture',['-x',out+'.png']);
}
if (result.status !== 'passed') process.exitCode=1;
