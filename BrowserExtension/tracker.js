(() => {
  let session = null;
  const videoId = () => {
    const u = new URL(location.href);
    return u.searchParams.get("v") || (u.pathname.startsWith("/shorts/") ? u.pathname.split("/")[2] : null);
  };
  function player() {
    return document.querySelector("#movie_player video.html5-main-video")
      || document.querySelector("ytmusic-player video")
      || document.querySelector("video.html5-main-video")
      || document.querySelector("video");
  }
  function title() {
    const pick = location.hostname === "music.youtube.com"
      ? document.querySelector("ytmusic-player-bar .title")
      : document.querySelector("ytd-watch-metadata h1") || document.querySelector("h1.ytd-watch-metadata");
    return pick?.textContent?.trim() || document.title.replace(/\s*[-–]\s*YouTube(?: Music)?\s*$/i,"").trim();
  }
  let meta = null;
  document.addEventListener("echolog:metadata-response", event => {
    if (event.detail?.id === videoId()) meta = event.detail;
  });
  function getMetadata(id) {
    if (typeof CustomEvent !== "undefined" && document.dispatchEvent) {
      document.dispatchEvent(new CustomEvent("echolog:metadata-request", {detail:{id}}));
    }
    const verified = meta?.id === id ? meta : {};
    return {...verified, title: verified.title || title(), host: location.hostname};
  }
  function send(s) {
    if (s.sent || s.sending || !s.event) return;
    s.sending = true;
    try {
      chrome.runtime.sendMessage({type:"play",event:s.event},(reply)=>{
        s.sending = false;
        if (!chrome.runtime.lastError && reply?.ok) s.sent = true;
      });
    } catch { s.sending = false; }
  }
  function tick(event) {
    const id = videoId(), v = player();
    if (!id || !v || !Number.isFinite(v.currentTime)) { session = null; return; }
    // Ignore search previews and unrelated media elements.
    if (event?.target && event.target.tagName === "VIDEO" && event.target !== v) return;
    const now = performance.now(), pos = v.currentTime;
    const ad = Boolean(document.querySelector("#movie_player.ad-showing, .html5-video-player.ad-showing"));
    const active = !v.paused && !v.ended && !v.seeking && !ad;
    if (!session || session.id !== id || session.video !== v || (pos < 3 && session.pos > 8)) {
      session = {id, video:v, pos, time:now, active, elapsed:0, counted:false, sending:false, sent:false};
      return;
    }
    const s = session, delta = pos - s.pos, wall = (now - s.time) / 1000;
    const rate = Math.max(0.25,v.playbackRate || 1);
    const seeking = v.seeking || event?.type === "seeking" || event?.type === "seeked";
    if (s.active && !ad && !seeking && delta > 0 && wall > 0 && delta <= wall * rate + 1.2) {
      // Accept legitimate long background intervals; media seek events reset the baseline.
      s.elapsed += Math.min(delta/rate,wall+0.25);
    }
    s.pos = pos; s.time = now; s.active = active;
    const threshold = Number.isFinite(v.duration) && v.duration > 0 ? Math.min(30,v.duration/2) : 30;
    if (!s.counted && s.elapsed >= threshold && !ad && (!s.lastClassify || now - s.lastClassify >= 5000)) {
      s.lastClassify = now;
      const metadata = getMetadata(id);
      const name = metadata.title;
      if (name && name !== "YouTube" && name !== "YouTube Music" && EchoLogClassifier.accepts(metadata)) {
        s.counted = true;
        s.event = {id:crypto.randomUUID(),title:name,source:location.hostname === "music.youtube.com" ? "YouTube Music" : "YouTube",youtubeID:id};
      }
    }
    if (s.counted && !s.sent) send(s);
  }
  // Media events continue when background timer callbacks get throttled.
  for (const type of ["timeupdate","playing","pause","seeking","seeked","ended","loadedmetadata","ratechange"]) {
    document.addEventListener(type,tick,true);
  }
  document.addEventListener("visibilitychange",tick);
  document.addEventListener("yt-navigate-finish",tick);
  setInterval(tick,1000);
  tick();
})();
