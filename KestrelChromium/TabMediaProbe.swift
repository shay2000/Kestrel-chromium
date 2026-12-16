import Foundation

enum VideoSwitch { case tab, window }

/// Owns the generation token for automatic picture-in-picture attempts.
///
/// Turning off the preference that started an attempt cancels it and rotates
/// the generation, so re-enabling the preference cannot revive stale work.
struct AutomaticVideoGate {
    private(set) var generation = UUID()
    private(set) var reason: VideoSwitch?

    mutating func begin(reason: VideoSwitch) -> UUID {
        generation = UUID()
        self.reason = reason
        return generation
    }

    func matches(_ token: UUID, preferenceEnabled: Bool) -> Bool {
        token == generation && preferenceEnabled
    }

    mutating func preferenceChanged(tab: Bool, window: Bool) -> Bool {
        guard let reason, reason == .tab ? !tab : !window else { return false }
        cancel()
        return true
    }

    mutating func clearReason() { reason = nil }

    mutating func cancel() {
        generation = UUID()
        reason = nil
    }
}

/// Diagnostic-only media trace. Enabled by the desktop audit launch argument.
/// It records elapsed monotonic milliseconds and ephemeral identifiers, never
/// page URLs, titles or text.
enum MediaTrace {
    static let enabled = CommandLine.arguments.contains("--kestrel-desktop-audit")
    private static var nextCase = 0

    static func milliseconds() -> Int {
        Int((ProcessInfo.processInfo.systemUptime * 1000).rounded())
    }

    static func newCase() -> Int {
        nextCase += 1
        return nextCase
    }

    static func line(_ event: String, case caseNumber: Int = 0, reason: VideoSwitch? = nil,
                     visible: Bool? = nil, generationMatch: Bool? = nil,
                     result: String, extra: [String: String] = [:]) -> String {
        var fields = ["KESTREL_MEDIA", "t_ms=\(milliseconds())", "case=\(caseNumber)", "event=\(event)"]
        if let reason { fields.append("reason=\(reason == .tab ? "tab" : "window")") }
        if let visible { fields.append("visible=\(visible ? 1 : 0)") }
        if let generationMatch { fields.append("generation_match=\(generationMatch ? 1 : 0)") }
        fields.append("result=\(result)")
        for key in extra.keys.sorted() { fields.append("\(key)=\(extra[key] ?? "")") }
        return fields.joined(separator: " ") + "\n"
    }

    static func log(_ event: String, case caseNumber: Int = 0, reason: VideoSwitch? = nil,
                    visible: Bool? = nil, generationMatch: Bool? = nil,
                    result: String, extra: [String: String] = [:]) {
        guard enabled else { return }
        let text = line(event, case: caseNumber, reason: reason, visible: visible,
                        generationMatch: generationMatch, result: result, extra: extra)
        try? FileHandle.standardError.write(contentsOf: Data(text.utf8))
    }
}

enum TabMediaProbe {
    enum Command: String {
        case toggle, backward, forward
    }

    // Never guess between several idle players or operate on a video call.
    private static let target = """
    const media = Array.from(document.querySelectorAll('video,audio'))
      .filter(m => m.readyState >= 2 && !m.srcObject);
    const active = media.filter(m => !m.paused && !m.ended);
    const player = document.pictureInPictureElement ||
      (active.length === 1 ? active[0] : media.length === 1 ? media[0] : null);
    const available = player && !player.srcObject;
    const seekable = !!available && Number.isFinite(player.duration) && player.seekable.length > 0;
    """

    static func command(_ command: Command) -> String {
        let action: String
        switch command {
        case .toggle:
            action = "if (player.paused) player.play().catch(() => {}); else player.pause();"
        case .backward, .forward:
            action = "if (seekable) player.currentTime = Math.max(0, Math.min(player.duration, player.currentTime + \(command == .forward ? 10 : -10)));"
        }
        return "(() => { \(target) if (available) { \(action) } })()"
    }

    // Return flags only. Cross-origin frames and editors are conservative
    // exclusions. Never read form values, text or media addresses.
    static let script = """
    (() => {
      const playing = Array.from(document.querySelectorAll('video,audio'))
        .filter(m => !m.paused && !m.ended && m.readyState >= 2);
      const pip = !!document.pictureInPictureElement || !!window.documentPictureInPicture?.window;
      const video = playing.some(m => m.tagName === 'VIDEO' && m.videoWidth &&
        m.clientWidth >= 120 && m.clientHeight >= 68 && !m.srcObject && !m.disablePictureInPicture);
      const sound = playing.some(m => !m.muted && m.volume > 0);
      const safe = !playing.length && !pip && !document.fullscreenElement &&
        !document.querySelector('iframe,frame,object,embed,form,input,textarea,select,[contenteditable],video,audio');
      \(target)
      return {video, sound, pip, safe, controls: !!available, seekable};
    })()
    """
}
