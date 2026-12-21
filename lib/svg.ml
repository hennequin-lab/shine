(** {!Diagram} to inline SVG.  See {!Svg}. *)

open Tw_html
open Repr

let sprintf = Printf.sprintf
let coord v = sprintf "%.1f" v

let cs (c : Theme.color) : string = (c :> string)
let fnt (f : Theme.font) : string = (f :> string)

(* ------------------------------------------------------------------ *)
(* Geometry                                                            *)

let default_text_size = Theme.small_size
let margin = 16.

(* text extent via shared metrics, plus node padding *)
let text_estimate ?(size = default_text_size) (t : dtext) : float * float =
  let s = Metrics.plain t in
  let w = Metrics.text_width ~mono:false ~size s in
  let n = Metrics.wrap_lines ~mono:false ~size ~max_w:max_float s in
  (w +. 48., float_of_int n *. size *. 1.35 +. 24.)

type nodegeo =
  { name : string option
  ; shape : shape
  ; fill : Theme.color option
  ; stroke : Theme.color option
  ; stroke_w : float option
  ; rounded : float option
  ; opacity : float option
  ; tsize : float option
  ; tcolor : Theme.color option
  ; tfont : Theme.font option
  ; text : dtext
  ; x : float
  ; y : float
  ; w : float
  ; h : float
  }

let node_geo = function
  | Node
      { n_name; n_at; n_anchor; n_w; n_h; n_r; n_shape; n_fill; n_stroke
      ; n_stroke_w; n_rounded; n_opacity; n_size; n_color; n_font; n_text } ->
    let est = text_estimate ?size:n_size n_text in
    let w, h =
      match n_shape with
      | `Circle ->
        let r = Option.value n_r ~default:((fst est +. snd est) /. 3. +. 10.) in
        (2. *. r, 2. *. r)
      | `Ellipse ->
        ( Option.value n_w ~default:(fst est +. 24.)
        , Option.value n_h ~default:(snd est +. 16.) )
      | `Box | `Rounded | `Diamond ->
        (Option.value n_w ~default:(fst est), Option.value n_h ~default:(snd est))
    in
    let ax, ay = n_at in
    let x, y =
      match n_anchor with
      | `Center -> (ax -. w /. 2., ay -. h /. 2.)
      | `NW -> (ax, ay)
      | `N -> (ax -. w /. 2., ay)
      | `NE -> (ax -. w, ay)
      | `W -> (ax, ay -. h /. 2.)
      | `E -> (ax -. w, ay -. h /. 2.)
      | `SW -> (ax, ay -. h)
      | `S -> (ax -. w /. 2., ay -. h)
      | `SE -> (ax -. w, ay -. h)
    in
    Some
      { name = n_name; shape = n_shape; fill = n_fill; stroke = n_stroke
      ; stroke_w = n_stroke_w; rounded = n_rounded; opacity = n_opacity
      ; tsize = n_size; tcolor = n_color; tfont = n_font; text = n_text
      ; x; y; w; h }
  | _ -> None

let geo_center g = (g.x +. g.w /. 2., g.y +. g.h /. 2.)

let geo_anchor (g : nodegeo) (a : anchor) : pt =
  match a with
  | `Center -> geo_center g
  | `NW -> (g.x, g.y)
  | `N -> (g.x +. g.w /. 2., g.y)
  | `NE -> (g.x +. g.w, g.y)
  | `W -> (g.x, g.y +. g.h /. 2.)
  | `E -> (g.x +. g.w, g.y +. g.h /. 2.)
  | `SW -> (g.x, g.y +. g.h)
  | `S -> (g.x +. g.w /. 2., g.y +. g.h)
  | `SE -> (g.x +. g.w, g.y +. g.h)

(* where the ray [center + t·d] leaves the shape *)
let exit_t (g : nodegeo) (dx, dy) =
  if dx = 0. && dy = 0. then 0.
  else
    match g.shape with
    | `Circle | `Ellipse ->
      let a = g.w /. 2. and b = g.h /. 2. in
      1. /. sqrt (((dx /. a) ** 2.) +. ((dy /. b) ** 2.))
    | `Diamond ->
      1. /. ((abs_float dx /. (g.w /. 2.)) +. (abs_float dy /. (g.h /. 2.)))
    | `Box | `Rounded ->
      let tx = if dx = 0. then max_float else (g.w /. 2.) /. abs_float dx in
      let ty = if dy = 0. then max_float else (g.h /. 2.) /. abs_float dy in
      min tx ty

