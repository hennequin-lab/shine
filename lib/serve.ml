(** Local serving on cohttp-eio.  See {!Serve}. *)

let mime_type rel =
  match String.lowercase_ascii (Filename.extension rel) with
  | ".html" -> "text/html; charset=utf-8"
  | ".css" -> "text/css"
  | ".js" | ".mjs" -> "text/javascript"
  | ".svg" -> "image/svg+xml"
  | ".png" -> "image/png"
  | ".jpg" | ".jpeg" -> "image/jpeg"
  | ".gif" -> "image/gif"
  | ".webp" -> "image/webp"
  | ".ico" -> "image/x-icon"
  | ".woff2" -> "font/woff2"
  | ".woff" -> "font/woff"
  | ".ttf" -> "font/ttf"
  | ".otf" -> "font/otf"
  | ".mp4" -> "video/mp4"
  | ".webm" -> "video/webm"
  | ".json" -> "application/json"
  | ".txt" -> "text/plain; charset=utf-8"
  | _ -> "application/octet-stream"

(* [rel] is a safe sub-path (no "..", non-empty), or None. *)
let safe_rel (p : string) : string option =
  let segs = String.split_on_char '/' p in
  let segs = List.filter (fun s -> s <> "" && s <> ".") segs in
  if List.exists (fun s -> s = "..") segs then None
  else match segs with [] -> None | _ -> Some (String.concat "/" segs)

type 'fs mode =
  { index : unit -> string
  ; changed : unit -> string option
  ; assets : 'fs Eio.Path.t option
  ; vendor : 'fs Eio.Path.t option
  ; dist : 'fs Eio.Path.t option  (* for /report and /preview *)
  }

let respond ?(headers = []) ~status ct s =
  Cohttp_eio.Server.respond
    ~headers:(Http.Header.of_list (("content-type", ct) :: headers))
    ~status ~body:(Cohttp_eio.Body.of_string s) ()

let respond_404 () = respond ~status:`Not_found "text/plain; charset=utf-8" "not found\n"

(* ------------------------------------------------------------------ *)
(* Files: ranges and revalidation, so videos seek and reloads are cheap *)

let header (h : Http.Header.t) (k : string) : string =
  match Http.Header.get h k with Some v -> v | None -> ""

let etag_of_stat (st : Eio.File.Stat.t) =
  Printf.sprintf "\"%Ld-%.9f\"" st.ino st.mtime

type range =
  | No_range  (** serve the whole file *)
  | Unsatisfiable  (** 416 *)
  | Range of int * int  (** inclusive byte bounds *)

(* [total] is the file size.  Malformed and multi-range headers are ignored
   (a full 200 is a legal answer); single [bytes=a-b] ranges are honoured. *)
let get_range hdrs total : range =
  if total <= 0 then No_range
  else
    let v = String.trim (header hdrs "range") in
    let prefix = "bytes=" in
    if v = "" || not (String.starts_with ~prefix v) then No_range
    else
      let spec =
        String.trim
          (String.sub v (String.length prefix) (String.length v - String.length prefix))
      in
      if String.contains spec ',' then No_range
      else
        match String.split_on_char '-' spec with
        | [ ""; suffix ] -> (
          match int_of_string_opt suffix with
          | Some n when n > 0 ->
            let len = min n total in
            Range (total - len, total - 1)
          | _ -> No_range)
        | [ first; "" ] -> (
          match int_of_string_opt first with
          | Some a when a >= 0 ->
            if a >= total then Unsatisfiable else Range (a, total - 1)
          | _ -> No_range)
        | [ first; last ] -> (
          match (int_of_string_opt first, int_of_string_opt last) with
          | Some a, Some b when a >= 0 && b >= a ->
            if a >= total then Unsatisfiable else Range (a, min b (total - 1))
          | _ -> No_range)
        | _ -> No_range

let read_slice p ~ofs ~len =
  Eio.Path.with_open_in p (fun flow ->
      let buf = Cstruct.create len in
      Eio.File.pread_exact flow ~file_offset:(Optint.Int63.of_int ofs) [ buf ];
      Cstruct.to_string buf)

let file_size (st : Eio.File.Stat.t) =
  Int64.to_int (Optint.Int63.to_int64 st.size)

let serve_file root rel hdrs =
  match safe_rel rel with
  | None -> respond_404 ()
  | Some rel ->
    let p = Eio.Path.(root / rel) in
    if not (Eio.Path.is_file p) then respond_404 ()
    else
      let st = Eio.Path.stat ~follow:true p in
      let etag = etag_of_stat st in
      let base =
        [ ("accept-ranges", "bytes"); ("etag", etag); ("cache-control", "no-cache") ]
      in
      if String.trim (header hdrs "if-none-match") = etag then
        respond ~headers:base ~status:`Not_modified "text/plain" ""
      else
        let total = file_size st in
        match get_range hdrs total with
        | Unsatisfiable ->
          respond
            ~headers:(base @ [ ("content-range", Printf.sprintf "bytes */%d" total) ])
            ~status:`Requested_range_not_satisfiable "text/plain" ""
        | No_range ->
          respond ~headers:base ~status:`OK (mime_type rel) (Eio.Path.load p)
        | Range (a, b) ->
          let len = b - a + 1 in
          respond
            ~headers:
              (base
              @
                [ ( "content-range"
                  , Printf.sprintf "bytes %d-%d/%d" a b total
                  )
                ; ("content-length", string_of_int len)
                ])
            ~status:`Partial_content (mime_type rel)
            (read_slice p ~ofs:a ~len)

(* ------------------------------------------------------------------ *)

(* a generated artifact from [dir] (report.json, preview.txt) *)
let serve_dist m name ct =
  match m.dist with
  | None -> respond_404 ()
  | Some dist ->
    let p = Eio.Path.(dist / name) in
    if not (Eio.Path.is_file p) then respond_404 ()
    else respond ~status:`OK ct (Eio.Path.load p)

