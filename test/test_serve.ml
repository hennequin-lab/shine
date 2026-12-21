(* The serving contract, in-process: an orchestrator-style forked server
   (Serve.run in a child, like Dev.main does) probed with the cohttp-eio
   client — routes, byte-exact Range requests, revalidation, traversal
   safety — plus Write.dir's self-contained, deterministic output. *)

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

(* ------------------------------------------------------------------ *)
(* The fixture: a real deck written to a real tree, served like Dev
   serves it (the server child chdir's to the tree root, because
   Serve.run resolves ./assets and ./vendor from its cwd) *)

type fixture = { root : string; port : int; pid : int }

let deck =
  let module S = Slide in
  Deck.v ~title:"serve suite"
    [
      S.slide ~title:"one" [ S.h1 "first"; S.math {tex|a+b|tex} ];
      S.slide ~title:"two" [ S.image ~at:(100., 100.) ~w:200. "a.png" ];
      S.slide ~title:"three" [ S.txt "last" ];
    ]

let make_tree root =
  (* [root] itself exists: windtrap's [temp_dir] creates it *)
  let assets = Filename.concat root "assets" in
  let vendor = Filename.concat root "vendor" in
  Unix.mkdir assets 0o755;
  Unix.mkdir vendor 0o755;
  let write name s =
    let oc = open_out_bin (Filename.concat assets name) in
    output_string oc s;
    close_out oc
  in
  write "a.png" "PNGDATA";
  (* 200 printable bytes: '0'..'9' repeating, so slices read naturally *)
  write "range.bin" (String.init 200 (fun i -> Char.chr (48 + (i mod 10))));
  write "traversal-secret" "secret";
  let oc = open_out (Filename.concat root "trav.txt") in
  output_string oc "top-level";
  close_out oc;
  Write.dir ~assets ~vendor ~dir:(Filename.concat root "dist") (Components.number deck)

let start_server root =
  let base = 22000 + Random.int 20000 in
  let rec try_ = function
    | [] -> failwith "test_serve: no free port"
    | p :: rest ->
        flush stdout;
        flush stderr;
        (match Unix.fork () with
         | 0 ->
             (* the server child: silence, chdir to the tree, serve *)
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
              | 0, _ -> Some (p, pid) (* alive: bound *)
              | _ -> try_ rest (* died: port taken *)))
  in
  try_ [ base; base + 1; base + 2; base + 3 ]

let with_fixture () =
  let root = temp_dir ~prefix:"shine-serve" () in
  make_tree root;
  let port, pid = match start_server root with Some x -> x | None -> failwith "no port" in
  { root; port; pid }

let stop_server f =
  (try Unix.kill f.pid Sys.sigterm with _ -> ());
  (try ignore (Unix.waitpid [] f.pid) with _ -> ());
  rm_rf f.root

(* one GET per call: status, a header getter, the whole body *)
let get ?(headers = []) f path =
  Eio_main.run @@ fun env ->
  Eio.Switch.run @@ fun sw ->
  let open Eio.Std in
  let client = Cohttp_eio.Client.make ~https:None (Eio.Stdenv.net env) in
  let uri =
    Uri.of_string (Printf.sprintf "http://127.0.0.1:%d%s" f.port path)
  in
  let resp, body =
    Cohttp_eio.Client.call client ~sw
      ~headers:(Http.Header.of_list headers) `GET uri
  in
  let body =
    match Eio.Buf_read.parse ~max_size:10_000_000 Eio.Buf_read.take_all body with
    | Ok s -> s
    | Error _ -> ""
  in
  ( resp.Http.Response.status,
    (fun h -> Http.Header.get resp.Http.Response.headers h),
    body )

(* ------------------------------------------------------------------ *)

let written =
  group "Write.dir"
    [
      test "the dist tree is self-contained and byte-deterministic" (fun () ->
          let mk () =
            let root = temp_dir ~prefix:"shine-write" () in
            make_tree root;
            Filename.concat root "dist"
          in
          let dist = mk () in
          let dist2 = mk () in
          let read d n =
            let ic = open_in_bin (Filename.concat d n) in
            let s = really_input_string ic (in_channel_length ic) in
            close_in ic;
            s
          in
          (try
             contains ~sub:"serve suite" (read dist "index.html");
             equal string (read dist "index.html") (read dist2 "index.html");
             List.iter (fun n -> is_true (Sys.file_exists (Filename.concat dist n)))
               [ "report.json"; "preview.txt"; "slides.json"; "assets"; "vendor" ];
             (* symlinks in dist must resolve via stat (not circular self-links) *)
             is_true ((Unix.stat (Filename.concat dist "assets")).Unix.st_kind = Unix.S_DIR);
             is_true ((Unix.stat (Filename.concat dist "vendor")).Unix.st_kind = Unix.S_DIR)
           with e ->
             rm_rf (Filename.dirname dist);
             rm_rf (Filename.dirname dist2);
             raise e);
          rm_rf (Filename.dirname dist);
          rm_rf (Filename.dirname dist2));
    ]

let routes =
  bracket
    ~setup:with_fixture
    ~teardown:stop_server
    "the HTTP surface"
    (fun f ->
       let status_ok path =
         let st, _, body = get f path in
         is_true (st = `OK) ~msg:(path ^ " should be 200");
         body
       in
       subtest "/" (fun () ->
           let body = status_ok "/" in
           contains ~sub:"serve suite" body;
           contains ~sub:"<section" body);
       subtest "/index.html" (fun () ->
           ignore (status_ok "/index.html"));
       subtest "/changed" (fun () ->
           let st, _, body = get f "/changed" in
           is_true (st = `OK);
           is_true (String.length body > 0));
       subtest "/report" (fun () ->
           let st, ct, _ = get f "/report" in
           is_true (st = `OK);
           is_true (ct "content-type" = Some "application/json"));
       subtest "/preview/N slices one slide" (fun () ->
           let st, _, body = get f "/preview/2" in
           is_true (st = `OK);
           starts_with ~prefix:"== slide 2/" body);
       subtest "the presenter cockpit mounts the deck as mirrors" (fun () ->
           let st, _, body = get f "/presenter" in
           is_true (st = `OK);
           (* the current slide is a laser-carrying mirror, the next a
              plain one; controls and the agenda drive the deck *)
           contains ~sub:{|src="/?mirror=1#1"|} body;
           contains ~sub:{|src="/?mirror=next#2"|} body;
           contains ~sub:{|id="cur-frame"|} body;
           contains ~sub:{|id="next-frame"|} body;
           contains ~sub:{|id="agenda"|} body;
           contains ~sub:{|onclick="cmd('next')"|} body;
           contains ~sub:{|BroadcastChannel("shine-deck")|} body);

       subtest "/slides.json" (fun () ->
           let _, _, body = get f "/slides.json" in
           contains ~sub:"slides" body);
       subtest "assets are served" (fun () ->
           let _, _, body = get f "/assets/a.png" in
           equal string "PNGDATA" body);
       subtest "missing paths 404" (fun () ->
           let st, _, _ = get f "/nope" in
           is_true (st = `Not_found);
           let st, _, _ = get f "/assets/missing.png" in
           is_true (st = `Not_found));
       subtest "path traversal stays inside assets" (fun () ->
           (* if traversal worked this would read the tree's top-level
              file; safe serving 404s it *)
           let st, _, body = get f "/assets/../trav.txt" in
           is_true (st = `Not_found);
           not_contains ~sub:"top-level" body))

let ranges =
  bracket
    ~setup:with_fixture
    ~teardown:stop_server
    "range requests and revalidation"
    (fun f ->
       subtest "bytes=a-b is a byte-exact 206" (fun () ->
           let st, cr, body = get f ~headers:[ ("range", "bytes=4-7") ] "/assets/range.bin" in
           is_true (st = `Partial_content);
           equal string "4567" body;
           equal (option string) (Some "bytes 4-7/200") (cr "content-range"));
       subtest "suffix -n serves the last n bytes" (fun () ->
           let st, _, body = get f ~headers:[ ("range", "bytes=-8") ] "/assets/range.bin" in
           is_true (st = `Partial_content);
           equal string "23456789" body);
       subtest "range past EOF is 416" (fun () ->
           let st, _, _ = get f ~headers:[ ("range", "bytes=500-" ) ] "/assets/range.bin" in
           is_true (st = `Requested_range_not_satisfiable));
       subtest "ETag revalidation is 304" (fun () ->
           let _, hget, _ = get f "/assets/range.bin" in
           let etag = require_some (hget "etag") in
           let st, _, body =
             get f ~headers:[ ("if-none-match", etag) ] "/assets/range.bin"
           in
           is_true (st = `Not_modified);
           equal string "" body))

let () = exit (run "shine-serve" [ written; routes; ranges ])
