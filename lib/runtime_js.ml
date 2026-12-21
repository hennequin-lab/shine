(** The browser runtime.  See {!Runtime_js}. *)

let js =
  {|
(function(){
"use strict";
var canvas = document.getElementById("shine-canvas");
if (!canvas) return;
var slides = Array.prototype.slice.call(document.querySelectorAll(".shine-slide"));
if (!slides.length) return;
var cur = 0, steps = 1;

/* mirror mode: a follower copy of the deck inside the cockpit
   ([?mirror=1] renders the laser too, [?mirror=next] does not).
   It never broadcasts or navigates itself — the cockpit drives it
   over postMessage — and it does not poll for reloads: the cockpit
   reloads its mirrors when the deck rebuilds.  Declared here, above
   every use: the install-time guards below must read them, and var
   hoisting would otherwise hand them [undefined] — which once gave
   mirror=next the laser, mirrors click-to-advance, and mirrors
   reload-polling, all at once. */
var isMirror = /[?&]mirror=(1|next)(?:&|$)/.test(location.search);
var mirrorLaser = /[?&]mirror=1(?:&|$)/.test(location.search);
if (isMirror) document.documentElement.classList.add("shine-mirror");

/* presenter cockpit: broadcast state to [/presenter]; listen for laser */
var bc = null;
try { bc = new BroadcastChannel("shine-deck"); } catch (e) {}
function broadcast(){
  if (!bc || isMirror) return;
  bc.postMessage(JSON.stringify({ slide: cur, step: steps }));
}

/* virtual laser pointer: the cockpit broadcasts normalized {x, y} */
var laserEl = null;
function ensureLaser(){
  if (!laserEl){
    laserEl = document.createElement("div");
    laserEl.id = "shine-laser";
    laserEl.style.cssText =
      "position:absolute;width:28px;height:28px;border-radius:50%;" +
      "background:#f97316;box-shadow:0 0 24px 10px rgba(249,115,22,.45);" +
      "pointer-events:none;z-index:9999;opacity:0;" +
      "transition:opacity .25s;transform:translate(-50%,-50%);";
    canvas.appendChild(laserEl);
  }
  return laserEl;
}
if (bc && (!isMirror || mirrorLaser)) bc.onmessage = function(e){
  try {
    var msg = JSON.parse(e.data);
    if (msg.laser !== undefined){
      var el = ensureLaser();
      if (msg.laser === null){
        el.style.opacity = "0";
      } else {
        el.style.left = (msg.laser.x * canvas.offsetWidth) + "px";
        el.style.top = (msg.laser.y * canvas.offsetHeight) + "px";
        el.style.opacity = "1";
      }
      return;
    }
    /* the projected deck obeys the cockpit */
    if (!isMirror && msg.cmd !== undefined){
      if (msg.cmd === "next") next();
      else if (msg.cmd === "prev") prev();
      else if (msg.cmd === "goto" && typeof msg.slide === "number")
        show(msg.slide < 0 ? slides.length + msg.slide : msg.slide);
    }
  } catch (err) {}
};

/* mirror sync: the cockpit posts {slide, step} into the iframe */
window.addEventListener("message", function(e){
  if (!isMirror || e.origin !== location.origin) return;
  var m = e.data;
  if (!m || typeof m.slide !== "number") return;
  show(m.slide);
  if (typeof m.step === "number" && m.step > 1){
    steps = Math.max(1, Math.min(m.step,
      parseInt(slides[cur].getAttribute("data-steps") || "1", 10)));
    applyFrag();
  }
});

function fit(){
  var W = canvas.offsetWidth, H = canvas.offsetHeight;
  var s = Math.min(window.innerWidth / W, window.innerHeight / H);
  canvas.style.transform = "scale(" + s + ")";
}
window.addEventListener("resize", fit);
fit();

var isShot = /[?&]shot=1(?:&|$)/.test(location.search);
if (isShot) document.documentElement.classList.add("shine-shot");

function syncLiveStep(){
  var lp = slides[cur].querySelectorAll(".shine-live[data-live]");
  for (var k = 0; k < lp.length; k++){
    (function(el){
      var cid = el.getAttribute("data-live");
      if (isShot){
        fetch("/live/" + cid + "/snap", {
          method: "POST",
          headers: { "content-type": "application/json" },
          body: JSON.stringify({ id: "_snap_step", v: steps })
        }).then(function(r){ return r.ok ? r.json() : null; })
          .then(function(m){ if (m && m.svg) el.innerHTML = m.svg; })
          .catch(function(){});
      } else {
        fetch("/live/" + cid + "/input", {
          method: "POST",
          headers: { "content-type": "application/json" },
          body: JSON.stringify({ id: "_step", v: steps })
        }).catch(function(){});
      }
    })(lp[k]);
  }
}

function applyFrag(){
  var els = slides[cur].querySelectorAll("[data-step],[data-until]");
  for (var i = 0; i < els.length; i++){
    var el = els[i];
    var from = el.getAttribute("data-step");
    from = from === null ? 1 : parseInt(from, 10);
    var until = el.getAttribute("data-until");
    until = until === null ? null : parseInt(until, 10);
    var on = steps >= from && (until === null || steps <= until);
    el.classList.toggle("shine-vis", on);
  }
  syncLiveStep();
  broadcast();
}

function pauseVideos(slide){
  var v = slide.querySelectorAll("video");
  for (var j = 0; j < v.length; j++){ try { v[j].pause(); } catch (e) {} }
}
function playVideos(slide){
  var v = slide.querySelectorAll("video[autoplay]");
  for (var j = 0; j < v.length; j++){
    try {
      var p = v[j].play();
      if (p && p.catch) p.catch(function(){});
    } catch (e) {}
  }
}
/* Magic move: elements sharing a data-shine-key on consecutive slides
   morph from the old slide's box to the new one (FLIP). */
function morphMs(){
  try {
    var v = getComputedStyle(document.documentElement).getPropertyValue("--morph");
    var n = parseInt(v, 10);
    if (!isNaN(n) && n > 0) return n;
  } catch (e) {}
  return 600;
}
function morph(from, to){
  var prev = {};
  var fa = from.querySelectorAll("[data-shine-key]");
  for (var i = 0; i < fa.length; i++)
    prev[fa[i].getAttribute("data-shine-key")] = fa[i];
  var tb = to.querySelectorAll("[data-shine-key]");
  var ms = morphMs();
  for (var j = 0; j < tb.length; j++){
    var el = tb[j];
    var old = prev[el.getAttribute("data-shine-key")];
    if (!old) continue;
    var a = old.getBoundingClientRect();
    var b = el.getBoundingClientRect();
    if (!a.width || !a.height || !b.width || !b.height) continue;
    var dx = (a.left + a.width / 2) - (b.left + b.width / 2);
    var dy = (a.top + a.height / 2) - (b.top + b.height / 2);
    var sx = a.width / b.width, sy = a.height / b.height;
    el._shineMorph = (el._shineMorph || 0) + 1;
    var my = el._shineMorph;
    el.style.transition = "none";
    el.style.transform =
      "translate(" + dx + "px," + dy + "px) scale(" + sx + "," + sy + ")";
    el.getBoundingClientRect();  /* commit the inverted state */
    el.style.transition =
      "transform " + ms + "ms var(--ease), opacity var(--frag) var(--ease)";
    el.style.transform = "";
    setTimeout(function(){
      if (el._shineMorph === my){
        el.style.transition = "";
        el.style.transform = "";
      }
    }, ms + 80);
  }
}

function show(i){
  if (i < 0 || i >= slides.length) return;
  if (i === cur && slides[i].classList.contains("shine-on")) return;
  var old = slides[cur];
  var was = cur;
  old.classList.remove("shine-on");
  pauseVideos(old);
  cur = i;
  steps = 1;
  slides[cur].classList.add("shine-on");
  applyFrag();
  playVideos(slides[cur]);
  if (Math.abs(i - was) === 1) morph(old, slides[cur]);
  try { history.replaceState(null, "", "#" + (cur + 1)); } catch (e) {}
}
function next(){
  var n = parseInt(slides[cur].getAttribute("data-steps") || "1", 10);
  if (steps < n){ steps++; applyFrag(); }
  else show(cur + 1);
}
function prev(){
  if (steps > 1){ steps--; applyFrag(); }
  else show(cur - 1);
}

/* navigation keys, as the cockpit commands understand them */
var NAVCMD = {
  "ArrowRight": { cmd: "next" }, "ArrowDown": { cmd: "next" },
  "PageDown": { cmd: "next" }, " ": { cmd: "next" },
  "ArrowLeft": { cmd: "prev" }, "ArrowUp": { cmd: "prev" },
  "PageUp": { cmd: "prev" },
  "Home": { cmd: "goto", slide: 0 }, "End": { cmd: "goto", slide: -1 }
};
document.addEventListener("keydown", function(e){
  if (e.target && /^(INPUT|TEXTAREA|SELECT)$/.test(e.target.tagName)) return;
  if (isMirror){
    /* a focused mirror forwards navigation to the cockpit rather than
       swallowing the keypress or navigating itself */
    if (NAVCMD[e.key]){
      e.preventDefault();
      parent.postMessage({
        cmd: NAVCMD[e.key].cmd,
        slide: NAVCMD[e.key].slide
      }, location.origin);
    }
    return;
  }
  switch (e.key){
  case "ArrowRight": case "ArrowDown": case "PageDown": case " ":
    next(); e.preventDefault(); break;
  case "ArrowLeft": case "ArrowUp": case "PageUp":
    prev(); e.preventDefault(); break;
  case "Home": show(0); e.preventDefault(); break;
  case "End": show(slides.length - 1); e.preventDefault(); break;
  case "f": case "F":
    if (document.fullscreenElement) document.exitFullscreen();
    else if (document.documentElement.requestFullscreen)
      document.documentElement.requestFullscreen();
    break;
  }
});

if (!isMirror) document.addEventListener("click", function(e){
  if (e.target && e.target.closest &&
      e.target.closest("video,a,button,[data-wid],[data-pick],.shine-pad,.shine-live")) return;
  var x = e.clientX / window.innerWidth;
  if (x > 0.66) next(); else if (x < 0.34) prev();
});

var h = parseInt((location.hash || "#1").slice(1), 10);
if (!isNaN(h) && h >= 1 && h <= slides.length) cur = h - 1;
var sm = /[?&]step=(\d+)/.exec(location.search);
if (sm) steps = Math.min(parseInt(sm[1], 10), parseInt(slides[cur].getAttribute("data-steps") || "1", 10));
slides[cur].classList.add("shine-on");
applyFrag();
playVideos(slides[cur]);

/* deep links: navigating the hash also navigates the deck */
window.addEventListener("hashchange", function(){
  var h = parseInt((location.hash || "#1").slice(1), 10);
  if (!isNaN(h) && h >= 1 && h <= slides.length) show(h - 1);
});

/* KaTeX: typeset every marked span. */
function typeset(){
  var els = document.querySelectorAll(".shine-math[data-tex]");
  for (var i = 0; i < els.length; i++){
    try {
      katex.render(els[i].getAttribute("data-tex"), els[i],
        { displayMode: els[i].hasAttribute("data-display"), throwOnError: false });
    } catch (e) {}
  }
}
if (window.katex) typeset();
else document.addEventListener("DOMContentLoaded", function(){
  if (window.katex) typeset();
});

/* auto-reload: polls only while /changed answers.  Mirrors are
   reloaded by the cockpit, which preserves its clock across rebuilds. */
if (!isShot && !isMirror) (function(){
  var last = null;
  function poll(){
    fetch("/changed").then(function(r){ return r.ok ? r.text() : Promise.reject(); })
      .then(function(v){
        if (last !== null && last !== v) location.reload();
        last = v;
        setTimeout(poll, 1500);
      })
      .catch(function(){ /* no endpoint: static deck, stop polling */ });
  }
  poll();
})();

/* ------------------------------------------------------------------ */
/* Live channels (M9): panes subscribe over SSE, widgets steer over
   POST.  Inputs are coalesced per widget per tick, so a swept slider
   sends its latest value, not a burst. */
(function(){
  if (isShot) return;
  var panes = [];    /* [ [cid, el, es, lastRev] ] */
  var pend = {};     /* "cid|wid" -> {cid, wid, p} */
  var pendTimer = null;

  function paneOf(cid){
    for (var i = 0; i < panes.length; i++) if (panes[i][0] === cid) return panes[i];
    return null;
  }
  function markBusy(cid, on){
    for (var i = 0; i < panes.length; i++)
      if (panes[i][0] === cid) panes[i][1].classList.toggle("busy", on);
  }

  /* panes: the .shine-live boxes */
  var liveEls = document.querySelectorAll(".shine-live[data-live]");
  for (var i = 0; i < liveEls.length; i++){
    (function(el){
      var cid = el.getAttribute("data-live");
      var row = [cid, el, null, 0];
      panes.push(row);
      try {
        var es = new EventSource("/live/" + cid + "/stream");
        es.onmessage = function(ev){
          try {
            var m = JSON.parse(ev.data);
            if (m.rev > row[3]){
              row[3] = m.rev;
              el.innerHTML = m.svg;
              el.classList.remove("busy");
            }
          } catch (err) {}
        };
      } catch (err) {}
    })(liveEls[i]);
  }

  function send(cid, wid, p){
    markBusy(cid, true);
    var body = { id: wid };
    for (var k in p) body[k] = p[k];
    fetch("/live/" + cid + "/input", {
      method: "POST",
      headers: { "content-type": "application/json" },
      body: JSON.stringify(body)
    }).catch(function(){});
  }
  function flush(){
    pendTimer = null;
    for (var k in pend){
      var e = pend[k];
      delete pend[k];
      send(e.cid, e.wid, e.p);
    }
  }
  function queue(cid, wid, p){
    pend[cid + "|" + wid] = { cid: cid, wid: wid, p: p };
    if (!pendTimer) pendTimer = setTimeout(flush, 16);
  }

  /* widgets: slider / button / toggle / pad, plus pane picks */
  var ws = document.querySelectorAll("[data-wid]");
  for (var j = 0; j < ws.length; j++){
    (function(w){
      var cid = w.getAttribute("data-live"), wid = w.getAttribute("data-wid");
      var kind = w.getAttribute("data-wkind");
      if (kind === "slider"){
        w.addEventListener("input", function(){
          queue(cid, wid, { v: parseFloat(w.value) });
        });
      } else if (kind === "button"){
        w.addEventListener("click", function(){
          queue(cid, wid, { fire: true });
          flush();
        });
      } else if (kind === "toggle"){
        w.addEventListener("change", function(){
          queue(cid, wid, { v: w.checked ? 1 : 0 });
        });
      } else if (kind === "pad"){
        var drag = false;
        function rel(ev){
          var r = w.getBoundingClientRect();
          return {
            x: Math.min(1, Math.max(0, (ev.clientX - r.left) / r.width)),
            y: Math.min(1, Math.max(0, (ev.clientY - r.top) / r.height))
          };
        }
        w.addEventListener("pointerdown", function(ev){
          drag = true; ev.preventDefault();
          var q = rel(ev); queue(cid, wid, q);
        });
        w.addEventListener("pointermove", function(ev){
          if (!drag) return;
          var q = rel(ev); queue(cid, wid, q);
        });
        window.addEventListener("pointerup", function(){ drag = false; });
      }
    })(ws[j]);
  }

  /* pane picks: click/drag on a pane with data-pick steers Vec2 */
  for (var k2 = 0; k2 < liveEls.length; k2++){
    (function(el){
      var cid = el.getAttribute("data-live");
      var pick = el.getAttribute("data-pick");
      if (!pick) return;
      var dragging = false;
      function rel(ev){
        var r = el.getBoundingClientRect();
        return {
          x: Math.min(1, Math.max(0, (ev.clientX - r.left) / r.width)),
          y: Math.min(1, Math.max(0, (ev.clientY - r.top) / r.height))
        };
      }
      el.addEventListener("pointerdown", function(ev){
        dragging = true; ev.preventDefault();
        queue(cid, pick, rel(ev));
      });
      el.addEventListener("pointermove", function(ev){
        if (dragging) queue(cid, pick, rel(ev));
      });
      window.addEventListener("pointerup", function(){ dragging = false; });
    })(liveEls[k2]);
  }
})();
})();
|}