let find_node (nodes : nodegeo list) (name : string) : nodegeo option =
  List.find_opt (fun g -> g.name = Some name) nodes

(* the raw point of an endpoint, before trimming *)
let rec raw_ep nodes (ep : endpoint) : pt =
  match ep with
  | Pt p -> p
  | Shift (dx, dy, inner) ->
    let x, y = raw_ep nodes inner in
    (x +. dx, y +. dy)
  | Port (name, a) -> (
    match find_node nodes name with
    | Some g -> geo_anchor g a
    | None -> (0., 0.))

(* the drawn point of an endpoint: ports are trimmed to the node boundary
   along the direction of travel *)
let rec resolve_ep nodes ~(other : pt) (ep : endpoint) : pt =
  match ep with
  | Pt p -> p
  | Shift (dx, dy, inner) ->
    let x, y = resolve_ep nodes ~other inner in
    (x +. dx, y +. dy)
  | Port (name, a) -> (
    match find_node nodes name with
    | None -> (0., 0.)
    | Some g ->
      let cx, cy = geo_center g in
      let ox, oy = other in
      let dx, dy = (ox -. cx, oy -. cy) in
      if dx = 0. && dy = 0. then geo_anchor g a
      else
        let len = sqrt ((dx *. dx) +. (dy *. dy)) in
        let gap = 3. +. (Option.value g.stroke_w ~default:2.) /. 2. in
        let t = exit_t g (dx, dy) +. gap /. len in
        (cx +. t *. dx, cy +. t *. dy))

let quad_ctrl (a : pt) (b : pt) (curve : float) : pt =
  let ax, ay = a and bx, by = b in
  let dx, dy = (bx -. ax, by -. ay) in
  let mx, my = ((ax +. bx) /. 2., (ay +. by) /. 2.) in
  (mx -. (curve *. dy) /. 2., my +. (curve *. dx) /. 2.)

let quad_pt (a : pt) (c : pt) (b : pt) (t : float) : pt =
  let u = 1. -. t in
  let ax, ay = a and cx, cy = c and bx, by = b in
  ( (u *. u *. ax) +. ((2. *. u *. t) *. cx) +. (t *. t *. bx)
  , (u *. u *. ay) +. ((2. *. u *. t) *. cy) +. (t *. t *. by) )

(* ------------------------------------------------------------------ *)
(* Arrowheads (color follows the edge via context-stroke)              *)

