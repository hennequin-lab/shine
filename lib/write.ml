(** Deck → directory.  See {!Write}. *)

let failwhat m = Fmt.failwith "shine: %s" m

let report_json (diags : Audit.t list) : string =
  Yojson.Safe.to_string
    (`List
       (List.map
          (fun d ->
            `Assoc
              [ ("slide", `Int d.Audit.slide)
              ; ( "severity"
                , `String
                    (match d.Audit.severity with
                    | `Error -> "error"
                    | `Warning -> "warning") )
              ; ("message", `String d.Audit.message)
              ])
          diags))

(* minutes → [m]m:ss *)
let fmt_min (m : float) : string =
  let whole = int_of_float m in
  let secs = int_of_float ((m -. float_of_int whole) *. 60.) in
  Printf.sprintf "%d:%02d" whole secs

(* per-slide metadata for the presenter view: title, notes, time, steps *)
let slides_json (d : Repr.deck) : string =
  let slides =
    List.map
      (fun (s : Repr.slide) ->
        let w, _ = Steps.resolve_els { cur = 1; max = 1 } s.els in
        `Assoc
          [ ("title", `String (Option.value s.title ~default:""))
          ; ("notes", `String (Option.value s.notes ~default:""))
          ; ("time", `Float (Option.value s.time ~default:0.))
          ; ("steps", `Int w.max)
          ])
      d.slides
  in
  let total =
    List.fold_left
      (fun acc (s : Repr.slide) -> acc +. Option.value s.time ~default:0.)
      0. d.slides
  in
  Yojson.Safe.to_string
    (`Assoc [ ("total", `Float total); ("slides", `List slides) ])

let dir ?(assets = "assets") ?(vendor = "vendor") ~dir d =
  let d = Components.number d in
  let html = Render.html d in
  let index = Fpath.v (Filename.concat dir "index.html") in
  (match Bos.OS.Dir.create ~path:true (Fpath.v dir) with
  | Ok _ -> ()
  | Error (`Msg m) -> failwhat ("create " ^ dir ^ ": " ^ m));
  (* audit: the checks a blind author needs; surfaced again at /report *)
  let diags = Audit.deck ~assets d in
  let nslides = List.length d.Repr.slides in
  let total_time =
    List.fold_left
      (fun acc (s : Repr.slide) -> acc +. Option.value s.time ~default:0.)
      0. d.Repr.slides
  in
  let budget =
    if total_time > 0. then " · " ^ fmt_min total_time ^ " budget" else ""
  in
  let live =
    match List.length (Live.registered ()) with
    | 0 -> ""
    | n -> Printf.sprintf " · %d live channel%s" n (if n = 1 then "" else "s")
  in
  (match diags with
  | [] -> Fmt.pr "shine: %d slides%s%s · clean@." nslides budget live
  | ds ->
    let e = List.length (List.filter (fun x -> x.Audit.severity = `Error) ds) in
    let w = List.length ds - e in
    Fmt.pr "shine: %d slides%s%s · %d error%s · %d warning%s@." nslides budget live e
      (if e = 1 then "" else "s")
      w
      (if w = 1 then "" else "s");
    List.iter
      (fun x ->
        Fmt.pr "  ! [%s] slide %d: %s@."
          (match x.Audit.severity with `Error -> "error" | `Warning -> "warning")
          x.Audit.slide x.Audit.message)
      ds);
  (* atomic: readers (the server) never see a half-written page *)
  let tmp = Fpath.v (Filename.concat dir "index.html.tmp") in
  (match Bos.OS.File.write tmp html with
  | Ok () -> ()
  | Error (`Msg m) -> failwhat ("write index.html: " ^ m));
  (try Sys.rename (Filename.concat dir "index.html.tmp") (Fpath.to_string index)
   with e -> failwhat ("rename index.html: " ^ Printexc.to_string e));
  let out name content =
    let f = Fpath.v (Filename.concat dir name) in
    (match Bos.OS.File.write f content with
    | Ok () -> ()
    | Error (`Msg m) -> failwhat ("write " ^ name ^ ": " ^ m))
  in
  out "report.json" (report_json diags);
  out "preview.txt" (Preview.deck d diags);
  out "slides.json" (slides_json d);
  if Sys.getenv_opt "SHINE_STRICT" = Some "1" && diags <> [] then (
    Fmt.epr "shine: SHINE_STRICT is set and %d diagnostic(s) were found@."
      (List.length diags);
    exit 1);
  let link name resolved fallback_label =
    let raw_dst = Filename.concat dir name in
    let dst = Fpath.v raw_dst in
    match resolved with
    | Some real_target -> (
      (try Unix.unlink raw_dst with _ -> ());
      match Bos.OS.Path.symlink ~force:true ~target:(Fpath.v real_target) dst with
      | Ok () -> ()
      | Error (`Msg m) -> failwhat ("link " ^ name ^ ": " ^ m))
    | None -> Fmt.epr "shine: note: no %s directory at %s@." name fallback_label
  in
  link "assets" (Repr.realpath_opt assets) assets;
  link "vendor" (Repr.resolve_vendor vendor) vendor;
  Fmt.pr "shine: wrote %a@." Fpath.pp index
