/// JavaScript helpers for mobile & desktop browser media and reading enhancements:
///  - YouTube / HTML5 Background playback (injected at AT_DOCUMENT_START so
///    sites never receive hidden/paused visibility transitions)
///  - HTML5 Picture-in-Picture (PiP) trigger
///  - Night / Dark web mode toggle
///  - Reader mode extraction
class BackgroundMediaJs {
  /// Overrides Page Visibility API & intercepts visibility/pagehide/blur events
  /// so YouTube and HTML5 video/audio keep playing when the user switches tabs,
  /// minimizes the app, or turns the screen off.
  static const String keepPlayingInBackgroundScript = r'''
  (function() {
    if (window.__vbBackgroundPlayActive) return;
    window.__vbBackgroundPlayActive = true;
    window.__vbAllowBackgroundPlay = true;
    window.__vbLastUserGestureTs = 0;

    try {
      Object.defineProperty(document, 'hidden', { get: () => false, configurable: true });
      Object.defineProperty(document, 'visibilityState', { get: () => 'visible', configurable: true });
      Object.defineProperty(document, 'webkitHidden', { get: () => false, configurable: true });
      Object.defineProperty(document, 'webkitVisibilityState', { get: () => 'visible', configurable: true });
      document.hasFocus = function() { return true; };
    } catch (e) {}

    // Track explicit user taps/clicks so intentional pause is respected
    ['pointerdown', 'touchstart', 'keydown', 'click'].forEach((evt) => {
      window.addEventListener(evt, () => {
        window.__vbLastUserGestureTs = Date.now();
      }, true);
    });

    const blockEvents = ['visibilitychange', 'webkitvisibilitychange', 'pagehide', 'freeze'];
    blockEvents.forEach((evt) => {
      window.addEventListener(evt, (e) => {
        if (window.__vbAllowBackgroundPlay !== false && window.__vbIsAppBackgrounded === true) {
          e.stopImmediatePropagation();
        }
      }, true);
      document.addEventListener(evt, (e) => {
        if (window.__vbAllowBackgroundPlay !== false && window.__vbIsAppBackgrounded === true) {
          e.stopImmediatePropagation();
        }
      }, true);
    });

    // Guard auto-pause ONLY while the app is actually in the background.
    // Foreground playback, seeking, quality switches, and SPA navigation always
    // call native pause() normally so YouTube never throws playback errors.
    window.__vbIsAppBackgrounded = false;
    const origPause = HTMLMediaElement.prototype.pause;
    HTMLMediaElement.prototype.pause = function() {
      const recentlyInteracted = (Date.now() - window.__vbLastUserGestureTs) < 1500;
      if (
        window.__vbAllowBackgroundPlay !== false &&
        window.__vbIsAppBackgrounded === true &&
        !recentlyInteracted &&
        !this.ended &&
        this.currentTime > 0 &&
        this.readyState >= 2
      ) {
        return;
      }
      return origPause.apply(this, arguments);
    };

    // Always allow explicit user pause from notification shade / lock screen
    window.__vbForcePauseMedia = function() {
      window.__vbLastUserGestureTs = Date.now();
      window.__vbIsAppBackgrounded = false;
      try {
        document.querySelectorAll('video, audio').forEach((m) => origPause.call(m));
      } catch (e) {}
    };

    // Helper called by Flutter when the app transitions to background
    window.__vbResumeBackgroundMedia = function() {
      if (window.__vbAllowBackgroundPlay === false) return;
      window.__vbIsAppBackgrounded = true;
      try {
        document.querySelectorAll('video, audio').forEach((m) => {
          if (m.paused && !m.ended && m.currentTime > 0 && m.readyState >= 2) {
            m.play().catch(() => {});
          }
        });
      } catch (e) {}
    };

    // Lockscreen / Notification MediaSession controls
    if ('mediaSession' in navigator) {
      const syncMediaSession = () => {
        const video = document.querySelector('video');
        if (!video) return;
        try {
          navigator.mediaSession.setActionHandler('play', () => video.play().catch(() => {}));
          navigator.mediaSession.setActionHandler('pause', () => {
            window.__vbLastUserGestureTs = Date.now();
            origPause.call(video);
          });
          navigator.mediaSession.setActionHandler('seekbackward', () => {
            video.currentTime = Math.max(0, video.currentTime - 10);
          });
          navigator.mediaSession.setActionHandler('seekforward', () => {
            video.currentTime = Math.min(video.duration || 999999, video.currentTime + 10);
          });
        } catch (e) {}
      };
      setTimeout(syncMediaSession, 1200);
      setTimeout(syncMediaSession, 3500);
    }
  })();
  ''';

  /// Requests HTML5 Picture-in-Picture on the primary playing video element.
  static const String triggerVideoPipScript = r'''
  (async function() {
    const videos = Array.from(document.querySelectorAll('video'));
    const target = videos.find((v) => !v.paused && v.readyState >= 2) || videos[0];
    if (!target) return 'NO_VIDEO';
    try {
      if (document.pictureInPictureElement) {
        await document.exitPictureInPicture();
        return 'EXITED_PIP';
      }
      if (target.requestPictureInPicture) {
        await target.requestPictureInPicture();
        return 'ENTERED_PIP';
      }
      if (target.webkitSetPresentationMode) {
        target.webkitSetPresentationMode('picture-in-picture');
        return 'ENTERED_PIP';
      }
      return 'NOT_SUPPORTED';
    } catch (e) {
      return 'ERROR:' + (e.message || e);
    }
  })();
  ''';

  /// Lightweight Reader Mode: keeps only article / main content with clean typography.
  static const String toggleReaderModeScript = r'''
  (function() {
    const id = '__vb_reader_style';
    const existing = document.getElementById(id);
    if (existing) {
      existing.remove();
      document.body.dataset.vbReader = 'off';
      return 'OFF';
    }
    const style = document.createElement('style');
    style.id = id;
    style.textContent = `
      header, footer, nav, aside, .sidebar, .ads, .comments, iframe { display: none !important; }
      body { max-width: 720px !important; margin: 0 auto !important; padding: 20px !important;
             font-size: 18px !important; line-height: 1.7 !important; background: #faf8f5 !important; color: #1e1e1e !important; }
      img { max-width: 100% !important; height: auto !important; border-radius: 8px !important; }
    `;
    document.head.appendChild(style);
    document.body.dataset.vbReader = 'on';
    return 'ON';
  })();
  ''';

  /// Force Dark Mode CSS filter for websites without native dark theme.
  static const String toggleNightModeScript = r'''
  (function() {
    const id = '__vb_night_style';
    const existing = document.getElementById(id);
    if (existing) {
      existing.remove();
      return 'OFF';
    }
    const style = document.createElement('style');
    style.id = id;
    style.textContent = `
      html { filter: invert(0.92) hue-rotate(180deg) !important; background: #111 !important; }
      img, video, picture, canvas, svg { filter: invert(1) hue-rotate(180deg) !important; }
    `;
    document.head.appendChild(style);
    return 'ON';
  })();
  ''';
}