let marker_id : arrowhead -> string = function
  | `Arrow -> "shine-arrow"
  | `Open -> "shine-open"
  | `Dot -> "shine-dot"
  | `Diamond -> "shine-diamond"
  | `None -> "shine-none"

let marker_defs : t list =
  let mk id refx w body =
    el "marker"
      ~at:
        [ At.id id
        ; At.v "viewBox" "0 0 10 10"
        ; At.v "refX" refx
        ; At.v "refY" "5"
        ; At.v "markerWidth" w
        ; At.v "markerHeight" w
        ; At.v "orient" "auto-start-reverse" ]
      body
  in
  [ mk "shine-arrow" "9" "6.5"
      [ path ~at:[ At.v "d" "M 0 0 L 10 5 L 0 10 z"; At.fill "context-stroke" ] [] ]
  ; mk "shine-open" "9.5" "7"
      [ path
          ~at:
            [ At.v "d" "M 0 0 L 10 5 L 0 10"; At.fill "none"
            ; At.v "stroke" "context-stroke"; At.v "stroke-width" "1.6" ]
          [] ]
  ; mk "shine-dot" "8.5" "5.5"
      [ circle
          ~at:[ At.v "cx" "5.5"; At.v "cy" "5"; At.v "r" "3.2"; At.fill "context-stroke" ]
          [] ]
  ; mk "shine-diamond" "9.5" "6.5"
      [ path
          ~at:[ At.v "d" "M 0 5 L 5 0.5 L 10 5 L 5 9.5 z"; At.fill "context-stroke" ]
          [] ]
  ]

(* ------------------------------------------------------------------ *)
(* Pieces                                                              *)

let fill_attrs fill =
  match fill with Some c -> [ At.fill (cs c) ] | None -> [ At.fill "none" ]

let stroke_attrs stroke stroke_w =
  match stroke with
  | Some c ->
    [ At.stroke (cs c)
    ; At.v "stroke-width" (sprintf "%.1f" (Option.value stroke_w ~default:2.)) ]
  | None -> []

let opacity_attrs = function
  | Some o -> [ At.v "opacity" (sprintf "%.2g" o) ]
  | None -> []

let text_font_attrs ?(size = default_text_size) ?(color = Theme.fg)
    ?(font = Theme.sans) () =
  [ At.v "font-size" (sprintf "%.0f" size)
  ; At.fill (cs color)
  ; At.v "font-family" (fnt font) ]

let node_text (g : nodegeo) : t =
  let size = Option.value g.tsize ~default:default_text_size in
  match g.text with
  | T_plain s ->
    let cx, cy = geo_center g in
    let lines = String.split_on_char '\n' s in
    let n = List.length lines in
    let lh = size *. 1.35 in
    let y0 = cy -. ((float_of_int n -. 1.) /. 2.) *. lh in
    let spans =
      List.mapi
        (fun i l ->
          tspan
            ~at:
              [ At.v "x" (coord cx)
              ; At.v "y" (coord (y0 +. float_of_int i *. lh)) ]
            [ txt l ])
        lines
    in
    text
      ~at:
        ([ At.v "text-anchor" "middle"; At.v "dominant-baseline" "central" ]
        @ text_font_attrs
             ~size
             ~color:(Option.value g.tcolor ~default:Theme.fg)
             ~font:(Option.value g.tfont ~default:Theme.sans)
             ())
      spans
  | T_rich runs ->
    (* HTML runs (KaTeX for [`Math]) inside a foreignObject *)
    let cx, cy = geo_center g in
    let fo_w = max 1. (g.w -. 8.) in
    let fo_h = max 1. (g.h -. 8.) in
    let color = cs (Option.value g.tcolor ~default:Theme.fg) in
    let font = fnt (Option.value g.tfont ~default:Theme.sans) in
    el "foreignObject"
      ~at:
        [ At.v "x" (coord (cx -. fo_w /. 2.))
        ; At.v "y" (coord (cy -. fo_h /. 2.))
        ; At.v "width" (coord fo_w)
        ; At.v "height" (coord fo_h) ]
      [
        div
          ~at:
            [ At.style
                (sprintf
                   "width:100%%;height:100%%;display:flex;align-items:center;justify-content:center;text-align:center;font-size:%.0fpx;font-family:%s;color:%s;"
                   size font color) ]
          (Markup.runs_html runs);
      ]

let diamond_path g =
  let cx, cy = geo_center g in
  sprintf "M %.1f %.1f L %.1f %.1f L %.1f %.1f L %.1f %.1f z" cx g.y
    (g.x +. g.w) cy cx (g.y +. g.h) g.x cy

