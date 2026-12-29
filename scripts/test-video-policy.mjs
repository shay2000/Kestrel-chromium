// Run the exact isolated-world scripts from the pinned CefSwift patch.
// The macOS audit separately verifies window focus and Chromium events.
import {readFileSync} from 'node:fs'
import {strict as assert} from 'node:assert'
import {createContext, runInContext} from 'node:vm'
import test from 'node:test'

const patch = readFileSync(new URL('../patches/cefswift-browser-lifecycle.patch', import.meta.url), 'utf8')
const sources = {}
for (const name of ['observeVideo', 'enterPicture', 'leavePicture', 'stopObserver']) {
  const body = patch.split('private static let ' + name + ' = """\n')[1].split('\n+    """')[0]
  sources[name] = body.replace(/^\+/gm, '')
}

function player() {
  let clock = 0
  const callbacks = new Map()
  const document = {
    pictureInPictureEnabled: true, hidden: false,
    querySelectorAll: () => videos,
    addEventListener: (name, handler) => callbacks.set(name, handler),
    async exitPictureInPicture() {
      this.pictureInPictureElement?.leave?.()
      this.pictureInPictureElement = null
    }
  }
  class Video {
    clientWidth = 640
    clientHeight = 360
    videoWidth = 1280
    readyState = 4
    paused = false
    checkVisibility() { return true }
    addEventListener(name, handler) { if (name === 'leavepictureinpicture') this.leave = handler }
    async requestPictureInPicture() { document.pictureInPictureElement = this }
    async play() { this.paused = false }
  }
  const v = new Video()
  const videos = [v]
  const world = createContext({document, HTMLVideoElement: Video, window: {}, performance: {now: () => clock}})
  return {
    v, videos, Video, document, world,
    watch: () => runInContext(sources.observeVideo, world),
    enter: () => runInContext(sources.enterPicture, world),
    leave: () => runInContext(sources.leavePicture, world),
    stop: () => runInContext(sources.stopObserver, world),
    hide(hidden = true) { document.hidden = hidden; callbacks.get('visibilitychange')() },
    pause() { v.paused = true; callbacks.get('pause')({target: v}) },
    tick(ms) { clock += ms }
  }
}

test('leave a page-owned player alone even after an earlier automatic session', async () => {
  const p = player()
  assert.equal(await p.enter(), true)
  await p.document.exitPictureInPicture()
  await p.v.requestPictureInPicture()
  assert.equal(await p.enter(), false)
  assert.equal(await p.leave(), false)
  assert.equal(p.document.pictureInPictureElement, p.v)
})

test('only the largest eligible visible video is opened', async () => {
  const p = player()
  p.v.clientWidth = 180
  const other = new p.Video()
  p.videos.push(other)
  assert.equal(await p.enter(), true)
  assert.equal(p.document.pictureInPictureElement, other)
  assert.equal(await p.leave(), true)
  assert.equal(p.document.pictureInPictureElement, null)
})

test('reject paused, hidden, ended, small, disabled, unavailable and live-stream players', async () => {
  for (const options of [{paused: true}, {ended: true}, {clientWidth: 119}, {clientHeight: 67},
    {readyState: 1}, {videoWidth: 0}, {disablePictureInPicture: true}, {srcObject: {}},
    {checkVisibility: () => false}, {requestPictureInPicture: async () => { throw Error('denied') }}]) {
    const p = player()
    Object.assign(p.v, options)
    assert.equal(await p.enter(), false)
  }
  for (const options of [{pictureInPictureEnabled: false}, {fullscreenElement: {}}]) {
    const p = player()
    Object.assign(p.document, options)
    assert.equal(await p.enter(), false)
  }
})

test('resume only a hide-time suspension of the same playing video', async () => {
  for (const mode of ['suspended', 'paused', 'expired', 'replacement']) {
    const p = player()
    assert.equal(p.watch(), true)
    if (mode === 'paused') p.pause()
    p.hide()
    if (mode !== 'paused') p.pause()
    if (mode === 'expired') p.tick(1200)
    if (mode === 'replacement') p.videos[0] = Object.assign(new p.Video(), {paused: true})
    assert.equal(await p.enter(), mode === 'suspended')
    assert.equal(p.v.paused, mode !== 'suspended')
  }
})

test('a user pause in the floating player survives returning and quickly switching away again', async () => {
  const p = player()
  p.watch()
  p.hide()
  assert.equal(await p.enter(), true)
  p.pause()
  p.hide(false)
  await p.leave()
  p.hide()
  assert.equal(await p.enter(), false)
})