let fingerprint p =
  if not (Eio.Path.is_file p) then None
  else
    let st = Eio.Path.stat ~follow:true p in
    Some (Printf.sprintf "%.9f" st.mtime)

(* the presenter cockpit: a standalone page that listens on
   BroadcastChannel and fetches /slides.json for slide metadata *)
let presenter_html () : string =
  {|<!DOCTYPE html>
<html>
<head>
<meta charset="utf-8">
<title>shine — presenter</title>
<style>
* { margin: 0; padding: 0; box-sizing: border-box; }
:root { --bg:#000; --panel:#141414; --edge:#2a2a2a; --fg:#d0d0d0;
        --muted:#8a8a8a; --accent:#f97316; --grid:#1c1c1c; }
html, body { height: 100%; }
body { background: var(--bg); color: var(--fg);
       font-family: sans-serif; padding: 18px 22px;
       display: flex; flex-direction: column; gap: 12px; overflow: hidden; }

/* top bar: clock, budget, progress */
.top { display: flex; align-items: baseline; gap: 18px; }
.clock { font-size: 44px; font-weight: 700;
         font-variant-numeric: tabular-nums; letter-spacing: .04em; }
.clock.over { color: var(--accent); }
.sub { font-size: 14px; color: var(--muted); }
.counter { margin-left: auto; font-size: 15px; color: var(--muted);
           font-variant-numeric: tabular-nums; }
.counter b { color: var(--fg); font-size: 18px; }
.progress { height: 4px; background: var(--grid); border-radius: 3px;
            overflow: hidden; flex: none; }
.bar { height: 100%; background: var(--accent); border-radius: 3px;
       transition: width .3s; }

/* main: current slide (the laser pad) + right column */
.main { flex: 1; display: flex; gap: 14px; min-height: 0; }
.stage { flex: 1; display: flex; flex-direction: column; gap: 6px;
         min-width: 0; }
.curwrap { position: relative; flex: 1; border-radius: 10px;
          overflow: hidden; border: 1px solid var(--edge);
          background: #0a0a0a; cursor: crosshair; }
.curwrap iframe { position: absolute; inset: 0; width: 100%;
                 height: 100%; border: 0; }
/* the laser glass: transparent, sits above the mirror — an iframe
   swallows pointer events, so the sweep must land on something else */
.laser-glass { position: absolute; inset: 0; cursor: crosshair;
               touch-action: none; }
.laser-hint { position: absolute; inset: 0; display: flex;
              align-items: center; justify-content: center;
              color: #3a3a3a; font-size: 13px; pointer-events: none;
              transition: opacity .2s; }
.stagelbl { font-size: 11px; color: var(--muted);
            text-transform: uppercase; letter-spacing: .15em; }

/* right column: next slide + notes */
.side { width: 34%; min-width: 320px; display: flex;
        flex-direction: column; gap: 10px; min-height: 0; }
.nextwrap { position: relative; aspect-ratio: 16/9; border-radius: 8px;
            overflow: hidden; border: 1px solid var(--edge);
            background: #0a0a0a; flex: none; }
.nextwrap iframe { position: absolute; inset: 0; width: 100%;
                  height: 100%; border: 0; }
.card { background: var(--panel); border: 1px solid var(--edge);
        border-radius: 8px; padding: 10px 14px; }
.lbl { font-size: 11px; color: var(--muted); text-transform: uppercase;
       letter-spacing: .15em; margin-bottom: 3px; }
.title { font-size: 17px; font-weight: 600; }
.card .lbl { flex: none; }
.notes { line-height: 1.5; white-space: pre-wrap; overflow-y: auto; }
.notes.cur { flex: 1; min-height: 0; font-size: 18px; }
.notes.next { font-size: 13px; color: var(--muted); max-height: 18vh; }

/* bottom: controls + agenda */
.controls { display: flex; gap: 10px; align-items: center; flex: none; }
button { background: var(--panel); color: var(--fg);
         border: 1px solid var(--edge); border-radius: 8px;
         padding: 10px 26px; font-size: 16px; font-weight: 600;
         cursor: pointer; }
button:hover { border-color: var(--accent); }
button.primary { background: var(--accent); color: #000;
                 border-color: var(--accent); }
button.primary:hover { background: #e66a0e; }
.frag { color: var(--muted); font-size: 14px;
        font-variant-numeric: tabular-nums; }
.agenda { display: flex; gap: 4px; overflow-x: auto; flex: none;
          padding-bottom: 2px; }
.agenda button { padding: 5px 0; width: 34px; flex: none;
                 font-size: 13px; font-variant-numeric: tabular-nums;
                 border-radius: 5px; }
.agenda button.here { background: var(--accent); color: #000;
                      border-color: var(--accent); font-weight: 700; }
.agenda button.over { color: var(--accent); }
.waiting { color: var(--muted); text-align: center; padding: 30px 0; }
</style>
</head>
<body>
<div class="top">
  <div class="clock"><span id="clock">00:00</span></div>
  <div class="sub" id="budget"></div>
  <div class="counter" id="counter">waiting for deck…</div>
</div>
<div class="progress"><div class="bar" id="bar" style="width:0%"></div></div>

<div class="main">
  <div class="stage">
    <div class="curwrap" id="curwrap">
      <iframe id="cur-frame" src="/?mirror=1#1" title="current slide"></iframe>
      <div id="laser-glass" class="laser-glass"></div>
      <div class="laser-hint" id="laser-hint">sweep here to point —
        mirrored on the projected slide</div>
    </div>
    <div class="stagelbl">current — the laser pad</div>
  </div>
  <div class="side">
    <div class="lbl">next</div>
    <div class="nextwrap"><iframe id="next-frame" src="/?mirror=next#2"
      title="next slide"></iframe></div>
    <div class="lbl" id="next-title"></div>
    <div class="card" style="flex:1;min-height:0;display:flex;flex-direction:column;">
      <div class="lbl">notes</div>
      <div class="notes cur" id="notes"></div>
    </div>
    <div class="card"><div class="lbl">next notes</div>
      <div class="notes next" id="next-notes"></div></div>
  </div>
</div>

<div class="controls">
  <button onclick="cmd('prev')">◂ prev</button>
  <span class="frag" id="frag"></span>
  <button class="primary" onclick="cmd('next')">next ▸</button>
  <span class="frag" id="cursor"></span>
  <button onclick="startTalk()">start talk</button>
</div>
<div class="agenda" id="agenda"></div>

<script>
"use strict";
var meta = null, cur = 0, step = 1, total = 0, budgetMin = 0;
var startTime = null, timer = null;
var curFrame = document.getElementById("cur-frame");
var nextFrame = document.getElementById("next-frame");
var bc = new BroadcastChannel("shine-deck");

function fmt(m){
  var mm = Math.floor(m), ss = Math.floor((m - mm) * 60);
  return (mm < 10 ? "0" : "") + mm + ":" + (ss < 10 ? "0" : "") + ss;
}

/* the projected deck reports; the cockpit follows */
bc.onmessage = function(e){
  var s = JSON.parse(e.data);
  if (s.slide === undefined) return;
  cur = s.slide; step = s.step;
  update();
};
/* the mirrors forward navigation they receive (focus inside them);
   the cockpit relays it to the projected deck */
window.addEventListener("message", function(e){
  if (e.origin !== location.origin) return;
  var m = e.data;
  if (m && m.cmd !== undefined) bc.postMessage(JSON.stringify(m));
});

function cmd(c, slide){
  var m = { cmd: c };
  if (typeof slide === "number") m.slide = slide;
  bc.postMessage(JSON.stringify(m));
}
document.addEventListener("keydown", function(e){
  if (e.target && /^(INPUT|TEXTAREA|SELECT)$/.test(e.target.tagName)) return;
  switch (e.key){
  case "ArrowRight": case "ArrowDown": case "PageDown": case " ":
    cmd("next"); e.preventDefault(); break;
  case "ArrowLeft": case "ArrowUp": case "PageUp":
    cmd("prev"); e.preventDefault(); break;
  case "Home": cmd("goto", 0); e.preventDefault(); break;
  case "End": cmd("goto", -1); e.preventDefault(); break;
  }
});

/* drive the mirrors: same-origin postMessage, the mirror's runtime
   applies it (no echo — mirrors never broadcast) */
function syncFrames(){
  try {
    curFrame.contentWindow.postMessage(
      { slide: cur, step: step }, location.origin);
    nextFrame.contentWindow.postMessage(
      { slide: Math.min(cur + 1, total - 1), step: 1 }, location.origin);
  } catch (e) {}
}
curFrame.addEventListener("load", syncFrames);
nextFrame.addEventListener("load", syncFrames);

/* the laser: sweeping the current-slide preview points at the real
   slide — the mirror here and the projected deck both render the dot */
var glass = document.getElementById("laser-glass");
var hint = document.getElementById("laser-hint");
/* the laser lands where the audience looks: the slide's canvas,
   letterboxed inside the mirror — not the pane (whose bars would
   stretch the y axis).  The canvas rect is in the iframe's space;
   offset it into this page's. */
function laserTargetRect(){
  try {
    var fr = curFrame.getBoundingClientRect();
    var c = curFrame.contentDocument.getElementById("shine-canvas");
    if (c){
      var r = c.getBoundingClientRect();
      return { left: fr.left + r.left, top: fr.top + r.top,
               width: r.width, height: r.height };
    }
  } catch (e) {}
  return glass.getBoundingClientRect();
}
glass.addEventListener("pointermove", function(e){
  var r = laserTargetRect();
  var x = Math.max(0, Math.min(1, (e.clientX - r.left) / r.width));
  var y = Math.max(0, Math.min(1, (e.clientY - r.top) / r.height));
  hint.style.opacity = "0";
  bc.postMessage(JSON.stringify({ laser: { x: x, y: y } }));
});
glass.addEventListener("pointerleave", function(){
  hint.style.opacity = "1";
  bc.postMessage(JSON.stringify({ laser: null }));
});

function startTalk(){
  startTime = Date.now();
  if (timer) clearInterval(timer);
  timer = setInterval(tick, 500);
  tick();
}
function tick(){
  if (!startTime) return;
  var mins = (Date.now() - startTime) / 60000;
  document.getElementById("clock").textContent = fmt(mins);

  if (c && c.time > 0){
    if (mins > c.time){
      document.getElementById("clock").classList.add("over");
      document.getElementById("budget").textContent =
        "over budget by " + fmt(mins - c.time);
    } else {
      document.getElementById("clock").classList.remove("over");
      document.getElementById("budget").textContent =
        fmt(c.time - mins) + " left on this slide";
    }
  } else {
    document.getElementById("clock").classList.remove("over");
    document.getElementById("budget").textContent = "";
  }
  if (budgetMin > 0)
    document.getElementById("budget").textContent +=
      "  ·  talk " + fmt(mins) + " of " + fmt(budgetMin);
}

function update(){
  if (meta){
    var c = meta[cur] || {}, n = meta[cur + 1] || {};
    document.getElementById("counter").innerHTML =
      "<b>" + (cur + 1) + "</b> / " + total +
      (c.title ? "  " + c.title : "  (untitled)");
    document.getElementById("frag").textContent =
      c.steps > 1 ? "fragment " + step + " / " + c.steps : "";
    document.getElementById("next-title").textContent =
      cur + 1 < total ? (cur + 2) + " / " + total + "  " +
        (n.title || "(untitled)") : "(end of deck)";
    document.getElementById("notes").textContent = c.notes || "";
    document.getElementById("next-notes").textContent = n.notes || "";
    document.getElementById("bar").style.width =
      (total > 0 ? ((cur + 1) / total * 100) : 0) + "%";
    var ag = document.getElementById("agenda");
    ag.textContent = "";
    for (var i = 0; i < total; i++){
      (function(i){
        var b = document.createElement("button");
        b.textContent = i + 1;
        if (i === cur) b.className = "here";
        if (meta[i] && meta[i].time > 0) b.title =
          (meta[i].title || "(untitled)") + " — " + meta[i].time + " min";
        b.onclick = function(){ cmd("goto", i); };
        ag.appendChild(b);
      })(i);
    }
  }
  syncFrames();
}

function loadMeta(){
  fetch("/slides.json").then(function(r){ return r.json(); })
    .then(function(d){
      total = d.slides.length; meta = d.slides; budgetMin = d.total;
      update();
    })
    .catch(function(){});
}
loadMeta();

/* follow rebuilds without losing the clock: reload the mirrors and the
   metadata, keep this page (and its timer) alive.  The projected deck
   reloads itself and re-broadcasts its position. */
(function(){
  var last = null;
  function poll(){
    fetch("/changed").then(function(r){
      return r.ok ? r.text() : Promise.reject();
    })
      .then(function(v){
        if (last !== null && last !== v){
          curFrame.src = "/?mirror=1#" + (cur + 1);
          nextFrame.src = "/?mirror=next#" + Math.min(cur + 2, total);
          loadMeta();
        }
        last = v;
        setTimeout(poll, 1500);
      })
      .catch(function(){});
  }
  poll();
})();
</script>
</body>
</html>|}

let route m (req : Http.Request.t) =
  let path = Uri.path (Cohttp.Request.uri req) in
  let hdrs = Cohttp.Request.headers req in
  match path with
  | "/" | "/index.html" ->
    respond ~status:`OK "text/html; charset=utf-8" (m.index ())
  | "/changed" -> (
    match m.changed () with
    | Some v -> respond ~status:`OK "text/plain" v
    | None -> respond_404 ())
  | "/presenter" ->
    respond ~status:`OK "text/html; charset=utf-8" (presenter_html ())
  | "/slides.json" -> serve_dist m "slides.json" "application/json"
  | "/report" -> serve_dist m "report.json" "application/json"
  | "/preview" -> serve_dist m "preview.txt" "text/plain; charset=utf-8"
  | p when String.starts_with ~prefix:"/preview/" p -> (
    (* slice one slide out of preview.txt *)
    match m.dist with
    | None -> respond_404 ()
    | Some dist -> (
      let want = String.sub p 9 (String.length p - 9) in
      let f = Eio.Path.(dist / "preview.txt") in
      if not (Eio.Path.is_file f) then respond_404 ()
      else
        let txt = Eio.Path.load f in
        let lines = String.split_on_char '\n' txt in
        let mark = "== slide " ^ want ^ "/" in
        let rec take found acc = function
          | [] -> if found then List.rev acc else []
          | l :: rest ->
            if String.length l > 8 && String.sub l 0 8 = "== slide" then
              if not found then (
                if String.starts_with ~prefix:mark l then take true (l :: acc) rest
                else take false acc rest)
              else List.rev acc
            else if found then take true (l :: acc) rest
            else take false acc rest
        in
        let take = take false [] in
        respond ~status:`OK "text/plain; charset=utf-8"
          (String.concat "\n" (take lines))))
  | p when String.starts_with ~prefix:"/assets/" p -> (
    match m.assets with
    | Some root -> serve_file root (String.sub p 8 (String.length p - 8)) hdrs
    | None -> respond_404 ())
  | p when String.starts_with ~prefix:"/vendor/" p -> (
    match m.vendor with
    | Some root -> serve_file root (String.sub p 8 (String.length p - 8)) hdrs
    | None -> respond_404 ())
  | _ -> respond_404 ()

(* ------------------------------------------------------------------ *)
(* Live channels (M9): direct mount (this process owns the channels —
   delivery) or proxy to the renderer child's engine (dev, whose server
   child is spawned with --shine-live-proxy). *)

