/* Dock Buddy website: the scroll story.
 *
 * A Dock crowded with 24 apps sorts itself as you scroll: each app jumps into its folder, the
 * Dock closes up behind it, and at the end the Productivity folder opens above the Dock.
 *
 * The icons are Apple's own apps, rendered from macOS 26 in its light and dark icon styles
 * (assets/apps/light and assets/apps/dark; the page shows the set that matches the viewer's
 * light or dark mode). To change the demo, edit KEEP, FOLDERS, MESSY and BADGES; every app
 * named there needs a file in both folders and a name in NAMES. Timing lives in T.
 * Nothing here talks to the network.
 */
(function () {
  "use strict";

  // ---------- The demo ----------

  var NAMES = {
    finder: "Finder", safari: "Safari", photos: "Photos",
    messages: "Messages", mail: "Mail", facetime: "FaceTime", contacts: "Contacts",
    calendar: "Calendar", notes: "Notes", reminders: "Reminders", freeform: "Freeform", textedit: "TextEdit", preview: "Preview",
    music: "Music", tv: "TV", podcasts: "Podcasts", news: "News", games: "Games",
    settings: "System Settings", calculator: "Calculator", clock: "Clock", weather: "Weather", terminal: "Terminal", activity: "Activity Monitor"
  };

  var KEEP = ["finder", "safari", "photos"];         // stay in the Dock
  var FOLDERS = [                                   // the folders, in Dock order, named as Dock Buddy names them
    { name: "Social",        apps: ["messages", "mail", "facetime", "contacts"] },
    { name: "Productivity",  apps: ["calendar", "notes", "reminders", "freeform", "textedit", "preview"] },
    { name: "Entertainment", apps: ["music", "tv", "podcasts", "news", "games"] },
    { name: "Utilities",     apps: ["settings", "calculator", "clock", "weather", "terminal", "activity"] }
  ];
  var OPEN = 1;                                     // the folder that opens at the end (index in FOLDERS)
  // The Dock as it starts: everything, in no order (KEEP apps keep their order relative to each other)
  var MESSY = ["finder", "mail", "games", "calculator", "messages", "notes", "podcasts", "freeform",
    "news", "safari", "calendar", "weather", "tv", "facetime", "terminal", "reminders", "photos",
    "clock", "music", "contacts", "textedit", "settings", "preview", "activity"];
  var BADGES = { mail: "12", messages: "3", news: "5" };

  // Scroll progress (0 at the top of the story, 1 at its end) where each part happens
  var T = {
    sortStart: 0.07,   // first app lifts off
    sortEnd: 0.68,     // last app lands
    flight: 0.075,     // how long one jump takes
    pop: 0.035,        // a folder appearing
    openStart: 0.76,   // the folder opens
    openEnd: 0.92
  };

  // ---------- Setup ----------

  var story = document.querySelector("[data-story]");
  var stage = document.querySelector("[data-stage]");
  if (!story || !stage) return;

  var pin = story.querySelector("[data-pin]");
  var countEl = story.querySelector("[data-count]");
  var countBox = story.querySelector("[data-count-box]");
  var captionsEl = story.querySelector("[data-captions]");
  var captions = {};
  story.querySelectorAll("[data-caption]").forEach(function (el) { captions[el.dataset.caption] = el; });
  var nav = document.querySelector("[data-nav]");
  var reduceMotion = window.matchMedia("(prefers-reduced-motion: reduce)");


  function make(cls, parent) {
    var el = document.createElement("div");
    el.className = cls;
    (parent || stage).appendChild(el);
    return el;
  }

  var dock = make("dock");
  var divider = make("dock-divider");

  // Flights: each app that moves into a folder, in the order they jump
  var flights = {};
  var folders = FOLDERS.map(function (f, fi) {
    return { name: f.name, index: fi, apps: f.apps, el: null, tip: null, w: 0, cx: 0, size: 0 };
  });
  var flyOrder = [];
  folders.forEach(function (f) { f.apps.forEach(function (id, k) { flyOrder.push({ id: id, folder: f, cell: k }); }); });
  var stagger = (T.sortEnd - T.flight - T.sortStart) / Math.max(1, flyOrder.length - 1);
  flyOrder.forEach(function (fl, i) {
    fl.start = T.sortStart + i * stagger;
    fl.land = fl.start + T.flight;
    flights[fl.id] = fl;
  });
  folders.forEach(function (f, i) {
    var first = flights[f.apps[0]], last = flights[f.apps[f.apps.length - 1]];
    var next = folders[i + 1];
    f.appear = first.start - 0.01;
    // A folder shows its name while its apps arrive, until the next folder takes over
    f.busyFrom = first.start - 0.005;
    f.busyTo = next ? flights[next.apps[0]].start - 0.017 : last.land + 0.02;
  });

  // Folders go behind the apps so the minis sit on top of their tile
  folders.forEach(function (f) { f.el = make("folder"); });

  // An app icon in the light or dark style, following the viewer's light or dark mode
  function icon(id) {
    return '<picture><source media="(prefers-color-scheme: dark)" srcset="/assets/apps/dark/' + id + '.webp">' +
      '<img src="/assets/apps/light/' + id + '.webp" alt="" draggable="false"></picture>';
  }

  var apps = {};
  MESSY.forEach(function (id) {
    var el = make("app");
    el.innerHTML = icon(id);
    var badge = null;
    if (BADGES[id]) {
      badge = document.createElement("span");
      badge.className = "badge";
      badge.textContent = BADGES[id];
      el.appendChild(badge);
    }
    apps[id] = { id: id, el: el, badge: badge, flight: flights[id] || null, cx: 0 };
  });

  var trash = make("trash");
  trash.innerHTML = icon("trash");

  folders.forEach(function (f) {
    f.tip = make("tip");
    f.tip.textContent = f.name;
  });

  // The grid that opens above one folder, as the Dock's own grid does
  var openFolder = folders[OPEN];
  var sheet = make("sheet");
  var sheetTitle = make("sheet-title", sheet);
  sheetTitle.textContent = openFolder.name;
  var sheetNames = openFolder.apps.map(function (id) {
    var n = make("sheet-name");
    n.textContent = NAMES[id];
    return n;
  });
  // Copies of the folder's apps rise into the grid, so the folder in the Dock keeps its minis
  var sheetApps = openFolder.apps.map(function (id) {
    var c = apps[id].el.cloneNode(true);
    var b = c.querySelector(".badge");
    if (b) b.remove();
    c.style.opacity = 0;
    c.style.zIndex = 6;
    stage.appendChild(c);
    return c;
  });

  // Hero text the open folder may cover on a short screen; it steps back while the folder is open
  var heroParts = Array.prototype.slice.call(story.querySelectorAll(".hero h1, .hero .lede, .hero .actions, .hero .facts"));

  // ---------- Math ----------

  function clamp(v, a, b) { return v < a ? a : v > b ? b : v; }
  function lerp(a, b, t) { return a + (b - a) * t; }
  function prog(p, a, b) { return clamp((p - a) / (b - a), 0, 1); }
  function smooth(t) { return t * t * (3 - 2 * t); }
  function easeInOut(t) { return t < 0.5 ? 4 * t * t * t : 1 - Math.pow(-2 * t + 2, 3) / 2; }
  function easeOut(t) { return 1 - Math.pow(1 - t, 3); }
  function easeOutBack(t) { var c = 1.6; return 1 + (c + 1) * Math.pow(t - 1, 3) + c * Math.pow(t - 1, 2); }

  // ---------- Layout ----------

  var W = 0, H = 0, S = 64, Sm = 50, bottom = 56, countRect = null, heroRects = [];

  function rectIn(el, pr) {
    var r = el.getBoundingClientRect();
    return { top: r.top - pr.top, bottom: r.bottom - pr.top, left: r.left - pr.left, right: r.right - pr.left };
  }
  function overlaps(box, r) {
    return box.y < r.bottom && box.y + box.h > r.top && box.x < r.right && box.x + box.w > r.left;
  }

  function measure() {
    W = pin.clientWidth;
    H = pin.clientHeight;
    var gutter = W < 600 ? 14 : 24;
    // The tidy Dock (3 apps, a divider, 4 folders, the Trash) must fit with room to spare
    // (Icon pictures carry a little transparent margin, as macOS draws them, so they sit close together)
    S = Math.floor(Math.min(76, (W - 2 * gutter) / 9.1, H * 0.095));
    // The full Dock shrinks its icons to fit, as a real one does; on a phone it runs off the edges
    var fit = (W - 2 * gutter) / ((MESSY.length + 1) * 1.05 + 0.64);
    Sm = Math.max(fit, S * 0.62);
    bottom = W < 600 ? 50 : 58;

    var size = S + "px";
    MESSY.forEach(function (id) {
      var st = apps[id].el.style;
      st.width = size; st.height = size;
      st.setProperty("--s", size);
    });
    sheetApps.forEach(function (c) { c.style.width = size; c.style.height = size; });
    folders.forEach(function (f) {
      f.el.style.width = size; f.el.style.height = size;
      f.tipW = f.tip.offsetWidth; f.tipH = f.tip.offsetHeight;
    });
    trash.style.width = size; trash.style.height = size;

    captionsEl.style.top = (H - bottom + 14) + "px";

    var pr = pin.getBoundingClientRect();
    countRect = rectIn(countBox, pr);
    heroRects = heroParts.map(function (el) { return rectIn(el, pr); });
  }

  function place(el, x, y, scale, rot) {
    el.style.transform = "translate3d(" + (x - S / 2).toFixed(2) + "px," + (y - S / 2).toFixed(2) + "px,0) scale(" + scale.toFixed(4) + ")" + (rot ? " rotate(" + rot.toFixed(2) + "deg)" : "");
  }

  // ---------- One frame of the story ----------

  var lastCount = -1, lastCaption = "", still = false;

  function render(p) {
    var s = lerp(Sm, S, smooth(prog(p, T.sortStart, T.sortEnd)));
    var gap = s * 0.05;
    var padX = s * 0.1, padY = s * 0.09;
    var divW = s * 0.44;
    var cy = H - bottom - padY - s / 2;
    var k = s / S;

    // How much room each Dock item takes right now (1 = a full slot)
    MESSY.forEach(function (id) {
      var a = apps[id], fl = a.flight;
      if (!fl) { a.w = 1; a.t = 0; return; }
      a.t = prog(p, fl.start, fl.land);
      a.w = 1 - smooth(prog(a.t, 0.12, 0.75));
    });
    folders.forEach(function (f) { f.w = prog(p, f.appear, f.appear + T.pop); });

    // Lay out the row: apps | divider | folders, Trash
    var slot = s + gap;
    var total = divW + slot; // divider + Trash
    MESSY.forEach(function (id) { total += slot * apps[id].w; });
    folders.forEach(function (f) { total += slot * f.w; });
    var x = W / 2 - total / 2;
    MESSY.forEach(function (id) { var a = apps[id]; a.cx = x + slot * a.w / 2; x += slot * a.w; });
    var divX = x + divW / 2; x += divW;
    folders.forEach(function (f) { f.cx = x + slot * f.w / 2; x += slot * f.w; });
    var trashX = x + slot / 2;

    // The Dock itself
    var left = W / 2 - total / 2 - padX, width = total + 2 * padX;
    var top = cy - s / 2 - padY, height = s + 2 * padY;
    dock.style.width = width + "px";
    dock.style.height = height + "px";
    dock.style.borderRadius = (s * 0.36) + "px";
    dock.style.transform = "translate3d(" + left + "px," + top + "px,0)";
    divider.style.height = (s * 0.82) + "px";
    divider.style.transform = "translate3d(" + divX + "px," + (cy - s * 0.41) + "px,0)";
    place(trash, trashX, cy, k);

    // Folders pop in, and give a little when an app lands
    folders.forEach(function (f) {
      var bump = 0;
      f.apps.forEach(function (id) {
        var d = p - flights[id].land;
        if (d >= 0 && d < 0.02) bump += Math.sin(Math.PI * d / 0.02) * 0.09;
      });
      f.size = s * easeOutBack(f.w) * (1 + bump);
      f.el.style.opacity = f.w > 0 ? 1 : 0;
      place(f.el, f.cx, cy, f.size / S);

      var tipOn = prog(p, f.busyFrom, f.busyFrom + 0.012) * (1 - prog(p, f.busyTo, f.busyTo + 0.012));
      f.tip.style.opacity = tipOn;
      f.tip.style.transform = "translate3d(" + (f.cx - f.tipW / 2) + "px," + (top - f.tipH - 10 - (1 - tipOn) * 4) + "px,0)";
    });

    // Where the mini icon k sits inside a folder tile (a 3 × 3 grid, as on iPhone)
    function cell(f, idx) {
      var pitch = f.size * 0.236;
      return {
        x: f.cx + ((idx % 3) - 1) * pitch,
        y: cy + (Math.floor(idx / 3) - 1) * pitch,
        scale: (f.size * 0.219) / S
      };
    }

    // The open folder
    var o = prog(p, T.openStart, T.openEnd);
    var sheetBox = null;
    if (o > 0) {
      var cw = Math.max(S * 1.3, 72), ch = S + 22, padS = S * 0.3, titleH = 38;
      var sw = 3 * cw + 2 * padS, sh = titleH + 2 * ch + padS * 0.7;
      var sx = clamp(openFolder.cx - sw / 2, 12, W - 12 - sw);
      var sy = top - 16 - sh;
      sheetBox = { x: sx, y: sy, w: sw, h: sh, cw: cw, ch: ch, pad: padS, titleH: titleH };
      var so = easeOut(prog(o, 0, 0.35));
      sheet.style.width = sw + "px";
      sheet.style.height = sh + "px";
      sheet.style.opacity = so;
      sheet.style.transformOrigin = (openFolder.cx - sx) + "px 100%";
      sheet.style.transform = "translate3d(" + sx + "px," + sy + "px,0) scale(" + (0.7 + 0.3 * easeOutBack(prog(o, 0, 0.45))) + ")";
      sheetTitle.style.top = (titleH * 0.36) + "px";
      sheetTitle.style.fontSize = Math.max(14, S * 0.26) + "px";
      sheetNames.forEach(function (n, i) {
        n.style.opacity = prog(o, 0.55 + i * 0.04, 0.8 + i * 0.04);
        n.style.width = cw + "px";
        n.style.transform = "translate3d(" + (sx + padS + (i % 3) * cw) + "px," + (sy + titleH + Math.floor(i / 3) * ch + S + 2) + "px,0)";
      });
    } else {
      sheet.style.opacity = 0;
      sheetNames.forEach(function (n) { n.style.opacity = 0; });
      sheetApps.forEach(function (c) { c.style.opacity = 0; });
    }

    // The apps
    var inDock = 0;
    MESSY.forEach(function (id) {
      var a = apps[id], fl = a.flight, el = a.el;
      if (!fl) {
        inDock++;
        place(el, a.cx, cy, k);
        return;
      }
      var t = a.t;
      if (t < 0.5) inDock++;
      if (a.badge) a.badge.style.opacity = 1 - prog(t, 0, 0.25);
      el.style.zIndex = "";

      if (t <= 0) { place(el, a.cx, cy, k); return; }

      var c = cell(fl.folder, fl.cell);
      if (t < 1) {
        var e = easeInOut(t);
        var dx = c.x - a.cx;
        var arc = Math.min(70 + Math.abs(dx) * 0.32, H * 0.32);
        var lift = Math.sin(Math.PI * t);
        place(el,
          lerp(a.cx, c.x, e),
          lerp(cy, c.y, e) - arc * 4 * e * (1 - e),
          lerp(k, c.scale, t * t) * (1 + 0.14 * lift),
          (dx > 0 ? 1 : -1) * 16 * lift);
        el.style.zIndex = 2;
        return;
      }

      // Landed. When its folder opens, a copy of each of its apps rises into the grid.
      place(el, c.x, c.y, c.scale);
      if (sheetBox && fl.folder === openFolder) {
        var copy = sheetApps[fl.cell];
        var oi = easeOut(prog(o, 0.1 + fl.cell * 0.05, 0.6 + fl.cell * 0.05));
        var gx = sheetBox.x + sheetBox.pad + (fl.cell % 3) * sheetBox.cw + sheetBox.cw / 2;
        var gy = sheetBox.y + sheetBox.titleH + Math.floor(fl.cell / 3) * sheetBox.ch + S / 2;
        copy.style.opacity = oi > 0 ? 1 : 0;
        place(copy, lerp(c.x, gx, oi), lerp(c.y, gy, oi) - Math.sin(Math.PI * oi) * 12, lerp(c.scale, 1, oi));
      }
    });

    // The counter: icons in the Dock right now
    folders.forEach(function (f) { if (f.w >= 0.5) inDock++; });
    if (inDock !== lastCount) {
      lastCount = inDock;
      countEl.textContent = inDock;
    }
    // Step the counter and any hero text aside while the open folder would cover them
    if (sheetBox && overlaps(sheetBox, countRect)) countBox.setAttribute("data-hidden", "");
    else countBox.removeAttribute("data-hidden");
    heroParts.forEach(function (el, i) {
      if (sheetBox && o > 0.05 && overlaps(sheetBox, heroRects[i])) el.setAttribute("data-dim", "");
      else el.removeAttribute("data-dim");
    });

    if (still) return;
    var cap = p < 0.04 ? "hint" : p < T.openStart - 0.02 ? "sort" : "open";
    if (cap !== lastCaption) {
      if (captions[lastCaption]) captions[lastCaption].removeAttribute("data-on");
      captions[cap].setAttribute("data-on", "");
      lastCaption = cap;
    }
  }

  // ---------- Scroll ----------

  var current = 0, target = 0, ticking = false;
  var STILL = T.openStart - 0.03; // the frame shown without motion: sorted, labels gone

  function progress() {
    var r = story.getBoundingClientRect();
    var run = story.offsetHeight - pin.offsetHeight;
    return run > 0 ? clamp(-r.top / run, 0, 1) : 1;
  }

  function tick() {
    // Ease toward the scroll position, so a mouse wheel's steps still look smooth
    var d = target - current;
    current = Math.abs(d) < 0.0004 ? target : current + d * 0.2;
    render(current);
    if (current !== target) requestAnimationFrame(tick);
    else ticking = false;
  }

  function onScroll() {
    if (nav) nav.classList.toggle("is-scrolled", window.scrollY > 8);
    if (still) return;
    target = progress();
    if (!ticking) { ticking = true; requestAnimationFrame(tick); }
  }

  function setup() {
    still = reduceMotion.matches;
    story.classList.toggle("is-still", still);
    measure();
    if (still) {
      // One calm frame: the tidy Dock, with a plain caption
      render(STILL);
      Object.keys(captions).forEach(function (k) { captions[k].removeAttribute("data-on"); });
      captions.still.setAttribute("data-on", "");
      lastCaption = "still";
      return;
    }
    if (lastCaption === "still") { captions.still.removeAttribute("data-on"); lastCaption = ""; }
    current = target = progress();
    render(current);
  }

  var resizeTimer = 0;
  window.addEventListener("resize", function () {
    clearTimeout(resizeTimer);
    resizeTimer = setTimeout(function () { setup(); onScroll(); }, 80);
  });
  window.addEventListener("scroll", onScroll, { passive: true });
  if (reduceMotion.addEventListener) reduceMotion.addEventListener("change", setup);

  setup();
  onScroll();
  // The display font changes the hero's size once it loads
  if (document.fonts && document.fonts.ready) document.fonts.ready.then(function () { measure(); render(still ? STILL : current); });
})();
