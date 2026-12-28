#if canImport(CefSwiftUI)
import CefKit
import CefSwiftUI
import SwiftUI

/// Two temporary, blank Alloy views. These probes never select, navigate,
/// inject scripts into, or inspect an ordinary tab or a private window.
@MainActor
final class DiagnosticBrowser: ObservableObject {
    struct Results: Codable {
        var creationMS: [Double] = []
        var probeReadyMS: [Double] = []
        var switchMS: [Double] = []
        var attemptedSwitches = 0
        var pageFPS: Double?
        var webM: Bool?
        var mp4: Bool?
        var rtc: Connection?
        var rejectedContext = false

        enum Connection: String, Codable { case connected, timedOut, unavailable }
    }

    @Published private(set) var pages: [IncognitoSession.Page] = []
    @Published private(set) var selected = 0
    private var profile: CefProfile?
    private var startTimes: [TimeInterval] = []
    private var attached = Set<Int>()
    private var started = Set<Int>()
    private var ready = Set<Int>()
    private var switchStart: TimeInterval?
    private(set) var results = Results()
    private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    func begin() {
        profile = CefProfile.incognito()
        addPage()
    }

    private func addPage() {
        guard let profile else { return }
        let page = IncognitoSession.Page(profile: profile)
        startTimes.append(now)
        pages.append(page)
    }

    func didAttach(at index: Int) {
        guard pages.indices.contains(index), pages[index].model.browser != nil,
              attached.insert(index).inserted else { return }
        results.creationMS.append(milliseconds(since: startTimes[index]))
    }

    func advance(elapsed: Double, reduceMotion: Bool) {
        guard let profile else { return }
        for (index, page) in pages.enumerated() where !started.contains(index) {
            guard let browser = page.model.browser, !page.model.isLoading,
                  now - startTimes[index] >= 0.15 else { continue }
            guard browser.usesPrivateProfile(profile) else {
                results.rejectedContext = true
                continue
            }
            didAttach(at: index)
            started.insert(index)
            browser.onBeforeMainFrameNavigation = { _, _ in true }
            browser.nativeView?.isHidden = index != selected
            browser.executeJavaScript(Self.probe(first: index == 0, reduceMotion: reduceMotion))
        }
        if elapsed >= 3, pages.count == 1 { addPage() }
        // Let the first page complete its frame and connection probes before
        // switching. The elapsed times cover visibility changes and two rAFs.
        guard elapsed >= 11 + Double(results.attemptedSwitches) * 1.5,
              results.attemptedSwitches < 6, ready.count == 2 else { return }
        let next = 1 - selected
        switchStart = now
        results.attemptedSwitches += 1
        pages[selected].model.browser?.nativeView?.isHidden = true
        selected = next
        pages[next].model.browser?.nativeView?.isHidden = false
        let sequence = results.attemptedSwitches
        pages[next].model.executeJavaScript("""
            requestAnimationFrame(() => requestAnimationFrame(() => window.publishProbe({sequence: \(sequence)})))
            """)
    }

    func end() {
        for page in pages {
            // An attached Alloy view would forward performClose: to the
            // diagnostics window. Let CefWebView dismantle the detached view.
            page.model.browser?.nativeView?.removeFromSuperview()
        }
        pages = []
        profile = nil
    }

    // Off-record contexts intentionally drop console traffic. Only the two
    // local documents publish these bounded snapshots. Coalesced title
    // changes are safe because each one includes all the previous results.
    struct Snapshot: Decodable {
        let ready: Bool
        let webM: Bool?
        let mp4: Bool?
        let fps: Double?
        let rtc: Results.Connection?
        let sequence: Int?

        static func parse(_ value: String) -> Self? {
            guard value.utf8.count <= 256, value.hasPrefix("kd:"),
                  let snapshot = try? JSONDecoder().decode(Self.self, from: Data(value.dropFirst(3).utf8)),
                  snapshot.ready else { return nil }
            return snapshot
        }
    }

    func receive(_ value: String, from index: Int) {
        guard pages.indices.contains(index), started.contains(index),
              let snapshot = Snapshot.parse(value) else { return }
        if ready.insert(index).inserted {
            results.probeReadyMS.append(milliseconds(since: startTimes[index]))
        }
        if index == 0 {
            results.webM = snapshot.webM
            results.mp4 = snapshot.mp4
            results.rtc = snapshot.rtc
            if let fps = snapshot.fps, (0...500).contains(fps) { results.pageFPS = fps }
        }
        if index == selected, snapshot.sequence == results.attemptedSwitches, let start = switchStart {
            results.switchMS.append(milliseconds(since: start))
            switchStart = nil
        }
    }

    private func milliseconds(since start: Double) -> Double { ((now - start) * 100_000).rounded() / 100 }

    // The two peers are created in this one document. No device, signalling
    // service, STUN server or ICE candidate strings are exposed to the report.
    static func probe(first: Bool, reduceMotion: Bool) -> String {
        let label = first ? "A" : "B"
        return #"""
        (async () => {
          const snapshot = {};
          const publish = window.publishProbe = fields => {
            document.title = 'kd:' + JSON.stringify(Object.assign(snapshot, fields));
          };
          document.body.style = 'margin:0;background:#191932;color:#efedff;font:15px -apple-system';
          document.body.innerHTML = '<main style="display:grid;place-content:center;gap:12px;text-align:center;height:100vh"><b>Local test page \#(label)</b><div style="width:170px;height:6px;border-radius:3px;background:#464665"><div id="dot" style="background:#a99cfa;width:28px;height:6px;border-radius:3px"></div></div></main>';
          publish({ready:true});
          if (!\#(reduceMotion)) {
            const bar = document.getElementById('dot');
            let start, frames = 0;
            function step(t) {
              start ??= t;
              const elapsed = t - start;
              bar.style.transform = 'translateX(' + (71 - 71 * Math.cos(elapsed / 340)) + 'px)';
              if (elapsed >= 2400 && \#(first)) publish({fps:Math.round(10000 * frames / elapsed) / 10});
              else if (elapsed < 2400) { frames++; requestAnimationFrame(step); }
            }
            requestAnimationFrame(step);
          }
          if (!\#(first)) return;
          const v = document.createElement('video');
          publish({
            webM:!!v.canPlayType('video/webm; codecs="vp8"'),
            mp4:!!v.canPlayType('video/mp4; codecs="avc1.42E01E"')
          });
          let a, b, done = false;
          const finish = outcome => {
            if (done) return;
            done = true;
            publish({rtc:outcome});
            a?.close(); b?.close();
          };
          try {
            a = new RTCPeerConnection({iceServers:[]});
            b = new RTCPeerConnection({iceServers:[]});
            const queued = [];
            for (const [local,remote] of [[a,b],[b,a]]) {
              local.onicecandidate = ({candidate}) => {
                if (!candidate || done) return;
                if (remote.remoteDescription) remote.addIceCandidate(candidate).catch(()=>{});
                else queued.push([remote,candidate]);
              };
            }
            const channel = a.createDataChannel('loop');
            channel.onopen = () => channel.send('ready');
            b.ondatachannel = e => { e.channel.onmessage = m => { if (m.data === 'ready') finish('connected'); }; };
            setTimeout(() => finish('timedOut'), 8000);
            await a.setLocalDescription(await a.createOffer());
            await b.setRemoteDescription(a.localDescription);
            await b.setLocalDescription(await b.createAnswer());
            await a.setRemoteDescription(b.localDescription);
            for (const [peer,candidate] of queued) if (!done) await peer.addIceCandidate(candidate);
          } catch { finish('unavailable'); }
        })()
        """#
    }
}
#endif
