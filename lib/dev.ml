(** The dev loop.  See {!Dev}. *)

let has_arg (flag : string) = Array.exists (fun a -> a = flag) Sys.argv

let arg_after (flag : string) : string option =
  let argv = Sys.argv in
  let n = Array.length argv in
  let rec find i =
    if i + 1 >= n then None
    else if argv.(i) = flag then Some argv.(i + 1)
    else find (i + 1)
  in
  find 0

(* [Some "demo/slides.exe"] when the executable sits in a dune build dir *)
let target_of_executable () =
  let exe = Sys.executable_name in
  let sep = "_build/default/" in
  let seplen = String.length sep in
  let rec find from =
    if from + seplen > String.length exe then None
    else if String.sub exe from seplen = sep then
      Some (String.sub exe (from + seplen) (String.length exe - from - seplen))
    else find (from + 1)
  in
  find 0

(* ------------------------------------------------------------------ *)
(* M9: the renderer child of an interactive deck stays alive and hosts
   the live engine — the closures live in this binary, not in the
   static server child, which proxies [/live/*] here. *)

let live_engine_server (dist : string) : unit =
  Eio_main.run @@ fun env ->
  Eio.Switch.run @@ fun sw ->
  let sock =
    Eio.Net.listen ~sw ~backlog:32 ~reuse_addr:true (Eio.Stdenv.net env)
      (`Tcp (Eio.Net.Ipaddr.V4.loopback, 0))
  in
  let port =
    match Eio.Net.listening_addr sock with
    | `Tcp (_, p) -> p
    | _ -> 0
  in
  Livecore.init ~clock:(Eio.Stdenv.clock env) ();
  (* announce atomically: the server child reads this fresh per request,
     so a rebuild's new engine is picked up at once *)
  let tmp = Filename.concat dist "live.port.tmp" in
  let oc = open_out tmp in
  output_string oc (string_of_int port);
  close_out oc;
  (try Sys.rename tmp (Filename.concat dist "live.port")
   with e ->
     Fmt.epr "shine: cannot write live.port: %s@." (Printexc.to_string e));
  Fmt.pr "shine: live engine on 127.0.0.1:%d@." port;
  Livecore.start_engines ~sw;
  let callback _conn req body =
    let path = Uri.path (Cohttp.Request.uri req) in
    let meth = match Cohttp.Request.meth req with `POST -> "POST" | _ -> "GET" in
    match Livecore.handle ~path ~meth body with
    | Some r -> r
    | None ->
      Cohttp_eio.Server.respond
        ~headers:(Http.Header.of_list [ ("content-type", "text/plain") ])
        ~status:`Not_found ~body:(Cohttp_eio.Body.of_string "not found\n") ()
  in
  Cohttp_eio.Server.run
    ~on_error:(fun e -> Fmt.epr "shine: live engine error: %s@." (Printexc.to_string e))
    sock (Cohttp_eio.Server.make ~callback ())

(* The orchestrator: plain Unix, no eio — the server and the re-render
   children run it in their own processes.  Ctrl-C reaches everyone: the
   whole process group gets SIGINT. *)
let parent ?port ?host ~dist ~assets ?target ?dune ?interval_ms action =
  (* first render: this binary is fresh *)
  action ~dist ~assets;
  let bin = Sys.executable_name in
  let spawn args =
    Unix.create_process bin (Array.of_list (bin :: args)) Unix.stdin Unix.stdout Unix.stderr
  in
  (* an interactive deck: the static server child proxies /live/* to the
     renderer child's engine, and the renderer child stays alive *)
  let live = Livecore.has_channels () in
  let server_args =
    if live then [ "--shine-serve"; dist; "--shine-live-proxy" ]
    else [ "--shine-serve"; dist ]
  in
  let server_pid = spawn server_args in
  let live_pid : int option ref = ref None in
  let kill_live () =
    match !live_pid with
    | Some pid ->
      (try Unix.kill pid Sys.sigterm with _ -> ());
      (try ignore (Unix.waitpid [] pid) with _ -> ());
      live_pid := None
    | None -> ()
  in
  let spawn_live () =
    kill_live ();
    (* transient dune races (exec bit) make the child exit early; the
       next fingerprint tick retries — same recovery as static decks *)
    (match
       (try Some (spawn [ "--shine-child"; dist; "--shine-assets"; assets ]) with
        | e ->
          Fmt.epr "shine: renderer not spawnable yet (%s), retrying@."
            (Printexc.to_string e);
          None)
     with
    | None -> ()
    | Some pid -> live_pid := Some pid)
  in
  if live then spawn_live ();
  let target = match target with Some t -> Some t | None -> target_of_executable () in
  let dune_pid =
    if dune = Some false then None
    else
      match target with
      | None ->
        Fmt.epr
          "shine: cannot tell the dune target from %s; pass ~target to Dev.main — rebuilds are still picked up@."
          bin;
        None
      | Some t -> (
        try
          Some
            (Unix.create_process "dune" [| "dune"; "build"; "--watch"; t |]
               Unix.stdin Unix.stdout Unix.stderr)
        with e ->
          Fmt.epr "shine: cannot spawn dune watch: %s@." (Printexc.to_string e);
          None)
  in
  let fingerprint () =
    try
      let st = Unix.stat bin in
      Some (st.Unix.st_mtime, st.Unix.st_size)
    with _ -> None
  in
  let last = ref (fingerprint ()) in
  let interval = float_of_int (Option.value interval_ms ~default:250) /. 1000. in
  (* static decks: render in a child and wait; transient spawn races
     (dune's exec bit) are retried on the next tick *)
  let static_rerender fp =
    match
      (try
         Some (spawn [ "--shine-child"; dist; "--shine-assets"; assets ])
       with e ->
         Fmt.epr "shine: renderer not spawnable yet (%s), retrying@." (Printexc.to_string e);
         None)
    with
    | None -> ()
    | Some pid ->
      let _, status = Unix.waitpid [] pid in
      last := Some fp;
      (match status with
      | Unix.WEXITED 0 -> Fmt.pr "shine: new build - re-rendered %s@." dist
      | _ -> Fmt.epr "shine: renderer exited with an error (deck broken?)@.")
  in
  let rec loop () =
    Unix.sleepf interval;
    match (try Unix.waitpid [ Unix.WNOHANG ] server_pid with _ -> (1, Unix.WEXITED 0)) with
    | 0, _ -> (
      (* server still running *)
      (match fingerprint () with
      | Some fp when !last <> Some fp -> (
        if live then begin
          (* fresh renderer: re-render + host, killing the old engine;
             state resets by design: new code, new state *)
          spawn_live ();
          last := Some fp;
          Fmt.pr "shine: new build - live engine respawned@." end
        else static_rerender fp)
      | _ -> ());
      loop ())
    | _ -> (
      (* the server exited: wind down *)
      kill_live ();
      (match dune_pid with
      | Some dp ->
        (try Unix.kill dp Sys.sigterm with _ -> ());
        ignore (Unix.waitpid [] dp)
      | None -> ());
      Fmt.epr "shine: server exited, bye@.")
  in
  loop ()

let main ?port ?host ?dist ?assets ?target ?dune ?interval_ms action =
  let dfl_dist = Option.value dist ~default:"_dist" in
  let dfl_assets = Option.value assets ~default:"assets" in
  if has_arg "--shine-child" then (
    (* renderer child: render; interactive decks then host the engine
       for as long as the parent lets them live *)
    let dist = Option.value (arg_after "--shine-child") ~default:dfl_dist in
    action
      ~dist
      ~assets:(Option.value (arg_after "--shine-assets") ~default:dfl_assets);
    if Livecore.has_channels () then live_engine_server dist
    else
      (* a respawned deck without channels must not leave the previous
         engine's announcement behind: the server would proxy to a corpse *)
      (try Unix.unlink (Filename.concat dist "live.port") with _ -> ()))
  else if has_arg "--shine-serve" then
    (* server child: plain {!Serve.run}, in its own event loop *)
    Serve.run ?port ?host (Option.value (arg_after "--shine-serve") ~default:dfl_dist)
  else
    match Sys.getenv_opt "SHINE_DEV_CHILD" with
    | Some "1" ->
      (* the env transport, as documented *)
      action
        ~dist:(Option.value (Sys.getenv_opt "SHINE_DEV_DIST") ~default:dfl_dist)
        ~assets:(Option.value (Sys.getenv_opt "SHINE_DEV_ASSETS") ~default:dfl_assets)
    | _ ->
      parent ?port ?host ~dist:dfl_dist ~assets:dfl_assets ?target ?dune ?interval_ms
        action
