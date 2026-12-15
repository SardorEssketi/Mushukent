(function () {
  "use strict";
  var root = document.documentElement;
  var toggle = document.querySelector(".theme-toggle");
  var menu = document.querySelector(".menu-toggle");
  var mobile = document.getElementById("mobile-nav");
  try {
    var saved = localStorage.getItem("mushukistan-site-theme");
    if (saved === "light" || saved === "dark") root.dataset.theme = saved;
  } catch (_) {}
  function isDark() {
    return root.dataset.theme === "dark" || (root.dataset.theme !== "light" && matchMedia("(prefers-color-scheme: dark)").matches);
  }
  // Campaign attribution (QR codes, links): only src / utm_source / utm_medium / utm_campaign,
  // and only short lowercase slugs we chose ourselves ("expo", "flyer"). Every other query
  // parameter (click ids such as fbclid, anything personal) is never read or sent.
  var attribution = {};
  try {
    var params = new URLSearchParams(location.search || "");
    var slug = function (value) { return /^[a-z0-9_-]{1,32}$/.test(value || "") ? value : null; };
    var source = slug(params.get("src")) || slug(params.get("utm_source"));
    if (source) attribution.utm_source = source;
    if (slug(params.get("utm_medium"))) attribution.utm_medium = params.get("utm_medium");
    if (slug(params.get("utm_campaign"))) attribution.utm_campaign = params.get("utm_campaign");
  } catch (_) {}
  // Carry the source on: to Google Play as an install referrer (read by the Android app on its
  // first launch) and to the web app as ?src=.
  if (attribution.utm_source && document.querySelectorAll) {
    var referrer = Object.keys(attribution).map(function (key) {
      return key + "=" + attribution[key];
    }).join("&");
    try {
      document.querySelectorAll("a[href]").forEach(function (link) {
        var href = link.getAttribute("href");
        if (href.indexOf("https://play.google.com/store/apps/details?") === 0) {
          link.setAttribute("href", href + "&referrer=" + encodeURIComponent(referrer));
        } else if (href === "/feed" || href === "/map") {
          link.setAttribute("href", href + "?src=" + attribution.utm_source);
        }
      });
    } catch (_) {}
  }
  // Cookieless page-view beacon: no cookies, no storage, no person profile. It uses PostHog's
  // cookieless server hash mode (same payload as posthog-js cookieless_mode "always"): PostHog
  // derives a visitor and session id from a daily-rotating salted hash on its servers, so daily
  // unique visitors and sessions are counted without a persistent identifier. Requires "Cookieless
  // server hash mode" in the PostHog project settings. The token is a public write-only key.
  // Sent only from our own hosts, so copies of this page elsewhere do not count as visits. The
  // page address and referrer are sent without query string or fragment.
  try {
    var host = location.hostname;
    var ownHost = host === "mushukistan.uz" || host === "www.mushukistan.uz";
    if (ownHost && navigator.doNotTrack !== "1") {
      var timezone;
      try { timezone = Intl.DateTimeFormat().resolvedOptions().timeZone; } catch (_) {}
      var referrerUrl = null;
      try { referrerUrl = document.referrer ? new URL(document.referrer) : null; } catch (_) {}
      var properties = {
        $cookieless_mode: true,
        $process_person_profile: false,
        $lib: "mushukistan-site",
        $raw_user_agent: navigator.userAgent,
        $timezone: timezone,
        $current_url: "https://" + host + location.pathname,
        $host: host,
        $pathname: location.pathname,
        $referrer: referrerUrl ? referrerUrl.origin + "/" : "$direct",
        $referring_domain: referrerUrl ? referrerUrl.hostname : "$direct",
        $screen_width: screen.width,
        $screen_height: screen.height,
        $language: navigator.language,
        site_lang: root.lang
      };
      Object.keys(attribution).forEach(function (key) { properties[key] = attribution[key]; });
      fetch("https://eu.i.posthog.com/i/v0/e/", {
        method: "POST",
        keepalive: true,
        headers: { "Content-Type": "text/plain" },
        body: JSON.stringify({
          api_key: "phc_mmQo5L8B4scoCC4dg4ofuxuncefhwoAdMpcHrFSU3PCm",
          event: "$pageview",
          distinct_id: "$posthog_cookieless",
          properties: properties
        })
      }).catch(function () {});
    }
  } catch (_) {}
  if (toggle) {
    toggle.setAttribute("aria-pressed", String(isDark()));
    toggle.addEventListener("click", function () {
      root.dataset.theme = isDark() ? "light" : "dark";
      toggle.setAttribute("aria-pressed", String(isDark()));
      try { localStorage.setItem("mushukistan-site-theme", root.dataset.theme); } catch (_) {}
    });
  }
  if (menu && mobile) {
    menu.addEventListener("click", function () {
      var expanded = menu.getAttribute("aria-expanded") === "true";
      menu.setAttribute("aria-expanded", String(!expanded));
      menu.setAttribute("aria-label", expanded ? menu.dataset.openLabel : menu.dataset.closeLabel);
      mobile.hidden = expanded;
    });
    mobile.addEventListener("click", function (event) {
      if (event.target.closest("a")) {
        mobile.hidden = true;
        menu.setAttribute("aria-expanded", "false");
        menu.setAttribute("aria-label", menu.dataset.openLabel);
      }
    });
    document.addEventListener("keydown", function (event) {
      if (event.key === "Escape" && !mobile.hidden) {
        mobile.hidden = true;
        menu.setAttribute("aria-expanded", "false");
        menu.setAttribute("aria-label", menu.dataset.openLabel);
        menu.focus();
      }
    });
  }
  // A hairline under the bar once the page has scrolled. Hide the bar while scrolling down;
  // bring it back on a short scroll up. It stays visible
  // near the top, while the mobile menu is open, and while a header control has focus.
  var header = document.querySelector(".site-header");
  if (header) {
    var lastY = window.scrollY;
    var ticking = false;
    var update = function () {
      ticking = false;
      var y = Math.max(0, window.scrollY);
      header.classList.toggle("is-scrolled", y > 8);
      var delta = y - lastY;
      var pinned = y <= header.offsetHeight || (mobile && !mobile.hidden) || header.contains(document.activeElement);
      if (pinned) header.classList.remove("is-hidden");
      if (Math.abs(delta) < 8) return;
      if (!pinned) header.classList.toggle("is-hidden", delta > 0);
      lastY = y;
    };
    window.addEventListener("scroll", function () {
      if (!ticking) {
        ticking = true;
        requestAnimationFrame(update);
      }
    }, { passive: true });
    header.addEventListener("focusin", function () { header.classList.remove("is-hidden"); });
  }
})();
