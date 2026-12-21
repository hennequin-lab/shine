open Repr

let sprintf = Printf.sprintf

let gw = 118
let gh = 34

let tag (e : el) : string =
  match e.kind with
  | Table { header; rows } ->
    sprintf "TAB %dx%d%s" (List.length rows)
      (match header with Some _ -> 1 | None -> 0)
      (if header = None then "" else "+h")
  | H1 s -> "H " ^ Metrics.snippet 20 s
  | H2 s -> "H2 " ^ Metrics.snippet 20 s
  | Sub s -> "S " ^ Metrics.snippet 20 s
  | Txt s -> "T " ^ Metrics.snippet 20 s
  | Rich _ -> "R rich"
  | Quote s -> "Q " ^ Metrics.snippet 20 s
  | Code { src; _ } -> "C " ^ Metrics.snippet 20 (String.split_on_char '\n' src |> List.hd)
  | Bullets { items; _ } -> sprintf "B %d items" (List.length items)
  | Bullets_rich { items; _ } -> sprintf "B %d items" (List.length items)
  | Math { src; _ } -> "M " ^ Metrics.snippet 20 src
  | Image { src; _ } -> "I " ^ src
  | Video { src; _ } -> "V " ^ src
  | Diagram _ -> "D diagram"
  | Svg _ -> "V svg"
  | Live_pane { ch; _ } -> "L " ^ ch.lch_id
  | Widget { wid; _ } -> "W " ^ wid
  | Col _ -> "col"
  | Row _ -> "row"
  | Stack _ -> "stack"
  | Gap v -> sprintf "gap %.0f" v
  | Empty | Pause | Steps _ -> ""

let draw boxes : string list =
  let grid = Array.init gh (fun _ -> Bytes.make gw ' ') in
  let sx = float gw /. fst Theme.canvas in
  let sy = float gh /. snd Theme.canvas in
  let set x y c = if x >= 0 && x < gw && y >= 0 && y < gh then Bytes.set grid.(y) x c in
  List.iter
    (fun (x, y, w, h, tag) ->
      let x0 = max 0 (min (gw - 2) (int_of_float (x *. sx))) in
      let y0 = max 0 (min (gh - 2) (int_of_float (y *. sy))) in
      let x1 = max x0 (min (gw - 1) (int_of_float ((x +. w) *. sx))) in
      let y1 = max y0 (min (gh - 1) (int_of_float ((y +. h) *. sy))) in
      for gx = x0 to x1 do
        set gx y0 '-';
        set gx y1 '-'
      done;
      for gy = y0 to y1 do
        set x0 gy '|';
        set x1 gy '|'
      done;
      set x0 y0 '+';
      set x1 y0 '+';
      set x0 y1 '+';
      set x1 y1 '+';
      (* the tag, clipped to fit the box exactly (UTF-8 safe) *)
      if y1 > y0 && String.length tag > 0 then begin
        let w = x1 - x0 - 3 in
        if w > 0 then
          let t = if String.length tag > w then Metrics.snippet (w - 3) tag else tag in
          let t = if String.length t > w then Metrics.snippet (w - 3) t else t in
          String.iteri (fun i c -> set (x0 + 2 + i) (y0 + 1) c) t
      end)
    boxes;
  let border = "+" ^ String.make gw '-' ^ "+" in
  border :: (Array.to_list grid |> List.map (fun r -> "|" ^ Bytes.to_string r ^ "|")) @ [ border ]

let deck (d : Repr.deck) (diags : Audit.t list) : string =
  let aspect _ = None (* boxes do not need exact asset ratios *) in
  let nslides = max 1 (List.length d.slides) in
  let slide_lines i s =
    let n = i + 1 in
    let w, els = Steps.resolve_els { cur = 1; max = 1 } s.els in
    let boxes = ref [] in
    let flow_y = ref Theme.pad in
    let push x y ew eh tag =
      if ew > 0. || eh > 0. then boxes := (x, y, ew, eh, tag) :: !boxes
    in
    (match s.title with
    | Some t ->
      push Theme.pad !flow_y
        (Metrics.text_width ~mono:false ~size:Theme.h1_size t)
        (Theme.h1_size *. 1.45)
        ("T " ^ Metrics.snippet 20 t);
      flow_y := !flow_y +. (Theme.h1_size *. 1.45) +. Theme.flow_gap
    | None -> ());
    (match s.sub with
    | Some t ->
      push Theme.pad !flow_y
        (Metrics.text_width ~mono:false ~size:Theme.sub_size t)
        (Theme.sub_size *. 1.45)
        ("S " ^ Metrics.snippet 20 t);
      flow_y := !flow_y +. (Theme.sub_size *. 1.45) +. Theme.flow_gap
    | None -> ());
    (* nested children are drawn inside their parent's box *)
    let rec push_at ~(x : float) ~(y : float) (e : el) =
      let ew, eh = Metrics.el_size ~aspect ~diagram_size:Svg.extent e in
      push x y ew eh (tag e);
      match e.kind with
      | Col { gap; pad; els } ->
        let g = Option.value gap ~default:8. in
        let p = Option.value pad ~default:0. in
        let cy = ref (y +. p) in
        List.iter
          (fun c ->
            push_at ~x:(x +. p) ~y:!cy c;
            let _, ch = Metrics.el_size ~aspect ~diagram_size:Svg.extent c in
            cy := !cy +. ch +. g)
          els
      | Row { gap; pad; els } ->
        let g = Option.value gap ~default:8. in
        let p = Option.value pad ~default:0. in
        let cx = ref (x +. p) in
        List.iter
          (fun c ->
            push_at ~x:!cx ~y:(y +. p) c;
            let cw, _ = Metrics.el_size ~aspect ~diagram_size:Svg.extent c in
            cx := !cx +. cw +. g)
          els
      | Stack _ -> ()
      | _ -> ()
    in
    List.iter
      (fun e ->
        let ew, eh = Metrics.el_size ~aspect ~diagram_size:Svg.extent e in
        match e.at with
        | Some (x, y) ->
          let x0, y0 = Metrics.box_topleft ~w:ew ~h:eh e.anchor (x, y) in
          push_at ~x:x0 ~y:y0 e
        | None ->
          push_at ~x:Theme.pad ~y:!flow_y e;
          flow_y := !flow_y +. eh +. Theme.flow_gap)
      els;
    let header =
      sprintf "== slide %d/%d %s steps=%d ==" n nslides
        (match s.title with Some t -> sprintf "%S" (Metrics.snippet 24 t) | None -> "")
        w.max
    in
    let warns =
      List.filter_map
        (fun (diag : Audit.t) ->
          if diag.slide = n then
            Some
              (sprintf "  ! [%s] %s"
                 (match diag.severity with `Error -> "error" | `Warning -> "warning")
                 diag.message)
          else None)
        diags
    in
    (header :: draw (List.rev !boxes) @ warns) @ [ "" ]
  in
  let lines =
    List.concat (List.mapi slide_lines d.slides)
    @ ( if List.length d.slides = 0 then [ "== deck is empty =="; "" ] else [] )
  in
  String.concat "\n" lines
