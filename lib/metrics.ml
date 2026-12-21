(** Internal: text metrics and element-size estimates shared by {!Audit},
    {!Preview} and {!Svg}.  All estimates are approximate; mono text is
    exact.  No [.mli] on purpose. *)

open Repr

(* ------------------------------------------------------------------ *)
(* Text widths                                                         *)

(* per-character advance in em, sans/serif approximation *)
let char_w = function
  | 'i' | 'j' | 'l' | 'I' | '!' | '.' | ',' | ';' | ':' | '\'' | '`' | '|'
  | '(' | ')' | ' ' -> 0.30
  | 'f' | 't' | 'r' | '[' | ']' | '{' | '}' | '/' | '\\' | '-' -> 0.38
  | 'm' | 'w' | 'M' | 'W' -> 0.92
  | 'A' .. 'Z' -> 0.66
  | '0' .. '9' -> 0.56
  | _ -> 0.52

let text_width ?(bold = false) ~(mono : bool) ~(size : float) (s : string) : float =
  if mono then 0.6 *. float_of_int (String.length s) *. size
  else
    let w = String.fold_left (fun acc c -> acc +. char_w c) 0. s in
    (if bold then w *. 1.05 else w) *. size

let runs_plain (runs : Markup.run list) : string =
  String.concat ""
    (List.filter_map
       (function
         | `S s | `B s | `I s | `Code s | `Math s | `Cite s | `Ref s
         | `Colored (_, s) -> Some s
         | `Br -> Some " ")
       runs)

let plain (t : dtext) : string =
  match t with T_plain s -> s | T_rich r -> runs_plain r

let runs_width ~(mono : bool) ~(size : float) (runs : Markup.run list) : float =
  List.fold_left
    (fun acc -> function
      | `Code s -> acc +. text_width ~mono:true ~size s
      | `Math s -> acc +. (text_width ~mono ~size s *. 1.3)
      | `Ref _ -> acc +. text_width ~mono ~size "(0)"
      | `Cite t -> acc +. text_width ~mono ~size ("[ " ^ t ^ " ]")
      | `S s | `B s | `I s | `Colored (_, s) -> acc +. text_width ~mono ~size s
      | `Br -> acc)
    0. runs

(* greedy word-wrap line count within [max_w] *)
let wrap_lines ~mono ~size ~max_w (s : string) : int =
  let count l =
    if l = "" then 1
    else
      let words = String.split_on_char ' ' l in
      let rec go cur n = function
        | [] -> n
        | w :: rest ->
          let cand = if cur = "" then w else cur ^ " " ^ w in
          if text_width ~mono ~size cand > max_w && cur <> "" then
            go w (n + 1) rest
          else go cand n rest
      in
      go "" 1 words
  in
  String.split_on_char '\n' s |> List.fold_left (fun acc l -> acc + count l) 0

(* ------------------------------------------------------------------ *)
(* Anchors                                                             *)

let anchor_frac (a : anchor) : float * float =
  match a with
  | `NW -> (0., 0.)
  | `N -> (0.5, 0.)
  | `NE -> (1., 0.)
  | `W -> (0., 0.5)
  | `Center -> (0.5, 0.5)
  | `E -> (1., 0.5)
  | `SW -> (0., 1.)
  | `S -> (0.5, 1.)
  | `SE -> (1., 1.)

let box_topleft ~(w : float) ~(h : float) (anchor : anchor option) (x, y) =
  let fx, fy = anchor_frac (Option.value anchor ~default:`NW) in
  (x -. fx *. w, y -. fy *. h)

(* ------------------------------------------------------------------ *)
(* Element sizes                                                       *)

let kind_defaults : el_kind -> float * Theme.font * Theme.color = function
  | H1 _ -> (Theme.h1_size, Theme.sans, Theme.fg)
  | H2 _ -> (Theme.h2_size, Theme.sans, Theme.fg)
  | Sub _ -> (Theme.sub_size, Theme.sans, Theme.muted)
  | Quote _ -> (Theme.body_size, Theme.serif, Theme.fg)
  | Code _ -> (Theme.code_size, Theme.mono, Theme.fg)
  | Math _ -> (Theme.body_size, Theme.sans, Theme.fg)
  | _ -> (Theme.body_size, Theme.sans, Theme.fg)

let mono_of (font : Theme.font) : bool = font = Theme.mono

let lines_of_text ~mono ~size ~max_w (s : string) : int =
  wrap_lines ~mono ~size ~max_w s

(* estimated content box of an element, in canvas px.
   [aspect src] is the width/height ratio of the asset [src] when known
   (svg headers); [diagram_size] sizes diagrams (Svg.extent). *)