let node_svg (g : nodegeo) : t list =
  let base =
    fill_attrs g.fill @ stroke_attrs g.stroke g.stroke_w @ opacity_attrs g.opacity
  in
  let shape =
    match g.shape with
    | `Circle ->
      let cx, cy = geo_center g in
      circle
        ~at:
          (base
          @ [ At.v "cx" (coord cx); At.v "cy" (coord cy)
            ; At.v "r" (coord (g.w /. 2.)) ])
        []
    | `Ellipse ->
      let cx, cy = geo_center g in
      el "ellipse"
        ~at:
          (base
          @ [ At.v "cx" (coord cx); At.v "cy" (coord cy)
            ; At.v "rx" (coord (g.w /. 2.)); At.v "ry" (coord (g.h /. 2.)) ])
        []
    | `Diamond -> path ~at:(base @ [ At.v "d" (diamond_path g) ]) []
    | `Box ->
      rect
        ~at:
          (base
          @ [ At.v "x" (coord g.x); At.v "y" (coord g.y)
            ; At.v "width" (coord g.w); At.v "height" (coord g.h) ])
        []
    | `Rounded ->
      rect
        ~at:
          (base
          @ [ At.v "x" (coord g.x); At.v "y" (coord g.y)
            ; At.v "width" (coord g.w); At.v "height" (coord g.h)
            ; At.v "rx" (coord (Option.value g.rounded ~default:10.)) ])
        []
  in
  [ shape; node_text g ]

let edge_label_svg (a : pt) (c : pt) (b : pt) s label_at label_dy =
  let t = Option.value label_at ~default:0.5 in
  let px, py = quad_pt a c b t in
  let dy = Option.value label_dy ~default:(-12.) in
  let tx =
    (2. *. (1. -. t) *. (fst c -. fst a)) +. ((2. *. t) *. (fst b -. fst c))
  in
  let ty =
    (2. *. (1. -. t) *. (snd c -. snd a)) +. ((2. *. t) *. (snd b -. snd c))
  in
  let len = sqrt ((tx *. tx) +. (ty *. ty)) in
  let ox, oy = if len = 0. then (0., -1.) else (-. ty /. len, tx /. len) in
  text
    ~at:
      ([ At.v "x" (coord (px +. (ox *. dy)))
       ; At.v "y" (coord (py +. (oy *. dy)))
       ; At.v "text-anchor" "middle"
       ; At.v "dominant-baseline" "central"
       ; At.v "font-size" (sprintf "%.0f" (default_text_size -. 4.))
       ; At.fill (cs Theme.fg)
       ; At.stroke (cs Theme.bg)
       ; At.v "stroke-width" "5"
       ; At.v "paint-order" "stroke"
       ])
    [ txt s ]

let el_svg (nodes : nodegeo list) (e : del) : t list =
  match e with
  | Node _ -> (
    match node_geo e with Some g -> node_svg g | None -> [])
  | Edge
      { e_head; e_tail; e_curve; e_label; e_label_at; e_label_dy; e_color
      ; e_width; e_dashed; e_opacity; e_a; e_b } ->
    let ra = raw_ep nodes e_a and rb = raw_ep nodes e_b in
    let a = resolve_ep nodes ~other:rb e_a in
    let b = resolve_ep nodes ~other:ra e_b in
    let curve = Option.value e_curve ~default:0. in
    let c = quad_ctrl a b curve in
    let d =
      if curve = 0. then
        sprintf "M %.1f %.1f L %.1f %.1f" (fst a) (snd a) (fst b) (snd b)
      else
        sprintf "M %.1f %.1f Q %.1f %.1f %.1f %.1f" (fst a) (snd a) (fst c)
          (snd c) (fst b) (snd b)
    in
    let at =
      [ At.fill "none"
      ; At.stroke (cs (Option.value e_color ~default:Theme.edge))
      ; At.v "stroke-width" (sprintf "%.1f" (Option.value e_width ~default:2.5))
      ; At.v "stroke-linecap" "round" ]
      @ (if Option.value e_dashed ~default:false then
           [ At.v "stroke-dasharray" "8 6" ]
         else [])
      @ opacity_attrs e_opacity
      @ (match Option.value e_head ~default:`Arrow with
         | `None -> []
         | h -> [ At.v "marker-end" ("url(#" ^ marker_id h ^ ")") ])
      @ (match Option.value e_tail ~default:`None with
         | `None -> []
         | h -> [ At.v "marker-start" ("url(#" ^ marker_id h ^ ")") ])
    in
    path ~at:(At.v "d" d :: at) []
    :: (match e_label with
       | None -> []
       | Some s -> [ edge_label_svg a c b s e_label_at e_label_dy ])
  | Line { l_head; l_color; l_width; l_dashed; l_opacity; l_a; l_b } ->
    let at =
      [ At.x1 (coord (fst l_a)); At.y1 (coord (snd l_a))
      ; At.x2 (coord (fst l_b)); At.y2 (coord (snd l_b))
      ; At.stroke (cs (Option.value l_color ~default:Theme.edge))
      ; At.v "stroke-width" (sprintf "%.1f" (Option.value l_width ~default:2.5))
      ; At.v "stroke-linecap" "round" ]
      @ (if Option.value l_dashed ~default:false then
           [ At.v "stroke-dasharray" "8 6" ]
         else [])
      @ opacity_attrs l_opacity
      @ (match l_head with
        | Some (`None | `Dot | `Arrow | `Open | `Diamond as h) when h <> `None ->
          [ At.v "marker-end" ("url(#" ^ marker_id h ^ ")") ]
        | _ -> [])
    in
    [ line ~at [] ]
  | Rect { r_fill; r_stroke; r_stroke_w; r_rounded; r_opacity; r_at; r_w; r_h } ->
    let at =
      fill_attrs r_fill @ stroke_attrs r_stroke r_stroke_w @ opacity_attrs r_opacity
      @ [ At.v "x" (coord (fst r_at)); At.v "y" (coord (snd r_at))
        ; At.v "width" (coord r_w); At.v "height" (coord r_h) ]
      @ (match r_rounded with
        | Some r -> [ At.v "rx" (coord r) ]
        | None -> [])
    in
    [ rect ~at [] ]
  | Ellipse { e_fill; e_stroke; e_stroke_w; e_opacity; e_at; e_rx; e_ry } ->
    let at =
      fill_attrs e_fill @ stroke_attrs e_stroke e_stroke_w @ opacity_attrs e_opacity
      @ [ At.v "cx" (coord (fst e_at)); At.v "cy" (coord (snd e_at))
        ; At.v "rx" (coord e_rx); At.v "ry" (coord e_ry) ]
    in
    [ el "ellipse" ~at [] ]
  | Polyline { p_fill; p_stroke; p_width; p_dashed; p_closed; p_head; p_pts } ->
    let closed = Option.value p_closed ~default:false in
    let d =
      String.concat " "
        (List.mapi
           (fun i (x, y) -> sprintf "%s %.1f %.1f" (if i = 0 then "M" else "L") x y)
           p_pts)
      ^ if closed && p_pts <> [] then " z" else ""
    in
    let at =
      (match p_fill with Some c when closed -> [ At.fill (cs c) ] | _ -> [ At.fill "none" ])
      @ [ At.v "d" d
        ; At.stroke (cs (Option.value p_stroke ~default:Theme.edge))
        ; At.v "stroke-width" (sprintf "%.1f" (Option.value p_width ~default:2.5))
        ; At.v "stroke-linecap" "round" ]
      @ (if Option.value p_dashed ~default:false then
           [ At.v "stroke-dasharray" "8 6" ]
         else [])
      @ (match p_head with
        | Some (`None | `Dot | `Arrow | `Open | `Diamond as h) when h <> `None ->
          [ At.v "marker-end" ("url(#" ^ marker_id h ^ ")") ]
        | _ -> [])
    in
    [ path ~at [] ]
  | Label { b_size; b_color; b_font; b_align; b_angle; b_at; b_text } ->
    let x, y = b_at in
    let anchor =
      match Option.value b_align ~default:`Left with
      | `Left -> "start"
      | `Center -> "middle"
      | `Right -> "end"
    in
    let lines = String.split_on_char '\n' b_text in
    let lh = (Option.value b_size ~default:default_text_size) *. 1.35 in
    let spans =
      List.mapi
        (fun i l ->
          tspan ~at:[ At.v "x" (coord x); At.v "y" (coord (y +. float_of_int i *. lh)) ]
            [ txt l ])
        lines
    in
    let rot =
      match b_angle with
      | Some a -> [ At.v "transform" (sprintf "rotate(%.1f %.1f %.1f)" a x y) ]
      | None -> []
    in
    [
      text
        ~at:
          ([ At.v "x" (coord x); At.v "y" (coord y)
           ; At.v "text-anchor" anchor; At.v "dominant-baseline" "central" ]
          @ text_font_attrs
               ~size:(Option.value b_size ~default:default_text_size)
               ~color:(Option.value b_color ~default:Theme.fg)
               ~font:(Option.value b_font ~default:Theme.sans)
               ()
          @ rot)
        spans;
    ]
  | Grid { g_step; g_color; g_width; g_a; g_b } ->
    let step = max 1. (Option.value g_step ~default:40.) in
    let x0, y0 = g_a and x1, y1 = g_b in
    let minx, maxx = (min x0 x1, max x0 x1) in
    let miny, maxy = (min y0 y1, max y0 y1) in
    let rec range v vmax acc =
      if v > vmax then List.rev acc else range (v +. step) vmax (v :: acc)
    in
    let xs = range (ceil (minx /. step) *. step) maxx [] in
    let ys = range (ceil (miny /. step) *. step) maxy [] in
    let stroke = cs (Option.value g_color ~default:Theme.grid) in
    let wattr = sprintf "%.1f" (Option.value g_width ~default:1.) in
    let vline x =
      line
        ~at:
          [ At.x1 (coord x); At.y1 (coord miny); At.x2 (coord x)
          ; At.y2 (coord maxy); At.stroke stroke; At.v "stroke-width" wattr ]
        []
    in
    let hline y =
      line
        ~at:
          [ At.x1 (coord minx); At.y1 (coord y); At.x2 (coord maxx)
          ; At.y2 (coord y); At.stroke stroke; At.v "stroke-width" wattr ]
        []
    in
    List.map vline xs @ List.map hline ys

(* ------------------------------------------------------------------ *)
(* Extent                                                              *)

let extent (d : Repr.diagram) : float * float =
  let nodes = List.filter_map node_geo d.els in
  let mx = ref 0. and my = ref 0. in
  let bump (x, y) = mx := max !mx x; my := max !my y in
  List.iter
    (fun (e : del) ->
      match e with
      | Node _ -> (
        match node_geo e with
        | Some g -> bump (g.x +. g.w, g.y +. g.h)
        | None -> ())
      | Edge { e_curve; e_label; e_a; e_b; _ } ->
        let ra = raw_ep nodes e_a and rb = raw_ep nodes e_b in
        bump ra;
        bump rb;
        let curve = Option.value e_curve ~default:0. in
        if curve <> 0. then bump (quad_ctrl ra rb curve);
        (match e_label with
        | Some s -> (
          let px, py = quad_pt ra (quad_ctrl ra rb curve) rb 0.5 in
          let w = (float_of_int (String.length s) *. (default_text_size -. 4.) *. 0.58) /. 2. in
          bump (px +. w, py))
        | None -> ())
      | Line { l_a; l_b; _ } ->
        bump l_a;
        bump l_b
      | Rect { r_at; r_w; r_h; _ } -> bump (fst r_at +. r_w, snd r_at +. r_h)
      | Ellipse { e_at; e_rx; e_ry; _ } ->
        bump (fst e_at +. e_rx, snd e_at +. e_ry)
      | Polyline { p_pts; _ } -> List.iter bump p_pts
      | Label { b_at; b_text; b_align; b_size; _ } ->
        let w, h = text_estimate ?size:b_size (T_plain b_text) in
        (match Option.value b_align ~default:`Left with
        | `Left -> bump (fst b_at +. w, snd b_at +. h)
        | `Center -> bump (fst b_at +. w /. 2., snd b_at +. h)
        | `Right -> bump b_at)
      | Grid { g_a; g_b; _ } ->
        bump (max (fst g_a) (fst g_b), max (snd g_a) (snd g_b)))
    d.els;
  let w = Option.value d.dw ~default:(!mx +. margin) in
  let h = Option.value d.dh ~default:(!my +. margin) in
  (max w 1., max h 1.)

(* ------------------------------------------------------------------ *)

let render ?w (d : Repr.diagram) : t =
  let nodes = List.filter_map node_geo d.els in
  let vw, vh = extent d in
  let tw, th =
    match w with
    | None -> (vw, vh)
    | Some tw ->
      let s = if vw > 0. then tw /. vw else 1. in
      (tw, vh *. s)
  in
  Tw_html.svg
    ~at:
      [ At.v "viewBox" (sprintf "0 0 %.1f %.1f" vw vh)
      ; At.v "width" (coord tw)
      ; At.v "height" (coord th)
      ; At.class' "shine-svg" ]
    (defs marker_defs :: List.concat_map (el_svg nodes) d.els)
