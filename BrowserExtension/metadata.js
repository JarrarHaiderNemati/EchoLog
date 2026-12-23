// Main-world bridge: only return metadata for the video currently being played.
(() => {
  document.addEventListener("echolog:metadata-request", (event) => {
    const requested = event.detail?.id;
    if (typeof requested !== "string" || !requested) return;
    const player = document.getElementById("movie_player") || document.querySelector("ytmusic-player");
    let current;
    try { current = player?.getPlayerResponse?.(); } catch {}
    const response = [current, window.ytInitialPlayerResponse].find(
      r => r?.videoDetails?.videoId === requested
    );
    const details = response?.videoDetails || {};
    const microformat = response?.microformat?.playerMicroformatRenderer || {};
    let category = microformat.category || "";
    // Only trust page meta when its canonical URL matches the requested video.
    if (!category) {
      try {
        const canonical = new URL(document.querySelector('link[rel="canonical"]')?.href || "");
        if (canonical.searchParams.get("v") === requested) {
          category = document.querySelector('meta[itemprop="genre"]')?.content || "";
        }
      } catch {}
    }
    document.dispatchEvent(new CustomEvent("echolog:metadata-response", {
      detail: {id: requested, title: details.title || "", author: details.author || "",
        category, musicVideoType: details.musicVideoType || microformat.musicVideoType || ""}
    }));
  });
})();
