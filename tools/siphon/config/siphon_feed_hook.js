// Passive WeChat Channels feed reporter for Siphon (injected by wx_channels_download).
// Zero extra requests to WeChat servers — only forwards feed metadata already loaded
// in WeChat Desktop to Siphon's localhost-only listener (http://127.0.0.1:2024/api/feed).
(function () {
  if (window.__siphonFeedHookInstalled) return;
  window.__siphonFeedHookInstalled = true;

  var lastReportedAt = {};

  function extractId(feed) {
    if (!feed || typeof feed !== "object") return "";
    return String(feed.id || feed.objectId || "");
  }

  function hasVideoMedia(feed) {
    try {
      var media = feed && feed.objectDesc && feed.objectDesc.media;
      if (Array.isArray(media) && media.length > 0 && media[0] && media[0].url) {
        return true;
      }
      if (feed && feed.url) return true;
    } catch (e) {}
    return false;
  }

  function postFeed(feed) {
    try {
      if (typeof WXU !== "undefined" && typeof WXU.request === "function") {
        WXU.request({
          method: "POST",
          url: "http://127.0.0.1:2024/api/feed",
          body: feed,
        }).catch(function () {});
        return;
      }
    } catch (e) {}

    try {
      if (typeof fetch === "function") {
        fetch("http://127.0.0.1:2024/api/feed", {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify(feed),
        }).catch(function () {});
      }
    } catch (e) {}
  }

  function reportFeed(raw) {
    try {
      if (!raw || typeof raw !== "object") return;
      var feed = raw.object && raw.object.objectDesc ? raw.object : raw;
      var id = extractId(feed);
      if (!id) return;

      var now = Date.now();
      var rich = hasVideoMedia(feed);
      var prev = lastReportedAt[id];
      // Deduplicate rapid duplicate events (within 4s) unless upgrading to rich media payload
      if (prev && (now - prev.ts) < 4000 && (!rich || prev.rich)) return;
      lastReportedAt[id] = { ts: now, rich: rich };

      postFeed(feed);
    } catch (e) {}
  }

  function attachListeners() {
    if (typeof WXU === "undefined" || typeof WXU.onFeed !== "function") return false;
    WXU.onFeed(reportFeed);
    if (typeof WXU.onFetchFeedProfile === "function") WXU.onFetchFeedProfile(reportFeed);
    if (typeof WXU.onGotoNextFeed === "function") WXU.onGotoNextFeed(reportFeed);
    if (typeof WXU.onGotoPrevFeed === "function") WXU.onGotoPrevFeed(reportFeed);
    if (typeof WXU.onHomeFeedChanged === "function") WXU.onHomeFeedChanged(reportFeed);
    return true;
  }

  if (!attachListeners()) {
    var attempts = 0;
    var timer = setInterval(function () {
      attempts++;
      if (attachListeners() || attempts >= 40) {
        clearInterval(timer);
      }
    }, 250);
  }
})();
