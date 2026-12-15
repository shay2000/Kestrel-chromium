import Foundation

enum VideoSwitch { case tab, window }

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
