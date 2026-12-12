import Foundation

enum VideoSwitch { case tab, window }

enum TabMediaProbe {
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
      return {video, sound, pip, safe};
    })()
    """
}
