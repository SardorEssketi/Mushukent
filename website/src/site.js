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
        } else if (href === "/feed" || href === "/map" || href === "/forum") {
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
  // Live posts. The HTML ships three demo posts in the statuses section; crawlers, social previews,
  // visitors without JavaScript and every failure keep them. Once the section comes near the
  // screen, each one is replaced by the newest active post of its kind with a photo, read
  // anonymously from the public API on this origin (which already hides removed, hidden and
  // suspended content). Only the photo, the pet's name, a shortened text and, for a lost pet, its
  // district are shown: never the author, contacts or coordinates. API text goes in as text
  // (textContent), never as markup. A timeout, an error or no suitable post leaves the demo post.
  var live = document.querySelector ? document.querySelector(".status-grid") : null;
  var openLabel = live && live.getAttribute ? live.getAttribute("data-live-open") : null;
  if (openLabel && typeof fetch === "function" && typeof Promise === "function") {
    var limit = 3000;
    var lang = root.lang === "en" || root.lang === "uz" ? root.lang : "ru";
    var withTimeout = function (promise, onTimeout) {
      var timer;
      return Promise.race([promise, new Promise(function (_, reject) {
        timer = setTimeout(function () { if (onTimeout) onTimeout(); reject(new Error("timeout")); }, limit);
      })]).then(function (value) { clearTimeout(timer); return value; },
        function (error) { clearTimeout(timer); throw error; });
    };
    var getJson = function (url) {
      var controller = typeof AbortController === "function" ? new AbortController() : null;
      return withTimeout(new Promise(function (resolve) {
        resolve(fetch(url, {
          credentials: "omit",
          headers: { Accept: "application/json" },
          signal: controller ? controller.signal : undefined
        }));
      }).then(function (response) {
        if (!response.ok) throw new Error("HTTP " + response.status);
        return response.json();
      }), function () { if (controller) controller.abort(); });
    };
    var itemsOf = function (body) {
      return body && body.success === true && body.data && Array.isArray(body.data.items) ? body.data.items : [];
    };
    // Same-origin paths (local /media/) or HTTPS (the public media bucket); nothing else.
    var mediaUrl = function (value) {
      if (typeof value !== "string" || !value) return null;
      try {
        var url = new URL(value, location.href);
        if (url.protocol === "https:" || url.origin === location.origin) return url.href;
      } catch (_) {}
      return null;
    };
    var clip = function (value, max) {
      var chars = Array.from(String(value || "").replace(/\s+/g, " ").trim());
      if (chars.length <= max) return chars.join("");
      var cut = chars.slice(0, max - 1).join("");
      var space = cut.lastIndexOf(" ");
      if (space > max * 0.6) cut = cut.slice(0, space);
      return cut.replace(/[\s.,;:!?…-]+$/, "") + "…";
    };
    // The app's district lookup (frontend/lib/core/location/tashkent_districts.dart).
    var inRing = function (ring, lat, lon) {
      var inside = false;
      var count = Math.floor(ring.length / 2);
      for (var i = 0, j = count - 1; i < count; j = i++) {
        var yi = ring[2 * i], xi = ring[2 * i + 1], yj = ring[2 * j], xj = ring[2 * j + 1];
        if ((yi > lat) !== (yj > lat) && lon < (xj - xi) * (lat - yi) / (yj - yi) + xi) inside = !inside;
      }
      return inside;
    };
    var districtAt = function (data, point) {
      if (!data || !Array.isArray(data.districts) || !point) return null;
      var lat = point.latitude, lon = point.longitude;
      if (typeof lat !== "number" || typeof lon !== "number") return null;
      for (var d = 0; d < data.districts.length; d++) {
        var district = data.districts[d];
        for (var r = 0; district && Array.isArray(district.rings) && r < district.rings.length; r++) {
          if (inRing(district.rings[r], lat, lon) && typeof district[lang] === "string") return district[lang];
        }
      }
      return null;
    };
    var kinds = {
      lost: { url: "/api/v1/lost-pets?limit=10", type: "lost_pet", path: "/lost-pets/",
              name: function (item) { return item.pet_name; }, text: function (item) { return item.additional_info; } },
      help: { url: "/api/v1/feed?filter=needs_help&limit=10", type: "observation", path: "/posts/",
              name: function (item) { return item.cat && item.cat.name; }, text: function (item) { return item.description; } },
      home: { url: "/api/v1/adoption-posts?limit=10", type: "adoption", path: "/adoption-posts/",
              name: function (item) { return item.pet_name; }, text: function (item) { return item.additional_info; } }
    };
    var contact = /\+?\d[\d\s().-]{5,}\d|@[a-z0-9_]{3,}|https?:|www\.|t\.me\//i;
    // The newest suitable item (the API lists newest first), as plain strings for the card.
    var pick = function (kind, items, districts) {
      var spec = kinds[kind];
      for (var i = 0; i < items.length; i++) {
        var item = items[i];
        if (!item || item.item_type !== spec.type || item.is_resolved === true) continue;
        if (kind === "help" && item.kind !== "needs_help") continue;
        if (typeof item.id !== "string" || !/^[0-9a-f-]{36}$/i.test(item.id)) continue;
        var photo = mediaUrl(item.photo_url);
        var thumb = mediaUrl(item.thumb_url);
        if (!photo) continue;
        var district = kind === "lost" ? districtAt(districts, item.last_seen_location) : null;
        if (kind === "lost" && !district) continue;
        var name = spec.name(item);
        // A phone number, handle or link typed into the text is a contact: not on the homepage.
        if (contact.test(String(name || "") + " " + String(spec.text(item) || ""))) continue;
        return {
          name: clip(typeof name === "string" && name.trim() ? name : live.getAttribute("data-live-unnamed"), 40),
          text: clip(spec.text(item), 100),
          district: district,
          // A lost card is wide: the 480 px thumbnail, or the full photo where that is too small.
          src: kind === "lost" || !thumb ? photo : thumb,
          srcset: kind === "lost" && thumb ? thumb + " 480w, " + photo + " 1920w" : null,
          href: spec.path + item.id + (attribution.utm_source ? "?src=" + attribution.utm_source : "")
        };
      }
      return null;
    };
    var preload = function (post, sizes) {
      return withTimeout(new Promise(function (resolve, reject) {
        var image = new Image();
        image.onload = resolve;
        image.onerror = reject;
        if (post.srcset) {
          image.sizes = sizes;
          image.srcset = post.srcset;
        }
        image.src = post.src;
      }));
    };
    var setText = function (node, text) {
      if (!node) return;
      for (var i = node.childNodes.length - 1; i >= 0; i--) {
        if (node.childNodes[i].nodeType === 3) {
          node.childNodes[i].nodeValue = text;
          return;
        }
      }
      node.appendChild(document.createTextNode(text));
    };
    // Same elements, same classes: only the photo, the texts and the link change.
    var show = function (tile, post) {
      var card = tile.querySelector(".post");
      var image = tile.querySelector(".photo img");
      var title = tile.querySelector(".post-body h3");
      var text = tile.querySelector(".post-body > p");
      var place = tile.querySelector(".post-seen b");
      var link = tile.querySelector(".post-body a");
      if (!card || !image || !title || !text || !link || (post.district && !place)) return;
      var picture = image.parentNode;
      var sources = picture.querySelectorAll("source");
      for (var i = 0; i < sources.length; i++) picture.removeChild(sources[i]);
      if (post.srcset) image.setAttribute("srcset", post.srcset); else image.removeAttribute("srcset");
      image.setAttribute("src", post.src);
      image.setAttribute("alt", post.name);
      title.textContent = post.name;
      text.textContent = post.text;
      if (post.district) setText(place, post.district);
      link.setAttribute("href", post.href);
      setText(link, openLabel);
      card.classList.add("is-live");
    };
    var start = function () {
      var districtsUrl = live.getAttribute("data-live-districts");
      var districts = districtsUrl ? getJson(districtsUrl).catch(function () { return null; }) : null;
      Object.keys(kinds).forEach(function (kind) {
        var tile = live.querySelector(".status-" + kind);
        var image = tile && tile.querySelector(".photo img");
        if (!image) return;
        Promise.all([getJson(kinds[kind].url), kind === "lost" ? districts : null]).then(function (results) {
          var post = pick(kind, itemsOf(results[0]), results[1]);
          if (!post) return;
          return preload(post, image.getAttribute("sizes")).then(function () { show(tile, post); });
        }).catch(function () {});
      });
    };
    if (typeof IntersectionObserver === "function") {
      var watcher = new IntersectionObserver(function (entries) {
        if (entries.some(function (entry) { return entry.isIntersecting; })) {
          watcher.disconnect();
          start();
        }
      }, { rootMargin: "800px 0px" });
      watcher.observe(live);
    } else {
      start();
    }
  }
})();
