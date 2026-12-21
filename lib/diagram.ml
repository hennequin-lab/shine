open Repr

type t = Repr.diagram
type el = Repr.del
type text = Repr.dtext
type endpoint = Repr.endpoint
type pt = Repr.pt
type anchor = Repr.anchor
type arrowhead = Repr.arrowhead
type shape = Repr.shape

let txt s = T_plain s
let rich runs = T_rich runs

let xy x y = Pt (x, y)
let port name a = Port (name, a)
let shift dx dy ep = Shift (dx, dy, ep)

let node ?name ?(at = (0., 0.)) ?(anchor = `Center) ?w ?h ?r
    ?(shape = `Box) ?fill ?stroke ?stroke_w ?rounded ?opacity ?size ?color
    ?font text =
  Node
    { n_name = name
    ; n_at = at
    ; n_anchor = anchor
    ; n_w = w
    ; n_h = h
    ; n_r = r
    ; n_shape = shape
    ; n_fill = fill
    ; n_stroke = stroke
    ; n_stroke_w = stroke_w
    ; n_rounded = rounded
    ; n_opacity = opacity
    ; n_size = size
    ; n_color = color
    ; n_font = font
    ; n_text = text
    }

let edge ?head ?tail ?curve ?label ?label_at ?label_dy ?color ?width ?dashed
    ?opacity a b =
  Edge
    { e_head = head
    ; e_tail = tail
    ; e_curve = curve
    ; e_label = label
    ; e_label_at = label_at
    ; e_label_dy = label_dy
    ; e_color = color
    ; e_width = width
    ; e_dashed = dashed
    ; e_opacity = opacity
    ; e_a = a
    ; e_b = b
    }

let line ?head ?color ?width ?dashed ?opacity a b =
  Line
    { l_head = head
    ; l_color = color
    ; l_width = width
    ; l_dashed = dashed
    ; l_opacity = opacity
    ; l_a = a
    ; l_b = b
    }

let rect ?fill ?stroke ?stroke_w ?rounded ?opacity at w h =
  Rect
    { r_fill = fill
    ; r_stroke = stroke
    ; r_stroke_w = stroke_w
    ; r_rounded = rounded
    ; r_opacity = opacity
    ; r_at = at
    ; r_w = w
    ; r_h = h
    }

let ellipse ?fill ?stroke ?stroke_w ?opacity at rx ry =
  Ellipse
    { e_fill = fill
    ; e_stroke = stroke
    ; e_stroke_w = stroke_w
    ; e_opacity = opacity
    ; e_at = at
    ; e_rx = rx
    ; e_ry = ry
    }

let polyline ?fill ?stroke ?width ?dashed ?closed ?head pts =
  Polyline
    { p_fill = fill
    ; p_stroke = stroke
    ; p_width = width
    ; p_dashed = dashed
    ; p_closed = closed
    ; p_head = head
    ; p_pts = pts
    }

let label ?size ?color ?font ?align ?angle ~at text =
  Label
    { b_size = size
    ; b_color = color
    ; b_font = font
    ; b_align = align
    ; b_angle = angle
    ; b_at = at
    ; b_text = text
    }

let grid ?step ?color ?width a b =
  Grid { g_step = step; g_color = color; g_width = width; g_a = a; g_b = b }

let draw ?w ?h els =
  let names =
    List.fold_left
      (fun acc -> function
        | Node { n_name = Some n; _ } -> n :: acc
        | _ -> acc)
      [] els
  in
  let check ep =
    match ep with
    | Port (n, _) ->
      if not (List.mem n names) then
        invalid_arg
          (Printf.sprintf "Shine.Diagram.draw: port %S names no node" n)
    | _ -> ()
  in
  List.iter
    (function
      | Edge { e_a; e_b; _ } ->
        check e_a;
        check e_b
      | _ -> ())
    els;
  { dw = w; dh = h; els }

let size d = Svg.extent d