(* an ordered pump: a producer fiber queues whole lines; the consumer
   (the SSE response) takes them as chunks.  The wake is a promise
   chain, so a cancelled consumer poisons nothing. *)
type pump =
  { mu : Mutex.t
  ; q : string Queue.t
  ; mutable qbytes : int  (* backlog: the downstream-death signal *)
  ; mutable wake : unit Eio.Promise.t * unit Eio.Promise.u
  ; mutable eof : bool
  }

let pump_create () =
  let p, u = Eio.Promise.create () in
  { mu = Mutex.create (); q = Queue.create (); qbytes = 0; wake = (p, u); eof = false }

let pump_signal (p : pump) =
  let _, u = p.wake in
  let p', u' = Eio.Promise.create () in
  p.wake <- (p', u');
  Eio.Promise.resolve u ()

(* [false] when the backlog says the downstream is gone — the producer
   retires (and releases its upstream) instead of pumping forever *)
let pump_put (p : pump) s =
  Mutex.lock p.mu;
  Queue.add s p.q;
  p.qbytes <- p.qbytes + String.length s;
  let alive = p.qbytes < 4_000_000 in
  pump_signal p;
  Mutex.unlock p.mu;
  alive

let pump_eof (p : pump) =
  Mutex.lock p.mu;
  p.eof <- true;
  pump_signal p;
  Mutex.unlock p.mu

