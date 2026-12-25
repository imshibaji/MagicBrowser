/// On-demand JavaScript injected into InAppWebView when the user taps the
/// red Detect/Download button.
///
/// Detects ONLY the single MAIN video on the current page using weighted
/// scoring (playing state, controls, duration, rendered size, intrinsic
/// resolution) while ignoring tiny thumbnail/hover preview clips, ad videos,
/// and 400+ link scans.
const String kVideoSnifferUserScript = r'''
(function() {
  const videoExtRegex = /\.(mp4|webm|mkv|mov|m4v|m3u8|mpd|mp3|m4a|aac|ogg|wav|flac)(\?.*|#.*)?$/i;
  const ignoreUrlRegex = /(thumb|thumbnail|thumbs|preview|previews|sprite|hover|teaser|adserver|doubleclick|googlesyndication|banner_ad|popunder|\.(ts|m4s|vtt|srt|jpg|jpeg|png|webp|gif)(\?.*|#.*)?$)/i;

  function resolveUrl(raw) {
    if (!raw || typeof raw !== 'string') return '';
    try { return new URL(raw, window.location.href).href; } catch (e) { return raw; }
  }

  function isValidUrl(url) {
    if (!url || typeof url !== 'string') return false;
    if (url.startsWith('blob:') || url.startsWith('data:')) return false;
    if (!(url.startsWith('http://') || url.startsWith('https://'))) return false;
    return !ignoreUrlRegex.test(url);
  }

  function guessStreamType(url, mime) {
    const u = (url || '').toLowerCase();
    const m = (mime || '').toLowerCase();
    if (u.includes('.m3u8') || m.includes('mpegurl')) return 'hls';
    if (u.includes('.mpd') || m.includes('dash+xml')) return 'dash';
    return 'direct';
  }

  function getPagePoster() {
    try {
      const m = document.querySelector(
        'meta[property="og:image"], meta[property="og:image:secure_url"], meta[name="twitter:image"], link[rel="image_src"]'
      );
      const val = m && (m.getAttribute('content') || m.getAttribute('href'));
      return val ? resolveUrl(val) : null;
    } catch (e) {
      return null;
    }
  }

  function reportDrm(video) {
    try {
      if (window.flutter_inappwebview && window.flutter_inappwebview.callHandler) {
        window.flutter_inappwebview.callHandler('onDrmDetected', {
          title: document.title || 'Protected video',
          pageUrl: window.location.href,
          isPlaying: !video.paused,
        });
      }
    } catch (e) {}
  }

  function reportVideo(payload) {
    const resolved = resolveUrl(payload.url);
    if (!isValidUrl(resolved)) return false;
    payload.url = resolved;
    try {
      if (window.flutter_inappwebview && window.flutter_inappwebview.callHandler) {
        window.flutter_inappwebview.callHandler('onVideoDetected', payload);
        return true;
      }
    } catch (e) {}
    return false;
  }

  function bestUrlForVideo(video) {
    const candidates = [
      video.currentSrc,
      video.src,
      video.getAttribute('data-src'),
      video.getAttribute('data-video'),
      video.getAttribute('data-video-url'),
    ];
    for (let i = 0; i < candidates.length; i++) {
      const u = resolveUrl(candidates[i]);
      if (isValidUrl(u)) return { url: u, mime: u.toLowerCase().includes('.webm') ? 'video/webm' : 'video/mp4' };
    }
    const sources = video.querySelectorAll('source');
    for (let j = 0; j < sources.length; j++) {
      const u = resolveUrl(sources[j].src || sources[j].getAttribute('data-src'));
      if (isValidUrl(u)) return { url: u, mime: sources[j].type || 'video/mp4' };
    }
    return null;
  }

  function collectVideos(doc, out) {
    try {
      if (!doc || !doc.querySelectorAll) return;
      const list = doc.querySelectorAll('video');
      for (let i = 0; i < list.length; i++) out.push(list[i]);
      const frames = doc.querySelectorAll('iframe');
      for (let j = 0; j < frames.length; j++) {
        try {
          if (frames[j].contentDocument) collectVideos(frames[j].contentDocument, out);
        } catch (e) {}
      }
    } catch (e) {}
  }

  function scoreVideo(v) {
    const rect = v.getBoundingClientRect();
    const rw = rect.width || 0;
    const rh = rect.height || 0;
    const dur = isFinite(v.duration) && v.duration > 0 ? v.duration : 0;
    const playing = !v.paused && !v.ended && v.currentTime >= 0;

    // Hard-reject any video shorter than 10 seconds
    if (dur > 0 && dur < 10) return -1;
    // Hard-reject thumbnail/preview card videos without player controls
    if ((rw < 240 || rh < 135) && !v.controls) return -1;
    if (!v.controls && v.closest && v.closest('[class*="thumb" i], [class*="preview" i], [class*="poster" i]')) return -1;
    // Reject short muted/looping background clips
    if (v.loop && v.muted && !v.controls && dur < 30) return -1;

    let score = 0;
    if (playing && !v.muted) score += 1000;
    else if (playing) score += 400;
    if (v.controls) score += 250;
    score += Math.min(dur, 7200) * 1.5;
    score += (rw * rh) / 1000;
    if ((v.videoWidth || 0) >= 320) score += 150;
    if (v.mediaKeys) score += 50;
    return score;
  }

  function scanMainVideo() {
    const videos = [];
    collectVideos(document, videos);

    let bestVideo = null;
    let bestScore = -1;
    let bestMedia = null;

    for (let i = 0; i < videos.length; i++) {
      const v = videos[i];
      const sc = scoreVideo(v);
      if (sc < 0) continue;
      if (v.mediaKeys) {
        if (sc > bestScore) {
          bestScore = sc;
          bestVideo = v;
          bestMedia = null;
        }
        continue;
      }
      const media = bestUrlForVideo(v);
      if (media && sc > bestScore) {
        bestScore = sc;
        bestVideo = v;
        bestMedia = media;
      }
    }

    if (bestVideo) {
      if (bestVideo.mediaKeys && !bestMedia) {
        reportDrm(bestVideo);
        return 0;
      }
      if (bestMedia) {
        const poster = bestVideo.poster ? resolveUrl(bestVideo.poster) : getPagePoster();
        return reportVideo({
          url: bestMedia.url,
          title: document.title || 'Web Video',
          pageUrl: window.location.href,
          streamType: guessStreamType(bestMedia.url, bestMedia.mime),
          mimeType: bestMedia.mime,
          width: bestVideo.videoWidth || null,
          height: bestVideo.videoHeight || null,
          duration: isFinite(bestVideo.duration) ? bestVideo.duration : null,
          poster: poster,
        }) ? 1 : 0;
      }
    }

    // Fallback 1: OpenGraph / Twitter main stream meta tag
    try {
      const meta = document.querySelector(
        'meta[property="og:video"], meta[property="og:video:url"], meta[property="og:video:secure_url"], meta[name="twitter:player:stream"]'
      );
      const metaUrl = meta && resolveUrl(meta.getAttribute('content'));
      if (isValidUrl(metaUrl) && videoExtRegex.test(metaUrl)) {
        return reportVideo({
          url: metaUrl,
          title: document.title || 'Web Video',
          pageUrl: window.location.href,
          streamType: guessStreamType(metaUrl, ''),
          mimeType: 'video/mp4',
          poster: getPagePoster(),
        }) ? 1 : 0;
      }
    } catch (e) {}

    // Fallback 2: Single best loaded stream from PerformanceResourceTiming
    try {
      if (window.performance && performance.getEntriesByType) {
        const entries = performance.getEntriesByType('resource');
        let bestEntry = null;
        let bestRank = -1;
        for (let i = 0; i < entries.length; i++) {
          const e = entries[i];
          const rUrl = resolveUrl(e && e.name);
          if (!isValidUrl(rUrl) || !videoExtRegex.test(rUrl)) continue;
          const lower = rUrl.toLowerCase();
          const isManifest = lower.includes('.m3u8') || lower.includes('.mpd');
          const size = e.transferSize || e.encodedBodySize || 0;
          const rank = (isManifest ? 1e9 : 0) + size;
          if (rank > bestRank) {
            bestRank = rank;
            bestEntry = rUrl;
          }
        }
        if (bestEntry) {
          return reportVideo({
            url: bestEntry,
            title: document.title || 'Web Video',
            pageUrl: window.location.href,
            streamType: guessStreamType(bestEntry, ''),
            mimeType: bestEntry.toLowerCase().includes('.webm') ? 'video/webm' : 'video/mp4',
            poster: getPagePoster(),
          }) ? 1 : 0;
        }
      }
    } catch (e) {}

    return 0;
  }

  window.__vidBrowserSnifferInstalled = true;
  window.__vidBrowserScanNow = scanMainVideo;
})();
''';
