(* M9: live channels — the actor API, the slide markup, audit, and the
   full closed loop (input → engine → SSE) against a forked server that
   mounts the engine directly, as delivery does. *)

open Shine
open Windtrap

(* ------------------------------------------------------------------ *)
(* Helpers                                                             *)

let has hay sub =
  let n = String.length sub in
  let found = ref false in
  if n > 0 then
    for i = 0 to String.length hay - n do
      if String.sub hay i n = sub then found := true
    done;
  !found

let rm_rf p =
  let rec go p =
    match Unix.lstat p with
    | exception Unix.Unix_error _ -> ()
    | { Unix.st_kind = Unix.S_DIR; _ } ->
        Array.iter (fun e -> go (Filename.concat p e)) (Sys.readdir p);
        Unix.rmdir p
    | _ -> Sys.remove p
  in
  go p

let count hay sub =
  let n = String.length sub in
  let c = ref 0 in
  if n > 0 then
    for i = 0 to String.length hay - n do
      if String.sub hay i n = sub then incr c
    done;
  !c

(* ------------------------------------------------------------------ *)
(* Channels: a counter (event-driven) and a ticker (clock-driven).
   Both register globally in this process — audit sees them. *)

let counter_view n =
  Printf.sprintf
    {|<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 40"><text x="4" y="28" font-size="28" fill="#d0d0d0">%d</text></svg>|}
    n

let counter =
  Live.channel ~id:"m9-counter" ~state:0
    ~on_input:(fun n -> function
      | Live.Fire "inc" -> n + 1
      | Live.Num ("set", v) -> int_of_float v
      | _ -> n)
    ~render:counter_view ()

let ticker =
  Live.channel ~id:"m9-ticker" ~state:0
    ~on_input:(fun n _ -> n)
    ~tick:(0.05, fun n -> n + 1)
    ~render:(fun n -> Printf.sprintf {|<svg xmlns="http://www.w3.org/2000/svg"><rect width="%d" height="4"/></svg>|} (min 99 n))
    ()

(* frames well past the 4 KiB read buffer: the proxy once dropped chunk
   remainders and glued the stream into one unparseable line (S20) *)
let fat =
  Live.channel ~id:"m9-fat" ~state:0
    ~on_input:(fun n _ -> n)
    ~tick:(0.05, fun n -> n + 1)
    ~render:(fun n ->
        Printf.sprintf
          {|<svg xmlns="http://www.w3.org/2000/svg"><!--%s--><text x="4" y="28">%d</text></svg>|}
          (String.make 9000 'x') n)
    ()

let orphan =
  Live.channel ~id:"m9-orphan" ~state:()
    ~on_input:(fun s _ -> s)
    ~render:(fun () -> {|<svg xmlns="http://www.w3.org/2000/svg"/>|})
    ()

let pane_deck () =
  let module S = Slide in
  Deck.v ~title:"live suite"
    [
      S.slide ~title:"panes"
        (List.map (fun c -> S.Live.pane ~w:300. ~h:120. c) (Live.registered ()));
    ]

(* ------------------------------------------------------------------ *)
(* In-process: the actor, the markup, audit, determinism               *)

let actor =
  group "the channel actor"
    [
      test "construction bakes the initial frame and registers" (fun () ->
          let ids = List.map Live.id (Live.registered ()) in
          mem string "m9-counter" ids;
          mem string "m9-ticker" ids;
          contains ~sub:{|<text x="4" y="28" font-size="28" fill="#d0d0d0">0</text>|}
            (Live.baked counter));

      test "apply folds, frame renders, step ticks" (fun () ->
          Live.apply counter (Live.Fire "inc");
          Live.apply counter (Live.Fire "inc");
          contains ~sub:{|>2<|} (Live.frame counter);
          Live.apply counter (Live.Num ("set", 7.));
          contains ~sub:{|>7<|} (Live.frame counter);
          Live.step ticker;
          Live.step ticker;
          contains ~sub:{|width="2"|} (Live.frame ticker);
          equal (option (float 0.001)) (Some 0.05) (Live.tick_period ticker));

      test "the deck renders byte-deterministically with channels" (fun () ->
          equal string (Render.html (pane_deck ())) (Render.html (pane_deck ()));
          contains ~sub:{|data-live="m9-counter"|} (Render.html (pane_deck ())));
    ]

let markup =
  group "slide markup"
    [
      test "panes carry their channel and pick" (fun () ->
          let module S = Slide in
          let h =
            Render.html
              (Deck.v
                 [
                   S.slide
                     [
                       S.Live.pane ~w:300. ~h:120. ~pick:"seed" counter;
                     ];
                 ])
          in
          contains ~sub:{|class="shine-live" data-live="m9-counter" data-pick="seed"|} h;
          contains ~sub:"shine-livewrap" h);

      test "widgets address the channel by wid" (fun () ->
          let module S = Slide in
          let h =
            Render.html
              (Deck.v
                 [
                   S.slide
                     [
                       S.Live.slider counter ~wid:"set" ~label:"value" ~min:0. ~max:9.
                         ~init:0. ();
                       S.Live.button counter ~wid:"inc" ~label:"bump" ();
                       S.Live.toggle counter ~wid:"on" ~label:"on" ~init:true ();
                       S.Live.pad counter ~wid:"aim" ();
                     ];
                 ])
          in
          contains ~sub:{|data-wid="set" data-wkind="slider"|} h;
          contains ~sub:{|data-wid="inc" data-wkind="button"|} h;
          contains ~sub:{|data-wid="on" data-wkind="toggle"|} h;
          contains ~sub:{|data-wid="aim" data-wkind="pad"|} h;
          contains ~sub:{|type="range"|} h;
          contains ~sub:{|min="0." max="9."|} h;
          contains ~sub:"shine-wlabel" h);

      test "Slide.svg embeds a raw document inline" (fun () ->
          let module S = Slide in
          let h =
            Render.html
              (Deck.v
                 [ S.slide [ S.svg ~w:400. ~h:300. {|<svg xmlns="http://www.w3.org/2000/svg"><rect width="10" height="10"/></svg>|} ] ])
          in
          contains ~sub:"shine-svg" h;
          contains ~sub:{|<rect width="10" height="10"/>|} h);
    ]

let audit_live =
  group "audit"
    [
      test "a channel with no pane is invisible" (fun () ->
          let module S = Slide in
          let deck =
            Deck.v [ S.slide [ S.Live.pane ~w:100. ~h:100. counter ] ]
          in
          let diags = Audit.deck ~assets:"no-such-dir" deck in
          is_true
            (List.exists (fun (d : Audit.t) ->
                 d.Audit.slide = 0 && has d.Audit.message {|live channel "m9-ticker" is registered but no pane shows it|})
               diags));

      test "duplicate wids on a channel collide" (fun () ->
          let module S = Slide in
          let deck =
            Deck.v
              [
                S.slide
                  [
                    S.Live.pane ~w:100. ~h:100. counter;
                    S.Live.slider counter ~wid:"set" ~min:0. ~max:1. ~init:0. ();
                    S.Live.slider counter ~wid:"set" ~min:0. ~max:1. ~init:0. ();
                  ];
              ]
          in
          let diags = Audit.deck ~assets:"no-such-dir" deck in
          is_true
            (List.exists (fun (d : Audit.t) ->
                 has d.Audit.message {|widget id "set" repeats|})
               diags));

      test "an empty baked frame is an error" (fun () ->
          let module S = Slide in
          let empty =
            Live.channel ~id:"m9-empty" ~state:() ~on_input:(fun s _ -> s)
              ~render:(fun () -> "") ()
          in
          let deck = Deck.v [ S.slide [ S.Live.pane ~w:100. ~h:100. empty ] ] in
          let diags = Audit.deck ~assets:"no-such-dir" deck in
          is_true
            (List.exists (fun (d : Audit.t) ->
                 has d.Audit.message {|baked an empty frame|})
               diags));

      test "every registered channel shown audits clean of live warnings" (fun () ->
          let diags = Audit.deck ~assets:"no-such-dir" (pane_deck ()) in
          is_true
            (List.for_all
               (fun (d : Audit.t) ->
                  not (has d.Audit.message "is registered but no pane shows it")
                  && not (has d.Audit.message "repeats on channel"))
               diags));
    ]

(* ------------------------------------------------------------------ *)
(* The closed loop, through a real server (the delivery mount)         *)

type fixture = { root : string; port : int; pid : int }

let make_tree root =
  let assets = Filename.concat root "assets" in
  let vendor = Filename.concat root "vendor" in
  Unix.mkdir assets 0o755;
  Unix.mkdir vendor 0o755;
  Write.dir ~assets ~vendor ~dir:(Filename.concat root "dist") (pane_deck ())

let start_server root =
  let base = 23000 + Random.int 20000 in
  let rec try_ = function
    | [] -> failwith "test_live: no free port"
    | p :: rest ->
        flush stdout;
        flush stderr;
        (match Unix.fork () with
         | 0 ->
             let devnull = Unix.openfile "/dev/null" [ Unix.O_WRONLY ] 0 in
             Unix.dup2 devnull Unix.stdout;
             Unix.dup2 devnull Unix.stderr;
             (try
                Unix.chdir root;
                Serve.run ~port:p "dist"
              with _ -> exit 3);
             exit 0
         | pid ->
             Unix.sleepf 0.4;
             (match Unix.waitpid [ Unix.WNOHANG ] pid with
              | 0, _ -> Some (p, pid)
              | _ -> try_ rest))
  in
  try_ [ base; base + 1; base + 2; base + 3 ]

let with_fixture () =
  let root = temp_dir ~prefix:"shine-live" () in
  make_tree root;
  let port, pid = match start_server root with Some x -> x | None -> failwith "no port" in
  { root; port; pid }

let stop_server f =
  (try Unix.kill f.pid Sys.sigterm with _ -> ());
  (try ignore (Unix.waitpid [] f.pid) with _ -> ());
  rm_rf f.root

(* one request through the client; returns status and body *)
let req ?(headers = []) ?(body = "") f meth path =
  Eio_main.run @@ fun env ->
  Eio.Switch.run @@ fun sw ->
  let open Eio.Std in
  let client = Cohttp_eio.Client.make ~https:None (Eio.Stdenv.net env) in
  let uri =
    Uri.of_string (Printf.sprintf "http://127.0.0.1:%d%s" f.port path)
  in
  let m = if meth = "POST" then `POST else `GET in
  let resp, rbody =
    Cohttp_eio.Client.call client ~sw ~headers:(Http.Header.of_list headers)
      ~body:(Cohttp_eio.Body.of_string body) m uri
  in
  let b =
    match Eio.Buf_read.parse ~max_size:10_000_000 Eio.Buf_read.take_all rbody with
    | Ok s -> s
    | Error _ -> ""
  in
  (resp.Http.Response.status, b)

(* read SSE [data:] events off a stream; returns after [want] of them *)
let read_events flow ~want =
  let r = Eio.Buf_read.of_flow ~max_size:1_000_000 flow in
  let rec loop n acc =
    if n >= want then List.rev acc
    else
      let l = try Eio.Buf_read.line r with End_of_file -> "" in
      if String.length l > 5 && String.sub l 0 5 = "data:" then
        loop (n + 1) (String.sub l 6 (String.length l - 6) :: acc)
      else loop n acc
  in
  loop 0 []

let closed_loop =
  bracket
    ~setup:with_fixture
    ~teardown:stop_server
    "the closed loop"
    (fun f ->
       subtest "routes" (fun () ->
           let st, b = req f "GET" "/live/channels" in
           is_true (st = `OK);
           contains ~sub:{|"m9-counter"|} b;
           contains ~sub:{|"m9-ticker"|} b;
           let st, _ = req f "GET" "/live/nope/channels" in
           is_true (st = `Not_found));

       subtest "input folds and answers" (fun () ->
           let st, b = req f "POST" ~body:{|{"id":"inc","fire":true}|} "/live/m9-counter/input" in
           is_true (st = `OK);
           contains ~sub:{|"ok":true|} b;
           let st, _ = req f "POST" ~body:{|{"nonsense":1}|} "/live/m9-counter/input" in
           is_true (st = `Bad_request));

       subtest "an event-driven channel streams what inputs cause" (fun () ->
           (* POSTs from a side fibre while the main fibre subscribes *)
           Eio_main.run @@ fun env ->
           Eio.Switch.run @@ fun sw ->
           let open Eio.Std in
           let client = Cohttp_eio.Client.make ~https:None (Eio.Stdenv.net env) in
           let post path json =
             let _, body =
               Cohttp_eio.Client.call client ~sw
                 ~headers:(Http.Header.of_list [ ("content-type", "application/json") ])
                 ~body:(Cohttp_eio.Body.of_string json) `POST
                 (Uri.of_string (Printf.sprintf "http://127.0.0.1:%d%s" f.port path))
             in
             ignore (Eio.Buf_read.parse ~max_size:100_000 Eio.Buf_read.take_all body)
           in
           Eio.Fiber.fork ~sw (fun () ->
               Eio.Time.sleep (Eio.Stdenv.clock env) 0.3;
               post "/live/m9-counter/input" {|{"id":"set","v":0}|};
               Eio.Time.sleep (Eio.Stdenv.clock env) 0.3;
               post "/live/m9-counter/input" {|{"id":"inc","fire":true}|};
               Eio.Time.sleep (Eio.Stdenv.clock env) 0.3;
               post "/live/m9-counter/input" {|{"id":"inc","fire":true}|});
           let _, stream =
             Cohttp_eio.Client.call client ~sw `GET
               (Uri.of_string (Printf.sprintf "http://127.0.0.1:%d/live/m9-counter/stream" f.port))
           in
           (* set-0, inc, inc: three frames; the last shows 2 *)
           let evs = read_events stream ~want:3 in
           equal int 3 (List.length evs);
           let last = List.nth evs 2 in
           contains ~sub:{|"rev":|} last;
           contains ~sub:{|>2<|} last);

       subtest "a ticking channel streams on its own clock" (fun () ->
           Eio_main.run @@ fun env ->
           Eio.Switch.run @@ fun sw ->
           let open Eio.Std in
           let client = Cohttp_eio.Client.make ~https:None (Eio.Stdenv.net env) in
           let _, stream =
             Cohttp_eio.Client.call client ~sw `GET
               (Uri.of_string (Printf.sprintf "http://127.0.0.1:%d/live/m9-ticker/stream" f.port))
           in
           let evs = read_events stream ~want:3 in
           equal int 3 (List.length evs);

           (* the frames advance: rev strictly increases *)
           let revs =
             List.map
               (fun ev ->
                  try
                    match Yojson.Safe.from_string ev with
                    | `Assoc xs -> (match List.assoc_opt "rev" xs with Some (`Int n) -> n | _ -> 0)
                    | _ -> 0
                  with _ -> 0)
               evs
           in
           is_true (List.hd revs < List.nth revs 1);
           is_true (List.nth revs 1 < List.nth revs 2));

       subtest "fat frames survive the read buffer (direct mount)" (fun () ->
           Eio_main.run @@ fun env ->
           Eio.Switch.run @@ fun sw ->
           let open Eio.Std in
           let client = Cohttp_eio.Client.make ~https:None (Eio.Stdenv.net env) in
           let _, stream =
             Cohttp_eio.Client.call client ~sw `GET
               (Uri.of_string (Printf.sprintf "http://127.0.0.1:%d/live/m9-fat/stream" f.port))
           in
           let evs = read_events stream ~want:5 in
           equal int 5 (List.length evs);
           (* every event must be complete: a chunk dropped at the 4 KiB
              read boundary glues events into one unparseable line *)
           List.iter
             (fun ev ->
                let j = try Some (Yojson.Safe.from_string ev) with _ -> None in
                match j with
                | Some (`Assoc xs) ->
                  is_true (List.mem_assoc "rev" xs);
                  (match List.assoc_opt "svg" xs with
                   | Some (`String s) -> at_least int ~than:9000 (String.length s)
                   | _ -> is_true false)
                | _ -> is_true false)
             evs);

       subtest "the dev proxy relays fat frames intact" (fun () ->
           (* a second server in proxy mode (SHINE_LIVE_PROXY), its
              dist/live.port naming the engine server above — the dev
              loop's exact shape.  Its port is scanned, not derived:
              [engine port + 1] once collided with an unrelated
              service and the client parked on its non-SSE replies. *)
           let root = temp_dir ~prefix:"shine-edge" () in
           let dist = Filename.concat root "dist" in
           let assets = Filename.concat root "assets" in
           let vendor = Filename.concat root "vendor" in
           Unix.mkdir assets 0o755;
           Unix.mkdir vendor 0o755;
           Write.dir ~assets ~vendor ~dir:dist (pane_deck ());
           let oc = open_out (Filename.concat dist "live.port") in
           output_string oc (string_of_int f.port);
           close_out oc;
           let base = 24000 + Random.int 18000 in
           let rec start = function
             | [] -> failwith "test_live: no free edge port"
             | p :: rest ->
                 flush stdout;
                 flush stderr;
                 (match Unix.fork () with
                  | 0 ->
                      (* keep the child's diagnostics: they were /dev/null
                         exactly once too often *)
                      let log =
                        open_out (Filename.concat root "edge.log")
                      in
                      let fd = Unix.descr_of_out_channel log in
                      Unix.dup2 fd Unix.stdout;
                      Unix.dup2 fd Unix.stderr;
                      Unix.putenv "SHINE_LIVE_PROXY" "1";
                      (try
                         Unix.chdir root;
                         Serve.run ~port:p "dist"
                       with _ -> exit 3);
                      exit 0
                  | pid ->
                      Unix.sleepf 0.4;
                      (match Unix.waitpid [ Unix.WNOHANG ] pid with
                       | 0, _ -> Some (p, pid)
                       | _ -> start rest))
           in
           let eport, epid =
             match start [ base; base + 1; base + 2; base + 3 ] with
             | Some x -> x
             | None -> failwith "unreachable"
           in
           let cleanup () =
             (try Unix.kill epid Sys.sigterm with _ -> ());
             (try ignore (Unix.waitpid [] epid) with _ -> ());
             rm_rf root
           in
           let work () =
             Eio_main.run @@ fun env ->
             Eio.Switch.run @@ fun sw ->
             let open Eio.Std in
             let client = Cohttp_eio.Client.make ~https:None (Eio.Stdenv.net env) in
             let _, stream =
               Cohttp_eio.Client.call client ~sw `GET
                 (Uri.of_string
                    (Printf.sprintf "http://127.0.0.1:%d/live/m9-fat/stream" eport))
             in
             let evs = read_events stream ~want:5 in
             equal int 5 (List.length evs);
             List.iter
               (fun ev ->
                  match try Some (Yojson.Safe.from_string ev) with _ -> None with
                  | Some (`Assoc xs) ->
                    (match List.assoc_opt "svg" xs with
                     | Some (`String s) -> at_least int ~than:9000 (String.length s)
                     | _ -> is_true false)
                  | _ -> is_true false)
               evs
           in
           (match work () with
            | () -> cleanup ()
            | exception e ->
              cleanup ();
              raise e));

       subtest "probe steers synchronously and measures" (fun () ->
           let st, b =
             req f "POST" ~body:{|[{"id":"inc","fire":true},{"id":"set","v":5}]|}
               "/live/m9-counter/probe"
           in
           is_true (st = `OK);
           contains ~sub:{|"results"|} b;
           contains ~sub:{|"ms"|} b;
           contains ~sub:{|"bytes"|} b);

       subtest "snap folds synchronously and returns svg" (fun () ->
           let st, b =
             req f "POST" ~body:{|{"id":"set","v":42}|}
               "/live/m9-counter/snap"
           in
           is_true (st = `OK);
           contains ~sub:{|"svg"|} b;
           contains ~sub:{|>42<|} b))

let () = exit (run "shine-live" [ actor; markup; audit_live; closed_loop ])
