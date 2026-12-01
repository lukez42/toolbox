// Passive WeChat Channels feed reporter + bottom-bar Download button helper for Siphon
// (injected by wx_channels_download as global.js).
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

  // --- Native Bottom Action Bar Download Button (next to Like / Share / Heart / Comment) ---
  // Hide the floating right-edge `.wx-sider` fallback button immediately via CSS so it
  // NEVER flashes while the video page is loading. Only reveal it as a safety net if no
  // bottom action bar is found after 6 seconds.
  var bottomBtnMounted = false;
  var fallbackRevealTimer = null;

  function installSiderHideStyle() {
    if (document.getElementById("siphon-sider-guard")) return;
    var root = document.head || document.documentElement;
    if (!root) return;
    var style = document.createElement("style");
    style.id = "siphon-sider-guard";
    style.textContent =
      "html:not(.siphon-allow-sider-fallback) .wx-sider { display: none !important; visibility: hidden !important; opacity: 0 !important; pointer-events: none !important; }";
    root.appendChild(style);
  }
  installSiderHideStyle();

  function scheduleSiderFallbackSafetyNet() {
    if (fallbackRevealTimer || bottomBtnMounted) return;
    fallbackRevealTimer = setTimeout(function () {
      fallbackRevealTimer = null;
      if (!bottomBtnMounted && !document.querySelector(".siphon-bottom-download-btn, .wx-home-download-btn, .wx-feed-download-btn")) {
        document.documentElement.classList.add("siphon-allow-sider-fallback");
      }
    }, 6000);
  }

  function wireDownloadButton($btn) {
    $btn.classList.add("siphon-bottom-download-btn");
    $btn.setAttribute("role", "button");
    $btn.setAttribute("aria-label", "下载");
    $btn.style.cursor = "pointer";
    $btn.onclick = function (event) {
      if (event) {
        event.stopPropagation();
      }
      if (typeof WXU !== "undefined" && typeof WXU.downloadBtnHandler === "function") {
        return WXU.downloadBtnHandler.call(this, event);
      }
    };
    if (typeof WXU !== "undefined" && typeof WXU.attach_download_dropdown_menu === "function") {
      try {
        WXU.attach_download_dropdown_menu($btn);
      } catch (e) {}
    }
  }

  function hideFallbackSider() {
    bottomBtnMounted = true;
    if (fallbackRevealTimer) {
      clearTimeout(fallbackRevealTimer);
      fallbackRevealTimer = null;
    }
    document.documentElement.classList.remove("siphon-allow-sider-fallback");
    var siders = document.querySelectorAll(".wx-sider");
    for (var i = 0; i < siders.length; i++) {
      siders[i].style.display = "none";
    }
  }

  function findBottomInteractRow() {
    // 1. Direct match on native .feed-interact or .click-box.op-item parent
    var interact = document.querySelector(".feed-interact");
    if (interact && interact.offsetParent !== null) return interact;

    var opItem = document.querySelector(".click-box.op-item");
    if (opItem && opItem.parentElement && opItem.offsetParent !== null) {
      return opItem.parentElement;
    }

    var oldOpr = document.querySelector(".full-opr-wrp");
    if (oldOpr && oldOpr.offsetParent !== null) return oldOpr;

    // 2. Structural fallback for WeChat 4.2.x bottom action bar:
    //    horizontal flex row in the lower 160px of the viewport with 3-5 compact icon+count children
    var vh = window.innerHeight || document.documentElement.clientHeight || 0;
    if (vh < 200) return null;
    var candidates = document.querySelectorAll("div");
    for (var i = 0; i < candidates.length; i++) {
      var el = candidates[i];
      if (el.children.length < 3 || el.children.length > 5) continue;
      var rect = el.getBoundingClientRect();
      if (rect.height < 28 || rect.height > 96 || rect.width < 120 || rect.width > 420) continue;
      if (rect.top < vh - 170 || rect.bottom > vh + 10) continue;
      var style = window.getComputedStyle(el);
      if (style.display.indexOf("flex") === -1) continue;
      if (style.flexDirection === "column" || style.flexDirection === "column-reverse") continue;

      // Verify children sit side-by-side horizontally and look like compact action buttons
      var validKids = 0;
      var lastRight = -1;
      var aligned = true;
      for (var k = 0; k < el.children.length; k++) {
        var kr = el.children[k].getBoundingClientRect();
        if (kr.width < 22 || kr.width > 95 || kr.height < 24 || kr.height > 90) {
          aligned = false;
          break;
        }
        if (lastRight >= 0 && kr.left < lastRight - 8) {
          aligned = false;
          break;
        }
        lastRight = kr.right;
        validKids++;
      }
      if (aligned && validKids >= 3) {
        return el;
      }
    }
    return null;
  }

  function makeMatchedBottomButton($row) {
    // Prefer official wx_channels_download Icons.download_btn2() when inside .feed-interact/.op-item row
    var hasOpItem = !!$row.querySelector(".op-item");
    if (hasOpItem && typeof Icons !== "undefined" && typeof Icons.download_btn2 === "function") {
      var $official = Icons.download_btn2();
      wireDownloadButton($official);
      return $official;
    }

    // Otherwise clone the last sibling (Comment button) so spacing, icon size, and typography match 1:1
    var $last = $row.lastElementChild;
    var svgMarkup =
      (typeof Icons !== "undefined" && Icons.download_icon2)
        ? Icons.download_icon2
        : '<svg viewBox="0 0 24 24" width="24" height="24" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round"><path d="M12 3v12m0 0l-4.5-4.5M12 15l4.5-4.5"/><path d="M4 17v2a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2v-2"/></svg>';

    if ($last) {
      var $clone = $last.cloneNode(true);
      // Replace the icon inside the cloned button
      var iconTarget = $clone.querySelector("svg, .op-icon, [class*='icon'], i");
      if (iconTarget) {
        var holder = document.createElement("div");
        holder.className = iconTarget.className || "";
        holder.style.cssText = "display:inline-flex;align-items:center;justify-content:center;width:28px;height:28px;color:inherit;background:none;-webkit-mask:none;mask:none;";
        holder.innerHTML = svgMarkup;
        var innerSvg = holder.querySelector("svg");
        if (innerSvg) {
          innerSvg.style.width = "24px";
          innerSvg.style.height = "24px";
          innerSvg.style.display = "block";
        }
        iconTarget.parentNode.replaceChild(holder, iconTarget);
      }
      // Replace count text (e.g. "112") with "下载"
      var walker = document.createTreeWalker($clone, NodeFilter.SHOW_TEXT, null, false);
      var textNodes = [];
      var tn;
      while ((tn = walker.nextNode())) {
        if (tn.nodeValue && tn.nodeValue.trim().length > 0) textNodes.push(tn);
      }
      if (textNodes.length > 0) {
        textNodes[textNodes.length - 1].nodeValue = "下载";
      }
      wireDownloadButton($clone);
      return $clone;
    }

    if (typeof Icons !== "undefined" && typeof Icons.download_btn2 === "function") {
      var $fallback = Icons.download_btn2();
      wireDownloadButton($fallback);
      return $fallback;
    }
    return null;
  }

  function ensureBottomDownloadButton() {
    try {
      // If official wx_channels_download already placed a bottom button, just clean up any duplicate
      var existingOfficial = document.querySelector(".wx-home-download-btn, .wx-feed-download-btn");
      if (existingOfficial && existingOfficial.offsetParent !== null) {
        hideFallbackSider();
        return;
      }

      var $row = findBottomInteractRow();
      if (!$row) return;
      if ($row.querySelector(".siphon-bottom-download-btn, .wx-home-download-btn, .wx-feed-download-btn")) {
        hideFallbackSider();
        return;
      }

      var $btn = makeMatchedBottomButton($row);
      if ($btn) {
        $row.appendChild($btn);
        hideFallbackSider();
      }
    } catch (e) {}
  }

  function startButtonObserver() {
    installSiderHideStyle();
    ensureBottomDownloadButton();
    scheduleSiderFallbackSafetyNet();
    if (!document.body) return;
    var debounce = null;
    var obs = new MutationObserver(function () {
      if (debounce) return;
      debounce = setTimeout(function () {
        debounce = null;
        ensureBottomDownloadButton();
      }, 120);
    });
    obs.observe(document.body, { childList: true, subtree: true });
    setInterval(ensureBottomDownloadButton, 1200);
  }

  function attachListeners() {
    if (typeof WXU === "undefined" || typeof WXU.onFeed !== "function") return false;
    WXU.onFeed(function (feed) {
      reportFeed(feed);
      setTimeout(ensureBottomDownloadButton, 150);
    });
    if (typeof WXU.onFetchFeedProfile === "function") WXU.onFetchFeedProfile(reportFeed);
    if (typeof WXU.onGotoNextFeed === "function") WXU.onGotoNextFeed(reportFeed);
    if (typeof WXU.onGotoPrevFeed === "function") WXU.onGotoPrevFeed(reportFeed);
    if (typeof WXU.onHomeFeedChanged === "function") WXU.onHomeFeedChanged(reportFeed);
    startButtonObserver();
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
