// SideStore Bridge content script.
// Only listens for "click", which a long-press never fires, so the
// long-press menu ("Download Linked File" etc.) keeps working normally.
// A plain tap on a matching link is sent to the universal link bridge,
// which iOS hands straight to the SideStoreBridge app (no popup).
(function () {
  "use strict";

  var BRIDGE_HOST = "wyatt-poole.github.io";
  var BRIDGE = "https://" + BRIDGE_HOST + "/ssb/";

  // Never rewrite links on the bridge site itself (its fallback page links
  // to the original .ipa and that would loop).
  if (location.hostname === BRIDGE_HOST) return;

  // Returns { kind: "install" | "source", target: "https://..." } or null.
  function classify(href) {
    var url;
    try { url = new URL(href, location.href); } catch (e) { return null; }
    var scheme = url.protocol.replace(":", "").toLowerCase();

    // altstore://source?url=X, sidestore://install?url=X
    if (scheme === "altstore" || scheme === "sidestore") {
      // Custom schemes don't parse host/search reliably everywhere, so do it by hand.
      var m = href.match(/^[a-z]+:\/\/([a-z]+)\/?\?(.*)$/i);
      if (!m) return null;
      var kind = m[1].toLowerCase();
      var target = new URLSearchParams(m[2]).get("url");
      if (!target || (kind !== "install" && kind !== "source")) return null;
      return { kind: kind, target: target };
    }

    if (scheme !== "https" && scheme !== "http") return null;
    var path = url.pathname.toLowerCase();
    if (path.endsWith(".ipa")) return { kind: "install", target: url.href };
    if (path.endsWith(".json")) return { kind: "source", target: url.href };
    // download.php?file=App.ipa style links
    if (/\.ipa(\b|$)/i.test(url.search)) return { kind: "install", target: url.href };
    return null;
  }

  function findLink(event) {
    var path = event.composedPath ? event.composedPath() : [];
    for (var i = 0; i < path.length; i++) {
      var el = path[i];
      if (el && el.tagName === "A" && el.getAttribute && el.getAttribute("href")) return el;
    }
    var t = event.target;
    return t && t.closest ? t.closest("a[href]") : null;
  }

  document.addEventListener("click", function (event) {
    // Only a plain single tap / left click.
    if (event.defaultPrevented || event.button !== 0) return;
    if (event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) return;

    var a = findLink(event);
    if (!a) return;
    // a.href is absolute; for altstore:// keep the raw text so nothing gets re-encoded.
    var raw = a.getAttribute("href").trim();
    var hit = classify(/^(alt|side)store:/i.test(raw) ? raw : a.href);
    if (!hit) return;

    event.preventDefault();
    event.stopImmediatePropagation();
    // Same tap, so iOS treats it as user-initiated and honors the universal link.
    window.top.location.href = BRIDGE + hit.kind + "/?url=" + encodeURIComponent(hit.target);
  }, true);
})();
