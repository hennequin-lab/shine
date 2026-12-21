open Repr

let sprintf = Printf.sprintf
let cs (c : Theme.color) : string = (c :> string)

(* ------------------------------------------------------------------ *)
(* helpers                                                             *)

(* relative luminance of a #rrggbb colour *)
let hex_lum (c : string) : float option =
  if String.length c = 7 && c.[0] = '#' then
    try
      let byte i = float_of_int (int_of_string ("0x" ^ String.sub c (1 + (2 * i)) 2)) in
      let lin v =
        let v = v /. 255. in
        if v <= 0.03928 then v /. 12.92 else ((v +. 0.055) /. 1.055) ** 2.4
      in
      Some (0.2126 *. lin (byte 0) +. 0.7152 *. lin (byte 1) +. 0.0722 *. lin (byte 2))
    with _ -> None
  else None

let contrast a b =
  match (hex_lum a, hex_lum b) with
  | Some la, Some lb -> Some (((max la lb) +. 0.05) /. ((min la lb) +. 0.05))
  | _ -> None

(* first occurrence of [needle] in [hay], if any *)
let find_sub ?(from = 0) hay needle =
  let n = String.length needle and m = String.length hay in
  let rec go i =
    if i + n > m then None
    else if String.sub hay i n = needle then Some i
    else go (i + 1)
  in
  go from

(* big-endian / little-endian byte helpers *)
let be16 s i = ((Char.code s.[i] lsl 8) lor Char.code s.[i + 1])
let be32 s i =
  (Char.code s.[i] lsl 24) lor (Char.code s.[i + 1] lsl 16)
  lor (Char.code s.[i + 2] lsl 8) lor Char.code s.[i + 3]
let le16 s i = (Char.code s.[i] lor (Char.code s.[i + 1] lsl 8))

(* width/height ratio from a PNG, JPEG or GIF header *)
let raster_aspect (path : string) : float option =
  try
    let ic = open_in_bin path in
    let head = really_input_string ic (min 65536 (in_channel_length ic)) in
    close_in ic;
    let n = String.length head in
    if n >= 24 && String.sub head 0 4 = "\137PNG" then
      let w = be32 head 16 and h = be32 head 20 in
      if h > 0 then Some (float_of_int w /. float_of_int h) else None
    else if n >= 10 && (String.sub head 0 3 = "GIF") then
      let w = le16 head 6 and h = le16 head 8 in
      if h > 0 then Some (float_of_int w /. float_of_int h) else None
    else if n >= 4 && Char.code head.[0] = 0xFF && Char.code head.[1] = 0xD8 then
      (* JPEG: walk markers to the first SOF *)
      let rec scan i =
        if i + 1 >= n then None
        else if Char.code head.[i] <> 0xFF then scan (i + 1)
        else
          let m = Char.code head.[i + 1] in
          if m = 0xFF then scan (i + 1)
          else if m = 0xD8 || m = 0x01 || (m >= 0xD0 && m <= 0xD7) then scan (i + 2)
          else if m = 0xD9 || m = 0xDA then None
          else if i + 3 >= n then None
          else
            let seg = be16 head (i + 2) in
            if m = 0xC0 || m = 0xC1 || m = 0xC2 || m = 0xC3 || m = 0xC5
               || m = 0xC6 || m = 0xC7 || m = 0xC9 || m = 0xCA || m = 0xCB
               || m = 0xCD || m = 0xCE || m = 0xCF then
              if i + 8 >= n then None
              else
                let h = be16 head (i + 5) and w = be16 head (i + 7) in
                if h > 0 then Some (float_of_int w /. float_of_int h) else None
            else scan (i + 2 + seg)
      in
      scan 2
    else None
  with _ -> None

(* width/height ratio of an image asset: svg (header) or png/jpeg/gif *)
let svg_aspect (path : string) : float option =
  match raster_aspect path with
  | Some _ as a -> a
  | None ->
  try
    let ic = open_in_bin path in
    let head = really_input_string ic 2048 in
    close_in ic;
    let attr name =
      match find_sub head (name ^ "=\"") with
      | None -> None
      | Some i ->
        let start = i + String.length name + 2 in
        let rest = String.sub head start (String.length head - start) in
        (match String.index_opt rest '"' with
        | None -> None
        | Some j -> Some (String.sub rest 0 j))
    in
    let number i s =
      match String.split_on_char ' ' s with
      | toks when List.length toks > i -> (
        match float_of_string_opt (List.nth toks i) with Some v -> Some v | None -> None)
      | _ -> None
    in
    (match attr "viewBox" with
    | Some vb -> (
      match (number 2 vb, number 3 vb) with
      | Some w, Some h when h > 0. -> Some (w /. h)
      | _ -> None)
    | None -> (
      match (attr "width", attr "height") with
      | Some w, Some h -> (
        match (float_of_string_opt w, float_of_string_opt h) with
        | Some w, Some h when h > 0. -> Some (w /. h)
        | _ -> None)
      | _ -> None))
  with _ -> None

let intersect (ax, ay, aw, ah) (bx, by, bw, bh) =
  let x0 = max ax bx and y0 = max ay by in
  let x1 = min (ax +. aw) (bx +. bw) and y1 = min (ay +. ah) (by +. bh) in
  if x1 <= x0 || y1 <= y0 then 0. else (x1 -. x0) *. (y1 -. y0)

let describe (e : el) : string =
  let pos =
    match e.at with
    | Some (x, y) -> sprintf " at (%.0f,%.0f)" x y
    | None -> ""
  in
  let id =
    match e.key with
    | Some k -> sprintf " %S" k
    | None -> (
      match e.id with Some i -> sprintf " %S" i | None -> "")
  in
  let content =
    match e.kind with
    | H1 s | H2 s | Sub s | Txt s | Quote s -> Metrics.snippet 24 s
    | Code { src; _ } -> Metrics.snippet 24 src
    | Image { src; _ } | Video { src; _ } -> src
    | Bullets { items; _ } -> sprintf "%d items" (List.length items)
    | Bullets_rich { items; _ } -> sprintf "%d items" (List.length items)
    | _ -> ""
  in
  sprintf "%s%s%s %s" (Metrics.kind_name e.kind) id pos content

(* ------------------------------------------------------------------ *)

type severity = [ `Error | `Warning ]

type t = { slide : int; severity : severity; message : string }

let deck ~assets (d : Repr.deck) : t list =
  let diags = ref [] in
  let add slide severity msg = diags := { slide; severity; message = msg } :: !diags in
  let err slide msg = add slide `Error msg in
  let warn slide msg = add slide `Warning msg in
  let canvas_w, canvas_h = Theme.canvas in
  let nslides = List.length d.slides in
  if nslides = 0 then err 0 "deck has no slides";
  (* magic-move keys: only consecutive slides morph *)
  let rec slide_keys acc (e : el) =
    let acc = match e.key with Some k -> k :: acc | None -> acc in
    match e.kind with
    | Col { els; _ } | Row { els; _ } | Stack els -> List.fold_left slide_keys acc els
    | _ -> acc
  in
  let keys =
    Array.of_list (List.map (fun s -> List.rev (List.fold_left slide_keys [] s.els)) d.slides)
  in
  
(* "shine-label:eq:eq:main" -> Some ("eq", "eq:main"); labels may contain ':' *)
let parse_label_id (id : string) : (string * string) option =
  let prefix = "shine-label:" in
  let n = String.length prefix in
  if String.length id <= n || String.sub id 0 n <> prefix then None
  else
    let rest = String.sub id n (String.length id - n) in
    match String.index_opt rest ':' with
    | Some i -> Some (String.sub rest 0 i, String.sub rest (i + 1) (String.length rest - i - 1))
    | None -> None
  in

(* labels: declared via component [~label]s; duplicates and unresolved
     [`Ref]s are both authoring bugs *)
  let declared : (string, int) Hashtbl.t = Hashtbl.create 16 in
  let rec label_walk slide (e : el) =
    (match Option.bind e.id parse_label_id with
    | Some (_kind, k) ->
      if Hashtbl.mem declared k then
        warn slide (sprintf "label %S is declared more than once" k)
      else Hashtbl.replace declared k slide
    | _ -> ());
    match e.kind with
    | Col { els; _ } | Row { els; _ } | Stack els -> List.iter (label_walk slide) els
    | _ -> ()
  in
  List.iteri (fun i s -> List.iter (label_walk (i + 1)) s.els) d.slides;
  let rec ref_walk slide (e : el) =
    let check runs = List.iter (function
      | `Ref k when not (Hashtbl.mem declared k) ->
        warn slide (sprintf "unresolved reference %S" k)
      | _ -> ()) runs
    in
    (match e.kind with
    | Rich runs -> check runs
    | Bullets_rich { items; _ } -> List.iter check items
    | _ -> ());
    match e.kind with
    | Col { els; _ } | Row { els; _ } | Stack els -> List.iter (ref_walk slide) els
    | _ -> ()
  in
  List.iteri (fun i s -> List.iter (ref_walk (i + 1)) s.els) d.slides;
  Array.iteri
    (fun i ks ->
      List.iter
        (fun k ->
          let prev = i > 0 && List.mem k keys.(i - 1) in
          let next = (i + 1 < nslides) && List.mem k keys.(i + 1) in
          if not (prev || next) then
            warn (i + 1)
              (sprintf "key %S never morphs: no same key on the neighbouring slides" k))
        ks)
    keys;
  (* M9: live channels — panes and widgets must address registered
     channels; a registered channel no pane shows is invisible *)
  let registered_ids = List.map Live.id (Live.registered ()) in
  let pane_ids : string list ref = ref [] in
  List.iteri
    (fun i s ->
      let n = i + 1 in
      let aspect src = svg_aspect (Filename.concat assets src) in
      let slide_widgets : (string * string) list ref = ref [] in
      let check_asset what src =
        if not (Sys.file_exists (Filename.concat assets src)) then
          err n (sprintf "missing asset %S (%s)" src what)
      in
      let w, els = Steps.resolve_els { cur = 1; max = 1 } s.els in
      if s.els = [] && s.title = None && s.sub = None then warn n "slide is empty";
      (match s.bg with
      | Some (Bg_image { src; _ }) -> check_asset "background" src
      | _ -> ());
      (* text is contrast-checked against these; image backgrounds are
         unknowable, so not checked at all *)
      let text_bgs =
        match s.bg with
        | Some (Bg_solid c) -> [ cs c ]
        | Some (Bg_gradient { a; b; _ }) -> [ cs a; cs b ]
        | Some _ -> []
        | None -> [ cs Theme.bg ]
      in
      let low_contrast what color =
        match text_bgs with
        | [] -> ()
        | bgs -> (
          let ratios = List.filter_map (fun bg -> contrast (cs color) bg) bgs in
          match ratios with
          | [] -> ()
          | _ when List.exists (fun r -> r >= 2.5) ratios -> ()
          | r :: _ ->
            warn n
              (sprintf "low contrast %.1f:1 — %s (%s on %s)" r what (cs color)
                 (String.concat " or " text_bgs)))
      in
      (* occupied steps and never-visible fragments *)
      let occupied = Hashtbl.create 8 in
      let rec steps_of (e : el) =
        (match e.vis with
        | { from = `At k; until = Some u } when u < k ->
          warn n (sprintf "fragment from step %d until %d is never visible" k u)
        | { from = `At k; until } -> (
          Hashtbl.replace occupied k ();
          (match until with
          | Some u -> Hashtbl.replace occupied (u + 1) ()
          | None -> ()))
        | _ -> ());
        (match e.kind with
        | Bullets { item_steps = Some ks; _ } ->
          List.iter (fun k -> Hashtbl.replace occupied k ()) ks
        | Bullets_rich { item_steps = Some ks; _ } ->
          List.iter (fun k -> Hashtbl.replace occupied k ()) ks
        | Col { els; _ } | Row { els; _ } | Stack els -> List.iter steps_of els
        | _ -> ())
      in
      List.iter steps_of els;
      if w.max > 1 then (
        let sparse =
          List.filter
            (fun k -> not (Hashtbl.mem occupied k))
            (List.init (w.max - 1) (fun j -> j + 2))
        in
        match sparse with
        | [] -> ()
        | ks when List.length ks > 6 ->
          warn n
            (sprintf "presses %s, … change nothing (slide has %d steps)"
               (String.concat "," (List.map string_of_int (List.filter (fun k -> k <= 8) ks)))
               w.max)
        | ks ->
          warn n
            (sprintf "press(es) %s change nothing (slide has %d steps)"
               (String.concat "," (List.map string_of_int ks))
               w.max));
      (* geometry: the flow stack, and absolute boxes *)
      let vis_range (v : vis) =
        let lo = match v.from with `At k -> k | _ -> 1 in
        let hi = Option.value v.until ~default:max_int in
        (lo, hi)
      in
      let steps_overlap (a0, a1) (b0, b1) = max a0 b0 <= min a1 b1 in
      let all_steps = (1, max_int) in
      let abs_boxes = ref [] in
      let flow_boxes = ref [] in
      let flow_y = ref Theme.pad in
      (match s.title with
      | Some t ->
        let h = Theme.h1_size *. 1.45 in
        flow_boxes :=
          ( ( Theme.pad, !flow_y
            , Metrics.text_width ~mono:false ~size:Theme.h1_size t
            , h )
          , all_steps
          , "title" )
          :: !flow_boxes;
        flow_y := !flow_y +. h +. Theme.flow_gap
      | None -> ());
      (match s.sub with
      | Some t ->
        let h = Theme.sub_size *. 1.45 in
        flow_boxes :=
          ( ( Theme.pad, !flow_y
            , Metrics.text_width ~mono:false ~size:Theme.sub_size t
            , h )
          , all_steps
          , "subtitle" )
          :: !flow_boxes;
        flow_y := !flow_y +. h +. Theme.flow_gap
      | None -> ());
      let rec walk ?(nested = false) (e : el) =
        (match e.kind with
        | Image { src; _ } -> check_asset "image" src
        | Video { src; poster = Some p; _ } ->
          check_asset "video" src;
          check_asset "poster" p
        | Video { src; _ } -> check_asset "video" src
        | _ -> ());
        (match e.kind with
        | Video { autoplay = Some true; muted; _ } when muted <> Some true ->
          warn n "video autoplays unmuted — browsers block it; add ~muted:true"
        | _ -> ());
        (match e.kind with
        | H1 _ | H2 _ | Sub _ | Txt _ | Rich _ | Quote _ | Code _ | Bullets _
        | Bullets_rich _ | Math _ ->
          let _, _, dfl = Metrics.kind_defaults e.kind in
          let color = Option.value e.topt.color ~default:dfl in
          low_contrast (describe e) color
        | _ -> ());
        (match e.kind with
        | Diagram { d; _ } ->
          List.iter
            (function
              | Node { n_name; n_w = Some bw; n_h = Some bh; n_size; n_text; _ } ->
                let size = Option.value n_size ~default:Theme.small_size in
                let txt = Metrics.plain n_text in
                let tw = Metrics.text_width ~mono:false ~size txt +. 48. in
                let th =
                  float_of_int (Metrics.wrap_lines ~mono:false ~size ~max_w:max_float txt)
                  *. size *. 1.35 +. 24.
                in
                if tw > bw || th > bh then
                  warn n
                    (sprintf
                       "diagram node %s: text needs about %.0fx%.0f but the node is %.0fx%.0f"
                       (match n_name with Some k -> k | None -> "<unnamed>")
                       tw th bw bh)
              | _ -> ())
            d.els
        | _ -> ());
        (* geometry is counted only at top level: nested children sit
           inside their parent's composite box *)
        if not nested then begin
          let ew, eh = Metrics.el_size ~aspect ~diagram_size:Svg.extent e in
          let vr = vis_range e.vis in
          match e.at with
          | Some (x, y) ->
            let x0, y0 = Metrics.box_topleft ~w:ew ~h:eh e.anchor (x, y) in
            if x0 < 0. || y0 < 0. || x0 +. ew > canvas_w || y0 +. eh > canvas_h then
              warn n
                (sprintf "%s extends beyond the canvas: box is (%.0f,%.0f) %.0fx%.0f"
                   (describe e) x0 y0 ew eh);
            abs_boxes := ((x0, y0, ew, eh), vr, describe e) :: !abs_boxes
          | None ->
            if ew > 0. || eh > 0. then
              flow_boxes :=
                ((Theme.pad, !flow_y, ew, eh), vr, describe e) :: !flow_boxes;
            flow_y := !flow_y +. eh +. Theme.flow_gap
        end;
        (match e.kind with
        | Col { els; _ } | Row { els; _ } | Stack els ->
          List.iter (walk ~nested:true) els
        | _ -> ());
        (* M9: live channels *)
        (match e.kind with
        | Live_pane { ch; _ } ->
          pane_ids := ch.lch_id :: !pane_ids;
          if not (List.mem ch.lch_id registered_ids) then
            err n
              (sprintf
                 "live pane: channel %S is not registered — construct it with Live.channel"
                 ch.lch_id)
          else begin
            if String.length ch.lch_baked = 0 then
              err n (sprintf "live pane: channel %S baked an empty frame" ch.lch_id)
            else if String.length ch.lch_baked > 2_000_000 then
              warn n
                (sprintf
                   "live pane: baked frame of %S is %.1f MB inline — render a leaner initial view"
                   ch.lch_id
                   (float_of_int (String.length ch.lch_baked) /. 1e6));
            if e.key <> None then
              warn n "live panes do not participate in magic-move (FLIP)"
          end
        | Widget { ch; wid; _ } ->
          if not (List.mem ch.lch_id registered_ids) then
            err n
              (sprintf
                 "widget: channel %S is not registered — construct it with Live.channel"
                 ch.lch_id)
          else if List.mem (ch.lch_id, wid) !slide_widgets then
            warn n
              (sprintf "widget id %S repeats on channel %S — inputs collide" wid ch.lch_id)
          else slide_widgets := (ch.lch_id, wid) :: !slide_widgets
        | _ -> ())
      in
      List.iter walk els;
      if !flow_y +. Theme.pad > canvas_h then
        warn n
          (sprintf "flow content is about %.0fpx tall; the slide is %.0fpx"
             (!flow_y +. Theme.pad) canvas_h);
      (* overlaps: absolute-absolute, and absolute covering flow *)
      let overlaps = ref 0 in
      let abs = List.rev !abs_boxes in
      let flow = List.rev !flow_boxes in
      List.iteri
        (fun i (ba, va, da) ->
          List.iteri
            (fun j (bb, vb, db) ->
              let a = intersect ba bb in
              if a > 1000. && j > i && steps_overlap va vb && !overlaps < 4 then (
                overlaps := !overlaps + 1;
                warn n (sprintf "%s overlaps %s" da db)))
            abs)
        abs;
      List.iter
        (fun (ba, va, da) ->
          List.iter
            (fun (bb, vb, db) ->
              let a = intersect ba bb in
              if a > 1000. && steps_overlap va vb && !overlaps < 4 then (
                overlaps := !overlaps + 1;
                warn n (sprintf "%s (absolute) covers %s (flowed)" da db)))
            flow)
        abs)
    d.slides;
  (* a registered channel no pane ever shows is invisible interaction *)
  List.iter
    (fun cid ->
      if not (List.mem cid !pane_ids) then
        warn 0 (sprintf "live channel %S is registered but no pane shows it" cid))
    registered_ids;
  List.rev !diags
