(** Internal: the live engine — channel orchestration, SSE streaming,
    input and probe routes, hosting.  Private module (no [.mli]): the
    public face is {!Live}; {!Serve}, {!Dev} and {!Write} use this from
    inside the library.

    Design notes (S18 spike lessons, PLAN.md §10):
    - no shared-cell condition awaits: every wait is a per-subscriber
      promise chain, so a cancelled subscriber can poison nothing;
    - no awaits under mutexes — critical sections are tiny and total;
    - subscribers get a keepalive comment every 15 s, so a dead
      connection's pump fails on its next write.

    v1 simplification, accepted: a subscriber's mailbox lives as long
    as the process (bounded by page loads; the dev loop respawns per
    rebuild). *)

(* ------------------------------------------------------------------ *)
(* Per-subscriber mailbox: the latest frame + a promise chain. *)

type mbox =
  { mu : Mutex.t
  ; mutable latest : (int * string) option  (* rev, SSE event bytes *)
  ; mutable wake : unit Eio.Promise.t * unit Eio.Promise.u
  }

let mbox_create () =
  let p, u = Eio.Promise.create () in
  { mu = Mutex.create (); latest = None; wake = (p, u) }

let mbox_publish (m : mbox) (rev : int) (event : string) =
  Mutex.lock m.mu;
  match m.latest with
  | Some (r, _) when r >= rev -> Mutex.unlock m.mu  (* stale *)
  | _ ->
    m.latest <- Some (rev, event);
    let _, u = m.wake in
    let p, u' = Eio.Promise.create () in
    m.wake <- (p, u');
    Eio.Promise.resolve u ();
    Mutex.unlock m.mu

(* The SSE body: a custom source that blocks until the next unseen
   frame, or times out with a keepalive comment.  Toplevel module (the
   S18 lesson: no [module … in] for Pi sources). *)
type sub =
  { m : mbox
  ; sleep : float -> unit  (* the env's clock, as a sleep *)
  ; mutable seen : int
  ; mutable buf : string
  ; mutable pos : int
  ; }

let sse_event (rev : int) (svg : string) : string =
  "data: " ^ Yojson.Safe.to_string (`Assoc [ ("rev", `Int rev); ("svg", `String svg) ]) ^ "\n\n"

let sub_await (t : sub) : string =
  (* the next SSE bytes: a frame when one is unseen, a keepalive on a
     15 s lull.  [Fiber.any] cancels the loser, so a frame arriving
     mid-timeout wins at once. *)
  let rec await_frame () =
    Mutex.lock t.m.mu;
    let p = fst t.m.wake in
    let latest = t.m.latest in
    Mutex.unlock t.m.mu;
    match latest with
    | Some (rev, s) when rev > t.seen ->
      t.seen <- rev;
      s
    | _ ->
      Eio.Promise.await p;
      await_frame ()
  in
  Eio.Fiber.any
    [ (fun () -> await_frame ())
    ; (fun () ->
        t.sleep 15.;
        ": keepalive\n\n")
    ]

module Sub = struct
  type t = sub

  let read_methods : t Eio.Flow.read_method list = []

  let single_read (t : t) (buf : Cstruct.t) : int =
    if t.pos < String.length t.buf then begin
      let len = min (String.length t.buf - t.pos) (Cstruct.length buf) in
      Cstruct.blit_from_string t.buf t.pos buf 0 len;
      t.pos <- t.pos + len;
      len
    end
    else begin
      t.buf <- sub_await t;
      t.pos <- 0;
      let len = min (String.length t.buf) (Cstruct.length buf) in
      Cstruct.blit_from_string t.buf t.pos buf 0 len;
      t.pos <- len;
      len
    end
end

let sub_source (t : sub) : _ Eio.Resource.t =
  Eio.Resource.T (t, Eio.Flow.Pi.source (module Sub))

(* ------------------------------------------------------------------ *)
(* Per-channel engine state (the ambient clock is set at init). *)

type eng =
  { ch : Live.channel
  ; mutable mboxes : mbox list
  ; mutable pending : Live.input list
  ; mutable rev : int
  ; mu : Mutex.t  (* guards mboxes, pending, rev, wake *)
  ; mutable wake : unit Eio.Promise.t * unit Eio.Promise.u
  }

let engines : (string, eng) Hashtbl.t = Hashtbl.create 8

let sleep : (float -> unit) option ref = ref None

let init ~clock:clk () = sleep := Some (fun d -> Eio.Time.sleep clk d)

let eng_of (c : Live.channel) =
  match Hashtbl.find_opt engines (Live.id c) with
  | Some e -> e
  | None ->
    let p, u = Eio.Promise.create () in
    let e =
      { ch = c; mboxes = []; pending = []; rev = 0
      ; mu = Mutex.create (); wake = (p, u) }
    in
    Hashtbl.replace engines (Live.id c) e;
    e

let eng_wake (e : eng) =
  Mutex.lock e.mu;
  let _, u = e.wake in
  let p, u' = Eio.Promise.create () in
  e.wake <- (p, u');
  Eio.Promise.resolve u ();
  Mutex.unlock e.mu

let eng_await (e : eng) =
  let p =
    Mutex.lock e.mu;
    let p = fst e.wake in
    Mutex.unlock e.mu;
    p
  in
  Eio.Promise.await p

let eng_snapshot (e : eng) =
  Mutex.lock e.mu;
  let pending = e.pending in
  let mboxes = e.mboxes in
  let watched = mboxes <> [] in
  Mutex.unlock e.mu;
  (pending, mboxes, watched)

let eng_push (e : eng) (x : Live.input) =
  Mutex.lock e.mu;
  e.pending <- e.pending @ [ x ];
  Mutex.unlock e.mu;
  eng_wake e

let eng_add_mbox (e : eng) (m : mbox) =
  Mutex.lock e.mu;
  e.mboxes <- m :: e.mboxes;
  Mutex.unlock e.mu;
  eng_wake e

let eng_publish (e : eng) =
  let svg = Live.frame e.ch in
  Mutex.lock e.mu;
  e.rev <- e.rev + 1;
  let rev = e.rev in
  let mboxes = e.mboxes in
  Mutex.unlock e.mu;
  let event = sse_event rev svg in
  List.iter (fun m -> mbox_publish m rev event) mboxes

let eng_process (e : eng) =
  Mutex.lock e.mu;
  let xs = e.pending in
  e.pending <- [];
  Mutex.unlock e.mu;
  List.iter (Live.apply e.ch) xs;
  eng_publish e

(* the channel's fibre.  The decision — process inputs, tick, or park —
   is taken ATOMICICALLY with the promise it parks on: a wake landing
   between a state check and the await would otherwise be lost (the
   promise was already swapped), parking the fibre forever despite
   waiting work.  Found the hard way in M9. *)
let rec run_channel (e : eng) : unit =
  let dt = Live.tick_period e.ch in
  let action =
    Mutex.lock e.mu;
    let a =
      if e.pending <> [] then `Process
      else
        match (dt, e.mboxes <> []) with
        | Some dt', true -> `Tick dt'
        | _ -> `Park (fst e.wake)
    in
    Mutex.unlock e.mu;
    a
  in
  (match action with
   | `Process ->
     (* fold every pending input, then render and publish one frame *)
     eng_process e
   | `Tick dt ->
     (* ticks are the metronome: inputs arriving mid-sleep fold on the
        next round, at most [dt] later *)
     (match !sleep with
      | Some sl -> sl dt
      | None -> ());
     Live.step e.ch;
     eng_publish e
   | `Park p ->
     (* parked until an input arrives or the first subscriber lands *)
     Eio.Promise.await p);
  run_channel e

let start_engines ~sw =
  (* one fibre per channel *)
  List.iter
    (fun c ->
       let e = eng_of c in
       Eio.Fiber.fork ~sw (fun () -> run_channel e))
    (Live.registered ())

(* ------------------------------------------------------------------ *)
(* Routes: input, stream, probe, channels.  Shared by the engine host
   (dev) and Serve.run's direct mount (delivery). *)

let has_channels () = Live.registered () <> []

let respond_json ?(status = `OK) (j : Yojson.Safe.t) : Cohttp_eio.Server.response =
  Cohttp_eio.Server.respond
    ~headers:(Http.Header.of_list [ ("content-type", "application/json") ])
    ~status ~body:(Cohttp_eio.Body.of_string (Yojson.Safe.to_string j)) ()

let respond_404 () =
  Cohttp_eio.Server.respond
    ~headers:(Http.Header.of_list [ ("content-type", "application/json") ])
    ~status:`Not_found
    ~body:(Cohttp_eio.Body.of_string {|{"error":"no such live channel"}|}) ()

(* the client's wire format, one object per widget event:
   {"id":"gain","v":1.5} | {"id":"pad","x":.2,"y":.8} | {"id":"go","fire":true} *)
let input_of_json (j : Yojson.Safe.t) : Live.input option =
  match j with
  | `Assoc fields ->
    let id = ref None and v = ref None and x = ref None and y = ref None
    and fire = ref false in
    List.iter
      (function
        | "id", `String s -> id := Some s
        | "v", `Float f -> v := Some f
        | "v", `Int n -> v := Some (float_of_int n)
        | "x", `Float f -> x := Some f
        | "x", `Int n -> x := Some (float_of_int n)
        | "y", `Float f -> y := Some f
        | "y", `Int n -> y := Some (float_of_int n)
        | "fire", `Bool b -> fire := b
        | _ -> ())
      fields;
    (match (!id, !v, !x, !y, !fire) with
     | Some id, Some v, _, _, _ -> Some (Live.Num (id, v))
     | Some id, _, Some x, Some y, _ -> Some (Live.Vec2 (id, x, y))
     | Some id, _, _, _, true -> Some (Live.Fire id)
     | _ -> None)
  | _ -> None

let read_body (body : Cohttp_eio.Body.t) : string =
  match Eio.Buf_read.parse ~max_size:10_000_000 Eio.Buf_read.take_all body with
  | Ok s -> s
  | Error _ -> ""

(* [handle] answers a [/live/…] request, or [None] when [path] is not a
   live route.  Callers must have run {!init} (Serve.run does). *)
let rec handle ~(path : string) ~(meth : string) (body : Cohttp_eio.Body.t) :
    Cohttp_eio.Server.response option =
  if not (String.starts_with ~prefix:"/live/" path) then None
  else
    let rest = String.sub path 6 (String.length path - 6) in
    (* the bare list route [/live/channels]; everything else is
       [/live/<cid>/<route>] *)
    if rest = "channels" then
      Some
        (respond_json
           (`Assoc
              [ ( "channels"
                , `List (List.map (fun c -> `String (Live.id c)) (Live.registered ())) )
              ]))
    else
      let cid, route =
        match String.index_opt rest '/' with
        | Some i ->
          ( String.sub rest 0 i
          , String.sub rest (i + 1) (String.length rest - i - 1) )
        | None -> (rest, "")
      in
      let chan =
        List.find_opt (fun c -> Live.id c = cid) (Live.registered ())
      in
    Some
      (match (chan, route, meth) with
       | None, _, _ -> respond_404 ()
       | Some c, "input", "POST" ->
         let j =
           try Yojson.Safe.from_string (read_body body) with _ -> `Null
         in
         (match input_of_json j with
          | Some x ->
            eng_push (eng_of c) x;
            respond_json (`Assoc [ ("ok", `Bool true) ])
          | None ->
            respond_json ~status:`Bad_request (`Assoc [ ("ok", `Bool false) ]))
       | Some c, "stream", "GET" -> (
         match !sleep with
         | None ->
           respond_json ~status:`Internal_server_error
             (`Assoc [ ("error", `String "live engine not initialised") ])
         | Some sl ->
           let e = eng_of c in
           let m = mbox_create () in
           eng_add_mbox e m;
           let t = { m; sleep = sl; seen = 0; buf = ": hello\n\n"; pos = 0 } in
           Cohttp_eio.Server.respond
             ~headers:
               (Http.Header.of_list
                  [ ("content-type", "text/event-stream")
                  ; ("cache-control", "no-cache")
                  ])
             ~status:`OK ~body:(sub_source t) ())
       | Some c, "probe", "POST" ->
         (* fold a scripted list of inputs synchronously, measuring each *)
         let e = eng_of c in
         let js =
           try
             match Yojson.Safe.from_string (read_body body) with
             | `List js -> List.filter_map input_of_json js
             | _ -> []
           with _ -> []
         in
         let results =
           List.map
             (fun x ->
                let t0 = Unix.gettimeofday () in
                Live.apply c x;
                let f = Live.frame c in
                let ms = (Unix.gettimeofday () -. t0) *. 1000. in
                `Assoc [ ("ms", `Float ms); ("bytes", `Int (String.length f)) ])
             js
         in
         Mutex.lock e.mu;
         let rev = e.rev in
         Mutex.unlock e.mu;
         respond_json
           (`Assoc [ ("rev", `Int rev); ("results", `List results) ])
       | Some c, "snap", "POST" ->
         (* fold inputs synchronously and return the rendered SVG directly —
            allows ?shot=1 headless capture at any fragment step without SSE *)
         let js =
           try
             match Yojson.Safe.from_string (read_body body) with
             | `List js -> List.filter_map input_of_json js
             | j -> Option.to_list (input_of_json j)
           with _ -> []
         in
         List.iter (Live.apply c) js;
         respond_json (`Assoc [ ("svg", `String (Live.frame c)) ])
       | Some _, _, _ -> respond_404 ())