test('PiP leaves native subtitle and caption preferences intact', async () => {
  const p = player()
  p.v.textTracks = [{kind: 'subtitles', mode: 'showing'}, {kind: 'captions', mode: 'hidden'}]
  p.watch()
  assert.equal(await p.enter(), true)
  await p.leave()
  assert.deepEqual(p.v.textTracks.map(t => t.mode), ['showing', 'hidden'])
})

test('a player in another frame cannot be claimed by the parent', async () => {
  const p = player()
  p.videos.length = 0
  Object.defineProperty(p.document, 'frames', {get() { throw Error('cross-frame read') }})
  assert.equal(p.watch(), false)
  assert.equal(await p.enter(), false)
})

test('a hide-time pause before visibilitychange still enters for the observed player', async () => {
  const p = player()
  assert.equal(p.watch(), true)
  // Chromium can pause a hidden tab before the page receives visibilitychange.
  p.document.hidden = true
  p.v.paused = true
  assert.equal(await p.enter(), true)
})

test('a user pause and a stopped observer never claim a paused video', async () => {
  const paused = player()
  paused.watch()
  paused.pause()
  paused.document.hidden = true
  assert.equal(await paused.enter(), false)
  const stopped = player()
  stopped.watch()
  stopped.stop()
  stopped.document.hidden = true
  stopped.v.paused = true
  assert.equal(await stopped.enter(), false)
})

// Load the same selection logic and command bodies shipped with the browser.
const probe = readFileSync(new URL('../KestrelChromium/TabMediaProbe.swift', import.meta.url), 'utf8')
const target = probe.split('private static let target = """')[1].split('"""')[0]
const [toggle, seek] = [...probe.matchAll(/action = "(.+)"/g)].map(match => match[1])
const control = (players, action, pip = null) => {
  const document = {pictureInPictureElement: pip, querySelectorAll: () => players}
  runInContext('(() => {' + target + ' if (available) { ' + action + ' } })()', createContext({document}))
}
const movie = () => ({
  paused: false, ended: false, readyState: 4, currentTime: 4, duration: 12, seekable: {length: 1},
  pause() { this.paused = true }, async play() { this.paused = false }
})
const pollScript = probe.split('static let script = """')[1].split('"""')[0].replace('\\(target)', target)
const sleepScript = probe.split('static let sleepScript = """')[1].split('"""')[0]

test('regular polling shares a single media lookup and never scans editors or frames', () => {
  const video = {...movie(), tagName: 'VIDEO', volume: 1, clientWidth: 640, clientHeight: 360, videoWidth: 640}
  function poll(players, pip = null) {
    let scans = 0
    const document = {
      pictureInPictureElement: pip,
      querySelectorAll(selector) {
        assert.equal(selector, 'video,audio')
        scans++
        return players
      },
      querySelector() { assert.fail('unexpected sleep safety query') }
    }
    const result = runInContext(pollScript, createContext({document, window: {}}))
    assert.equal(scans, 1)
    return {...result}
  }
  const idle = {video: false, sound: false, pip: false, controls: false, seekable: false}
  assert.deepEqual(poll([]), idle)
  assert.deepEqual(poll([video]), {...idle, video: true, sound: true, controls: true, seekable: true})
  assert.deepEqual(poll([{...video, srcObject: {}}]), {...idle, sound: true})
  assert.deepEqual(poll([{...video, paused: true}]), {...idle, controls: true, seekable: true})
  assert.deepEqual(poll([video, movie()], video), {...idle, video: true, sound: true, pip: true, controls: true, seekable: true})
})

test('dedicated sleep probe preserves every exclusion without reading media or editor state', () => {
  function safe(element, state = {}, window = {}) {
    const document = {
      ...state,
      querySelector(selector) { return selector.split(',').includes(element) ? {} : null },
      querySelectorAll() { assert.fail('unexpected playback scan') }
    }
    return runInContext(sleepScript, createContext({document, window})).safe
  }
  assert.equal(safe('article'), true)
  for (const element of ['iframe', 'frame', 'object', 'embed', 'form', 'input', 'textarea', 'select',
                         '[contenteditable]', 'video', 'audio']) {
    assert.equal(safe(element), false, element)
  }
  assert.equal(safe(null, {pictureInPictureElement: {}}), false)
  assert.equal(safe(null, {fullscreenElement: {}}), false)
  assert.equal(safe(null, {}, {documentPictureInPicture: {window: {}}}), false)
})

