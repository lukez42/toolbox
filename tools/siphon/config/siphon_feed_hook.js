// Passive WeChat Channels feed reporter for Siphon (injected by wx_channels_download).
// Zero extra requests to WeChat servers — only forwards feed metadata already loaded
// in WeChat Desktop to Siphon's localhost-only listener (http://127.0.0.1:2024/api/feed).
(function () {
  if (typeof WXU === "undefined" || window.__siphonFeedHookInstalled) return;
  window.__siphonFeedHookInstalled = true;

  var reportedHasMedia = {};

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

  function reportFeed(raw) {
    try {
      if (!raw || typeof raw !== "object") return;
      var feed = raw.object && raw.object.objectDesc ? raw.object : raw;
      var id = extractId(feed);
      if (!id) return;

      var rich = hasVideoMedia(feed);
      // Skip duplicate only if we already reported a rich payload for this id
      if (reportedHasMedia[id] && !rich) return;
      if (reportedHasMedia[id] === true) return;
      reportedHasMedia[id] = rich;

      if (typeof WXU.request === "function") {
        WXU.request({
          method: "POST",
          url: "http://127.0.0.1:2024/api/feed",
          body: feed,
        }).catch(function () {});
      } else if (typeof fetch === "function") {
        fetch("http://127.0.0.1:2024/api/feed", {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify(feed),
        }).catch(function () {});
      }
    } catch (e) {}
  }

  if (typeof WXU.onFeed === "function") WXU.onFeed(reportFeed);
  if (typeof WXU.onFetchFeedProfile === "function") WXU.onFetchFeedProfile(reportFeed);
  if (typeof WXU.onGotoNextFeed === "function") WXU.onGotoNextFeed(reportFeed);
  if (typeof WXU.onGotoPrevFeed === "function") WXU.onGotoPrevFeed(reportFeed);
  if (typeof WXU.onHomeFeedChanged === "function") WXU.onHomeFeedChanged(reportFeed);
})();