let rec el_size ?(aspect = fun _ -> None)
    ?(diagram_size = fun _ -> (400., 300.)) (e : el) : float * float =
  let size, font, _ = kind_defaults e.kind in
  let size = Option.value e.topt.size ~default:size in
  let mono = mono_of (Option.value e.topt.font ~default:font) in
  let leading = Option.value e.topt.leading ~default:Theme.leading in
  match e.kind with
  | Table { header; rows } ->
    let all = (match header with Some h -> h :: rows | None -> rows) in
    let wcell r =
      List.fold_left (fun acc c -> max acc (text_width ~mono ~size c)) 0. r
    in
    let w = List.fold_left (fun acc r -> max acc (wcell r)) 0. all in
    ( Option.value e.w ~default:(w +. 100.)
    , float_of_int (List.length all) *. size *. 1.5 +. 16. )
  | H1 s | H2 s | Sub s | Txt s | Quote s ->
    let avail = Option.value e.w ~default:max_float in
    let lines = lines_of_text ~mono ~size ~max_w:avail s in
    let w = Option.value e.w ~default:(text_width ~mono ~size s) in
    let extra = match e.kind with Quote _ -> 20. | _ -> 0. in
    (w, (float_of_int lines *. size *. leading) +. extra)
  | Rich runs ->
    let avail = Option.value e.w ~default:max_float in
    let s = runs_plain runs in
    let lines = lines_of_text ~mono ~size ~max_w:avail s in
    ( Option.value e.w ~default:(runs_width ~mono ~size runs)
    , float_of_int lines *. size *. leading )
  | Code { src; _ } ->
    let ls = String.split_on_char '\n' src in
    let wline l = text_width ~mono:true ~size l in
    let w = List.fold_left (fun acc l -> max acc (wline l)) 0. ls in
    ( Option.value e.w ~default:w
    , float_of_int (List.length ls) *. size *. 1.35 +. 28. )
  | Math { src; _ } ->
    (Option.value e.w ~default:(text_width ~mono ~size src *. 1.3), size *. 1.6)
  | Bullets { items; _ } ->
    let w = List.fold_left (fun acc s -> max acc (text_width ~mono ~size s)) 0. items in
    let n = List.length items in
    ( Option.value e.w ~default:w
    , float_of_int n *. size *. 1.25 +. float_of_int (n - 1) *. 0.35 *. size )
  | Bullets_rich { items; _ } ->
    let w =
      List.fold_left (fun acc r -> max acc (runs_width ~mono ~size r)) 0. items
    in
    let n = List.length items in
    ( Option.value e.w ~default:w
    , float_of_int n *. size *. 1.25 +. float_of_int (n - 1) *. 0.35 *. size )
  | Image { src; _ } ->
    let w = Option.value e.w ~default:400. in
    let h =
      match e.h with
      | Some h -> h
      | None -> (
        match aspect src with Some r -> w /. r | None -> w *. 3. /. 4.)
    in
    (w, h)
  | Video { src; _ } ->
    let w = Option.value e.w ~default:400. in
    let h =
      match e.h with
      | Some h -> h
      | None -> (
        match aspect src with Some r -> w /. r | None -> w *. 9. /. 16.)
    in
    (w, h)
  | Diagram { d; _ } ->
    let dw, dh = diagram_size d in
    (Option.value e.w ~default:dw, Option.value e.h ~default:dh)
  | Svg _ | Live_pane _ ->
    (Option.value e.w ~default:400., Option.value e.h ~default:300.)
  | Widget { widget; _ } ->
    let h =
      match widget with
      | W_slider _ -> 56.
      | W_button -> 44.
      | W_toggle _ -> 36.
      | W_pad -> 160.
    in
    (Option.value e.w ~default:280., Option.value e.h ~default:h)
  | Col { gap; pad; els } ->
    let g = Option.value gap ~default:Theme.flow_gap in
    let p = Option.value pad ~default:0. in
    let ws, hs =
      List.split (List.map (fun c -> let w, h = el_size ~aspect ~diagram_size c in (w, h)) els)
    in
    ( Option.value e.w ~default:(List.fold_left max 0. ws +. (2. *. p))
    , Option.value e.h ~default:(List.fold_left ( +. ) 0. hs +. (2. *. p) +. g *. float_of_int (max 0 (List.length hs - 1))) )
  | Row { gap; pad; els } ->
    let g = Option.value gap ~default:Theme.flow_gap in
    let p = Option.value pad ~default:0. in
    let ws, hs =
      List.split (List.map (fun c -> let w, h = el_size ~aspect ~diagram_size c in (w, h)) els)
    in
    ( Option.value e.w ~default:(List.fold_left ( +. ) 0. ws +. (2. *. p) +. g *. float_of_int (max 0 (List.length ws - 1)))
    , Option.value e.h ~default:(List.fold_left max 0. hs +. 2. *. p) )
  | Stack els ->
    let ws, hs =
      List.split (List.map (fun c -> el_size ~aspect ~diagram_size c) els)
    in
    ( Option.value e.w ~default:(List.fold_left max 0. ws)
    , Option.value e.h ~default:(List.fold_left max 0. hs) )
  | Gap v -> (0., v)
  | Empty | Pause | Steps _ -> (0., 0.)

let kind_name : el_kind -> string = function
  | Table _ -> "table"
  | H1 _ | H2 _ -> "heading"
  | Sub _ -> "subtitle"
  | Txt _ -> "text"
  | Rich _ -> "rich text"
  | Quote _ -> "quote"
  | Code _ -> "code"
  | Bullets _ | Bullets_rich _ -> "bullets"
  | Math _ -> "math"
  | Image _ -> "image"
  | Video _ -> "video"
  | Diagram _ -> "diagram"
  | Svg _ -> "svg"
  | Live_pane _ -> "live pane"
  | Widget _ -> "widget"
  | Col _ -> "col"
  | Row _ -> "row"
  | Stack _ -> "stack"
  | Gap _ -> "gap"
  | Empty | Pause | Steps _ -> "element"
(* truncate to at most [n] bytes without splitting a UTF-8 sequence *)
let snippet n s =
  let s = String.concat " " (String.split_on_char '\n' (String.trim s)) in
  if n <= 0 then ""
  else if String.length s > n then
    let rec boundary i =
      if i > 0 && ((Char.code s.[i] land 0xC0) = 0x80) then boundary (i - 1) else i
    in
    String.sub s 0 (max 0 (boundary (n - 3))) ^ "…"
  else s