test('playback ignores multiple players unless a single playing or PiP target is clear', () => {
  const a = movie(), b = movie()
  control([a, b], toggle)
  assert.equal(a.paused || b.paused, false)
  control([a, b], toggle, b)
  assert.equal(b.paused, true)
  control([a, b], toggle)
  assert.equal(a.paused, true)
  control([a, b], toggle)
  assert.equal(a.paused && b.paused, true)
  control([a], toggle)
  assert.equal(a.paused, false)
})
test('ten-second skip clamps to both ends and leaves live or unseekable streams alone', () => {
  const a = movie()
  const skip = seconds => control([a], seek.replace(String.raw`\(command == .forward ? 10 : -10)`, String(seconds)))
  skip(-10)
  assert.equal(a.currentTime, 0)
  skip(10)
  assert.equal(a.currentTime, 10)
  skip(10)
  assert.equal(a.currentTime, 12)
  a.duration = Infinity
  skip(-10)
  assert.equal(a.currentTime, 12)
  a.duration = 12
  a.seekable.length = 0
  skip(-10)
  assert.equal(a.currentTime, 12)
  a.srcObject = {}
  control([a], toggle)
  assert.equal(a.paused, false)
})

// The cold-start replay relies on a one-time first playing report and
// case-tagged event URLs so stale callbacks cannot pollute a later case.
const fixture = readFileSync(new URL('./fixtures/automatic-video.html', import.meta.url), 'utf8')
const fixtureScript = fixture.split('<script>')[1].split('</script>')[0]
function runFixture(search) {
  const calls = []
  const videoListeners = {}
  const documentListeners = {}
  let fullscreenRequested = false
  const video = {
    addEventListener(name, handler) { (videoListeners[name] ||= []).push(handler) },
    addTextTrack() { return {addCue() {}, mode: ''} },
    play: async () => {},
    requestFullscreen: async () => { fullscreenRequested = true }
  }
  const button = {remove() {}, style: {}}
  const document = {
    hidden: false,
    fullscreenElement: null,
    addEventListener(name, handler) { (documentListeners[name] ||= []).push(handler) },
    querySelector(selector) { return selector === 'video' ? video : button }
  }
  runInContext(fixtureScript, createContext({
    document, URLSearchParams, location: {search},
    fetch: url => { calls.push(url); return Promise.resolve() },
    VTTCue: class {}
  }))
  assert.deepEqual(calls, [])
  video.onloadeddata()
  return {
    calls, button,
    fullscreenRequested: () => fullscreenRequested,
    playing() { (videoListeners.playing || []).forEach(handler => handler()) },
    visibility(hidden) {
      document.hidden = hidden
      ;(documentListeners.visibilitychange || []).forEach(handler => handler())
    }
  }
}
test('video fixture reports the first playing event once and tags case events', () => {
  const tagged = runFixture('?case=cold-1')
  tagged.playing()
  tagged.playing()
  tagged.visibility(true)
  assert.deepEqual(tagged.calls, [
    '/event/cold-1/ready',
    '/event/cold-1/first-playing',
    '/event/cold-1/playing',
    '/event/cold-1/playing',
    '/event/cold-1/hidden'
  ])
  const plain = runFixture('')
  plain.playing()
  plain.playing()
  plain.visibility(true)
  assert.deepEqual(plain.calls, [
    '/event/ready', '/event/first-playing', '/event/playing', '/event/playing'
  ])
})
test('video fixture embeds the local WebM and waits for a decoded frame', () => {
  const clip = readFileSync(new URL('./fixtures/kestrel.webm', import.meta.url))
  assert.equal(clip.subarray(0, 4).toString('hex'), '1a45dfa3')
  assert.equal(fixture.split('KESTREL_CLIP').length, 2)
  assert.deepEqual(runFixture('').calls, ['/event/ready'])
})
test('video fixture keeps manual and fullscreen modes with extra query parameters', () => {
  for (const [search, expected] of [['?manual&case=x', 'manual'], ['?fullscreen&case=x', 'fullscreen']]) {
    const {button, calls, fullscreenRequested} = runFixture(search)
    button.onclick({target: button})
    if (expected === 'manual') assert.equal(button.style.opacity, 0.01)
    assert.equal(fullscreenRequested(), expected === 'fullscreen')
    assert.ok(calls.includes('/event/x/ready'))
  }
})