(* non-blocking: the queued lines as one chunk, or [None] when empty;
   [End_of_file] when drained and closed *)
let pump_try_take (p : pump) : string option =
  Mutex.lock p.mu;
  (match Queue.is_empty p.q with
  | true ->
    Mutex.unlock p.mu;
    if p.eof then raise End_of_file else None
  | false ->
    let buf = Buffer.create 512 in
    while not (Queue.is_empty p.q) do
      let s = Queue.pop p.q in
      p.qbytes <- p.qbytes - String.length s;
      Buffer.add_string buf s
    done;
    Mutex.unlock p.mu;
    Some (Buffer.contents buf))

(* block until signalled — a promise read atomically with the state it
   guards *)
let pump_wait (p : pump) : unit =
  Mutex.lock p.mu;
  let wake = fst p.wake in
  Mutex.unlock p.mu;
  Eio.Promise.await wake

type proxy =
  { client : Cohttp_eio.Client.t
  ; sw : Eio.Switch.t  (* the server's switch: the producer lives with it *)
  ; sleep : float -> unit  (* the env clock, for the re-poll *)
  ; url : string
  ; mutable started : bool
  ; mutable buf : string  (* unserved bytes of the current chunk *)
  ; mutable pos : int
  ; pump : pump
  }

(* the producer opens the upstream lazily and relays its lines; the
   upstream connection lives under its own switch, which ends only
   when the upstream does *)
let proxy_start (t : proxy) =
  Eio.Fiber.fork ~sw:t.sw (fun () ->
      (try
         Eio.Switch.run @@ fun psw ->
           let _, body =
             Cohttp_eio.Client.call t.client ~sw:psw `GET (Uri.of_string t.url)
           in
           let r = Eio.Buf_read.of_flow ~max_size:1_000_000 body in
           let rec loop () =
             (* returns when the downstream stops draining: a cancelled
                consumer leaves this producer pumping at nothing — the
                queue's backlog is the death signal *)
             if pump_put t.pump ((Eio.Buf_read.line r) ^ "\n") then loop ()
             else pump_eof t.pump
           in
           (try loop () with End_of_file -> pump_eof t.pump)
       with _ -> pump_eof t.pump))

module ProxySrc = struct
  type t = proxy

  let read_methods : t Eio.Flow.read_method list = []

  let single_read (t : t) (buf : Cstruct.t) : int =
    if not t.started then begin
      t.started <- true;
      proxy_start t
    end;
    (* serve from the leftover first: a chunk larger than the caller's
       read buffer (cohttp passes 4096) must carry its remainder, not
       drop it — dropping glued events into one line and starved every
       subscriber that outpaced its reader (found live, S20) *)
    let serve () =
      let len = min (String.length t.buf - t.pos) (Cstruct.length buf) in
      Cstruct.blit_from_string t.buf t.pos buf 0 len;
      t.pos <- t.pos + len;
      len
    in
    if t.pos < String.length t.buf then serve ()
    else begin
      (* never trust a single wake: a lost one (M9 saw sub-millisecond
         races between the producer's first line and this reader's first
         wait) is bounded by a 250 ms re-poll — a hiccup, not a stall *)
      let rec await_chunk () =
        match pump_try_take t.pump with
        | Some c -> c
        | None ->
          (match
             Eio.Fiber.any
               [ (fun () -> pump_wait t.pump)
               ; (fun () -> t.sleep 0.25) ]
           with
          | () -> await_chunk ())
      in
      t.buf <- await_chunk ();
      t.pos <- 0;
      serve ()
    end
end

let live_proxy_response (client : Cohttp_eio.Client.t) ~sw ~sleep ~port ~path =
  let url = Printf.sprintf "http://127.0.0.1:%d%s" port path in
  let body =
    Eio.Resource.T
      ( { client; sw; sleep; url; started = false; buf = ""; pos = 0
        ; pump = pump_create () }
      , Eio.Flow.Pi.source (module ProxySrc) )
  in
  Cohttp_eio.Server.respond
    ~headers:
      (Http.Header.of_list
         [ ("content-type", "text/event-stream"); ("cache-control", "no-cache") ])
    ~status:`OK ~body ()

(* the renderer child announces its engine at [dist/live.port] *)
let live_port (dist : _ Eio.Path.t option) =
  match dist with
  | None -> None
  | Some dist -> (
    try
      let s = String.trim (Eio.Path.load Eio.Path.(dist / "live.port")) in
      int_of_string_opt s
    with _ -> None)

(* [live_route] answers any [/live/…] request.  Short requests (input,
   probe, channels) relay eagerly with their status; streams proxy
   through a producer fiber under [sw]. *)
let live_route ~dist ~client ~sw ~sleep ~direct path req body =
  let meth = match Cohttp.Request.meth req with `POST -> "POST" | _ -> "GET" in
  if direct then (
    match Livecore.handle ~path ~meth body with
    | Some r -> r
    | None -> respond_404 ())
  else
    match live_port dist with
    | None ->
      respond ~status:`Service_unavailable "application/json"
        {|{"error":"live engine not running (no channels, or rebuild in flight)"}|}
    | Some port ->
      let url path = Printf.sprintf "http://127.0.0.1:%d%s" port path in
      if meth = "GET" && String.ends_with ~suffix:"/stream" path then
        live_proxy_response client ~sw ~sleep ~port ~path
      else
        (* eager relay: one round trip, body drained and re-served *)
        Eio.Switch.run @@ fun sw ->
          let req_body =
            match meth with
            | "POST" ->
              let s =
                match Eio.Buf_read.parse ~max_size:10_000_000 Eio.Buf_read.take_all body with
                | Ok s -> s
                | Error _ -> ""
              in
              Cohttp_eio.Body.of_string s
            | _ -> Cohttp_eio.Body.of_string ""
          in
          let m = if meth = "POST" then `POST else `GET in
          let resp, rbody =
            Cohttp_eio.Client.call client ~sw ~body:req_body m (Uri.of_string (url path))
          in
          let s =
            match Eio.Buf_read.parse ~max_size:10_000_000 Eio.Buf_read.take_all rbody with
            | Ok s -> s
            | Error _ -> ""
          in
          let ct =
            match Http.Header.get resp.Http.Response.headers "content-type" with
            | Some c -> c
            | None -> "application/json"
          in
          Cohttp_eio.Server.respond
            ~headers:(Http.Header.of_list [ ("content-type", ct) ])
            ~status:resp.Http.Response.status ~body:(Cohttp_eio.Body.of_string s) ()

let serve ?port ?host ?open_ m =
  Eio_main.run @@ fun env ->
  Eio.Switch.run @@ fun sw ->
  let port = Option.value port ~default:8080 in
  (* SHINE_HOST overrides the binding — e.g. "0.0.0.0" for Tailscale access *)
  let host =
    match Sys.getenv_opt "SHINE_HOST" with
    | Some h when h <> "" -> h
    | _ -> Option.value host ~default:"localhost"
  in
  let ip =
    match host with
    | "0.0.0.0" | "" -> Eio.Net.Ipaddr.V4.any
    | "localhost" | "127.0.0.1" -> Eio.Net.Ipaddr.V4.loopback
    | other ->
      Fmt.epr "shine: unknown host %S, binding localhost@." other;
      Eio.Net.Ipaddr.V4.loopback
  in
  let sock =
    Eio.Net.listen ~sw ~backlog:128 ~reuse_addr:true
      (Eio.Stdenv.net env)
      (`Tcp (ip, port))
  in
  if open_ = Some true then
    (try
       ignore
         (Eio.Process.spawn ~sw (Eio.Stdenv.process_mgr env)
            [ "xdg-open"; "http://" ^ host ^ ":" ^ string_of_int port ^ "/" ])
     with _ -> ());
  Fmt.pr "shine: http://%s:%d/  (arrows navigate, f fullscreen)@." host port;
  let mode = m env in
  (* M9: live channels — mounted directly when this process owns them
     (delivery, tests); the dev loop's server child proxies to the
     renderer child's engine instead (--shine-live-proxy). *)
  let live_proxy_mode =
    Array.exists (fun a -> a = "--shine-live-proxy") Sys.argv
    || Sys.getenv_opt "SHINE_LIVE_PROXY" = Some "1"
  in
  let live_direct = (not live_proxy_mode) && Livecore.has_channels () in
  if live_direct then Livecore.init ~clock:(Eio.Stdenv.clock env) ();
  let client = Cohttp_eio.Client.make ~https:None (Eio.Stdenv.net env) in
  let sleep d = Eio.Time.sleep (Eio.Stdenv.clock env) d in
  if live_direct then Livecore.start_engines ~sw;
  let callback _conn req body =
    let path = Uri.path (Cohttp.Request.uri req) in
    if String.starts_with ~prefix:"/live/" path then
      live_route ~dist:mode.dist ~client ~sw ~sleep ~direct:live_direct path req body
    else route mode req
  in
  let server = Cohttp_eio.Server.make ~callback () in
  Cohttp_eio.Server.run
    ~on_error:(fun e ->
      Fmt.epr "shine: connection error: %s@." (Printexc.to_string e))
    sock server

let deck ?port ?host ?open_ ?(assets = "assets") ?(vendor = "vendor") d =
  let html = Render.html d in
  serve ?port ?host ?open_ (fun env ->
      let fs = Eio.Stdenv.fs env in
      let cap = Option.map (fun p -> Eio.Path.(fs / p)) in
      {
        index = (fun () -> html);
        changed = (fun () -> None);
        assets = cap (Repr.realpath_opt assets);
        vendor = cap (Repr.resolve_vendor vendor);
        dist = None;
      })

let run ?port ?host ?open_ dir =
  serve ?port ?host ?open_ (fun env ->
      let cwd = Eio.Stdenv.cwd env in
      let fs = Eio.Stdenv.fs env in
      let dist = Eio.Path.(cwd / dir) in
      let index = Eio.Path.(dist / "index.html") in
      (* Eio refuses to traverse the symlinks Write.dir leaves in [dir], so
         resolve their real targets once and anchor restricted Eio.Path
         capabilities directly on those real directories. *)
      let cap_linked name fallback =
        let linked = Filename.concat dir name in
        let resolved =
          match Repr.realpath_opt linked with
          | Some p -> Some p
          | None -> fallback ()
        in
        Option.map (fun p -> Eio.Path.(fs / p)) resolved
      in
      {
        index = (fun () -> Eio.Path.load index);
        changed = (fun () -> fingerprint index);
        assets = cap_linked "assets" (fun () -> Repr.realpath_opt "assets");
        vendor = cap_linked "vendor" (fun () -> Repr.resolve_vendor "vendor");
        dist = Some dist;
      })
