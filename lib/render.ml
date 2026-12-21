(** Deck → HTML.  See {!Render}. *)

open Tw_html
open Repr

let sprintf = Printf.sprintf

(* Theme's colour/font types are private strings; splice them into CSS. *)
let cs (c : Theme.color) : string = (c :> string)
let fnt (f : Theme.font) : string = (f :> string)

(* ------------------------------------------------------------------ *)
(* CSS: theme variables + the deck's static rules.                     *)

let root_vars =
  sprintf
    {|:root{
--bg:%s;--fg:%s;--muted:%s;--accent:%s;--accent2:%s;--ok:%s;--warn:%s;
--node-fill:%s;--node-stroke:%s;--grid:%s;--edge:%s;
--sans:%s;--serif:%s;--mono:%s;
--fade:%dms;--frag:%dms;--morph:%dms;--ease:%s;
}|}
    (cs Theme.bg) (cs Theme.fg) (cs Theme.muted) (cs Theme.accent)
    (cs Theme.accent2) (cs Theme.ok) (cs Theme.warn) (cs Theme.node_fill)
    (cs Theme.node_stroke) (cs Theme.grid) (cs Theme.edge) (fnt Theme.sans)
    (fnt Theme.serif) (fnt Theme.mono) Theme.fade_ms Theme.frag_ms
    Theme.morph_ms Theme.ease

let static_css =
  let w, h = Theme.canvas in
  sprintf
    {|
html,body{margin:0;padding:0;height:100%%;overflow:hidden;background:var(--bg);}
.shine-stage{position:fixed;inset:0;display:flex;align-items:center;justify-content:center;overflow:hidden;background:var(--bg);}
.shine-canvas{position:relative;flex:none;width:%.0fpx;height:%.0fpx;}
.shine-slide{position:absolute;inset:0;opacity:0;transition:opacity var(--fade) var(--ease);pointer-events:none;}
.shine-slide.shine-on{opacity:1;pointer-events:auto;}
.shine-flow{position:absolute;inset:0;display:flex;flex-direction:column;gap:%.0fpx;padding:%.0fpx;}
.shine-abs{position:absolute;}
.shine-el{min-width:0;box-sizing:border-box;}
.shine-h1{font-weight:700;letter-spacing:-.02em;}
.shine-h2{font-weight:600;}
.shine-sub{font-weight:300;}
.shine-quote{font-family:var(--serif);font-style:italic;border-left:3px solid var(--accent);padding:.2em 0 .2el 1.25em;}
.shine-code{font-family:var(--mono);background:var(--node-fill);border:1px solid var(--grid);border-radius:10px;padding:14px 20px;white-space:pre;overflow:auto;}
.shine-bullets ul{margin:0;padding:0;list-style:none;display:flex;flex-direction:column;gap:.35em;}
.shine-bullets li{display:flex;align-items:baseline;gap:.55em;}
.shine-bullets li::before{content:"▸";color:var(--accent);flex:none;}
.shine-box{box-sizing:border-box;}
.shine-notes{display:none;}
.shine-frag{opacity:0;pointer-events:none;transition:opacity var(--frag) var(--ease);}
.shine-frag.shine-vis{opacity:1;pointer-events:auto;}
.shine-shot *,.shine-shot *::before,.shine-shot *::after{transition:none!important;animation:none!important;}
.shine-math{white-space:normal;}
[data-display]{display:block;text-align:center;}
.shine-diagramwrap svg{display:block;}
.shine-stack{position:relative;display:grid;}
.shine-stack > *{grid-area:1/1;}
.shine-svg svg,.shine-live svg{width:100%%;height:100%%;display:block;}
/* -- live channels (M9): panes, widgets, busy -- */
.shine-livewrap{position:relative;}
.shine-live{width:100%%;height:100%%;}
.shine-live[data-pick]{cursor:crosshair;}
.shine-live.busy{animation:shine-pulse 1s infinite;}
@keyframes shine-pulse{50%%{opacity:.55;}}
.shine-widget{display:flex;flex-direction:column;gap:6px;}
.shine-wlabel{color:var(--muted);font-size:.8em;}
.shine-range{accent-color:var(--accent);width:100%%;}
.shine-wbtn{background:var(--node-fill);color:var(--fg);border:1px solid var(--edge);
  border-radius:8px;padding:8px 22px;font-family:inherit;font-size:.9em;cursor:pointer;}
.shine-wbtn:hover{border-color:var(--accent);}
.shine-wcheck{accent-color:var(--accent);}
.shine-pad{background:rgba(255,255,255,.03);border:1px solid var(--edge);
  border-radius:8px;position:relative;cursor:crosshair;touch-action:none;}
.shine-pad::after{content:"";position:absolute;left:50%%;top:50%%;width:1px;height:1px;}
.shine-ref{color:var(--accent);}
.shine-table{border-collapse:collapse;}
.shine-table th{color:var(--muted);border-bottom:1px solid var(--edge);padding:8px 22px;text-align:left;}
.shine-table td{border-bottom:1px solid var(--grid);padding:8px 22px;}
/* -- the component zoo: all component styling lives here (M8 tuning) -- */
.shine-eq-where{padding-left:12px;}
.shine-derivation{padding-left:96px;}
.shine-deriv-line{}
.shine-theorem{border-left:4px solid var(--accent);padding:12px 22px;}
.shine-theorem-kind{font-weight:700;color:var(--accent);}
.shine-figure{align-items:flex-start;}
.shine-caption{color:var(--muted);}
.shine-quotation{font-family:var(--serif);font-style:italic;}
.shine-quotation-attr{font-style:normal;color:var(--muted);text-align:right;}
.shine-stat{align-items:center;text-align:center;}
.shine-callout{border:1px solid var(--accent);border-radius:10px;padding:12px 20px;}
.shine-callout-warn{border-color:var(--warn);}
.shine-callout-ok{border-color:var(--ok);}
.shine-algorithm{background:var(--node-fill);border:1px solid var(--grid);border-radius:10px;padding:14px 22px;}
.shine-alg-hl{color:var(--accent);}
.shine-agenda{max-width:900px;}
.shine-section{text-align:center;}
.shine-bibliography{color:var(--muted);}
.shine-compare-box{border:1px solid var(--grid);border-radius:10px;padding:10px 16px;}
.shine-cite{color:var(--muted);}
.shine-cite-run{color:var(--muted);font-size:.72em;}
.shine-person{align-items:center;text-align:center;}
.shine-face{border-radius:50%%;object-fit:cover;display:block;box-shadow:0 0 0 2px var(--accent);}
.shine-face-name{color:var(--muted);text-align:center;}
/* CMU Bright — the \usepackage{cmbright} look (Donald Knuth's design) */
@font-face{font-family:"CMU Bright";src:url("/vendor/fonts/CMU-Bright-Regular.otf") format("opentype");font-weight:normal;font-style:normal;}
@font-face{font-family:"CMU Bright";src:url("/vendor/fonts/CMU-Bright-Bold.otf") format("opentype");font-weight:bold;font-style:normal;}
@font-face{font-family:"CMU Bright";src:url("/vendor/fonts/CMU-Bright-Oblique.otf") format("opentype");font-weight:normal;font-style:italic;}
@font-face{font-family:"CMU Bright";src:url("/vendor/fonts/CMU-Bright-BoldOblique.otf") format("opentype");font-weight:bold;font-style:italic;}
@font-face{font-family:"CMU Typewriter Text";src:url("/vendor/fonts/CMU-Typewriter-Regular.otf") format("opentype");font-weight:normal;font-style:normal;}
@font-face{font-family:"CMU Typewriter Text";src:url("/vendor/fonts/CMU-Typewriter-Bold.otf") format("opentype");font-weight:bold;font-style:normal;}
/* KaTeX upright text follows the body font (CMBright); math symbols stay CM */
@font-face{font-family:"KaTeX_Main";src:url("/vendor/fonts/CMU-Bright-Regular.otf") format("opentype");font-weight:normal;font-style:normal;}
@font-face{font-family:"KaTeX_Main";src:url("/vendor/fonts/CMU-Bright-Bold.otf") format("opentype");font-weight:bold;font-style:normal;}
@font-face{font-family:"KaTeX_Main";src:url("/vendor/fonts/CMU-Bright-Oblique.otf") format("opentype");font-weight:normal;font-style:italic;}
@font-face{font-family:"KaTeX_Main";src:url("/vendor/fonts/CMU-Bright-BoldOblique.otf") format("opentype");font-weight:bold;font-style:italic;}
|}
    w h Theme.flow_gap Theme.pad

(* ------------------------------------------------------------------ *)
(* Helpers                                                              *)

let px v = sprintf "%.0fpx" v

let asset_url src =
  if String.length src > 0 && src.[0] = '/' then src else "/assets/" ^ src

let anchor_transform : Slide.anchor -> string = function
  | `NW -> "translate(0,0)"
  | `N -> "translate(-50%,0)"
  | `NE -> "translate(-100%,0)"
  | `W -> "translate(0,-50%)"
  | `Center -> "translate(-50%,-50%)"
  | `E -> "translate(-100%,-50%)"
  | `SW -> "translate(0,-100%)"
  | `S -> "translate(-50%,-100%)"
  | `SE -> "translate(-100%,-100%)"

let align_css : Slide.align -> string = function
  | `Left -> "text-align:left;"
  | `Center -> "text-align:center;"
  | `Right -> "text-align:right;"



(* default type treatment per kind *)
let kind_class : el_kind -> string = function
  | H1 _ -> "shine-h1"
  | H2 _ -> "shine-h2"
  | Sub _ -> "shine-sub"
  | Quote _ -> "shine-quote"
  | Code _ -> "shine-code"
  | Bullets _ | Bullets_rich _ -> "shine-bullets"
  | Diagram _ -> "shine-diagramwrap"
  | _ -> ""

(* fragments: attributes of a resolved element ([`At n] with [n > 1], or a
   [~until] bound) *)
let step_attrs (e : el) =
  match e.vis with
  | { from = `At k; until = Some u } ->
    (if k > 1 then [ At.v "data-step" (string_of_int k) ] else [])
    @ [ At.v "data-until" (string_of_int u) ]
  | { from = `At k; until = None } ->
    if k > 1 then [ At.v "data-step" (string_of_int k) ] else []
  | _ -> []

let is_frag (e : el) =
  match e.vis with { from = `At 1; until = None } -> false | _ -> true

(* the [class]/[style] every element wrapper carries *)
let el_attrs (e : el) (cls : string) (style : string) =
  (match e.id with Some i -> [ At.id i ] | None -> []) @ (match e.key with
                                                   | Some k -> [ At.v "data-shine-key" k ]
                                                   | None -> []) @
  let classes =
    String.concat " "
      (List.filter (fun c -> c <> "")
         ([ "shine-el" ]
         @ (if is_frag e then [ "shine-frag" ] else [])
         @ e.Repr.cls
         @ (if cls = "" then [] else [ cls ])))
  in
  [ At.class' classes; At.style style ] @ step_attrs e

(* full style: typography + size + opacity *)
let el_style (e : el) =
  let size, font, color = Metrics.kind_defaults e.kind in
  let o = e.topt in
  let b = Buffer.create 128 in
  let add s = Buffer.add_string b s in
  add (sprintf "font-size:%.0fpx;" (Option.value o.size ~default:size));
  add (sprintf "color:%s;" (cs (Option.value o.color ~default:color)));
  add (sprintf "font-family:%s;" (fnt (Option.value o.font ~default:font)));
  Option.iter (fun a -> add (align_css a)) o.align;
  Option.iter (fun l -> add (sprintf "line-height:%.2f;" l)) o.leading;
  Option.iter (fun w -> add (sprintf "width:%s;" (px w))) e.w;
  Option.iter (fun h -> add (sprintf "height:%s;" (px h))) e.h;
  Option.iter (fun op -> add (sprintf "opacity:%.2g;" op)) e.opacity;
  Buffer.contents b

(* only size/opacity (media, boxes) *)
let el_base_style (e : el) =
  let b = Buffer.create 48 in
  Option.iter (fun w -> Buffer.add_string b (sprintf "width:%s;" (px w))) e.w;
  Option.iter (fun h -> Buffer.add_string b (sprintf "height:%s;" (px h))) e.h;
  Option.iter (fun op -> Buffer.add_string b (sprintf "opacity:%.2g;" op)) e.opacity;
  Buffer.contents b

(* ------------------------------------------------------------------ *)
(* Elements                                                             *)

let text_el (e : el) (inner : t list) =
  div ~at:(el_attrs e (kind_class e.kind) (el_style e)) ~tw:e.tw inner

let image_el (e : el) src fit rounded =
  let style =
    let b = Buffer.create 64 in
    Option.iter (fun w -> Buffer.add_string b (sprintf "width:%s;" (px w))) e.w;
    Option.iter (fun h -> Buffer.add_string b (sprintf "height:%s;" (px h))) e.h;
    if Option.is_some e.w && Option.is_some e.h then
      Buffer.add_string b
        (sprintf "object-fit:%s;"
           (match fit with Some `Cover | None -> "cover" | Some `Contain -> "contain"));
    Option.iter (fun r -> Buffer.add_string b (sprintf "border-radius:%s;" (px r))) rounded;
    Buffer.contents b
  in
  img ~at:(el_attrs e "" style @ [ At.src (asset_url src); At.alt "" ]) ~tw:e.tw ()

let video_el (e : el) src autoplay loop muted controls poster rounded =
  let style =
    let b = Buffer.create 64 in
    Option.iter (fun w -> Buffer.add_string b (sprintf "width:%s;" (px w))) e.w;
    Option.iter (fun h -> Buffer.add_string b (sprintf "height:%s;" (px h))) e.h;
    Option.iter (fun r -> Buffer.add_string b (sprintf "border-radius:%s;" (px r))) rounded;
    Buffer.contents b
  in
  let at =
    el_attrs e "shine-video" style
    @ (if autoplay = Some true then [ At.true' "autoplay" ] else [])
    @ (if loop = Some true then [ At.true' "loop" ] else [])
    @ (if muted = Some true then [ At.true' "muted" ] else [])
    @ (if controls <> Some false then [ At.true' "controls" ] else [])
    @ (match poster with Some p -> [ At.v "poster" (asset_url p) ] | None -> [])
    @ [ At.src (asset_url src) ]
  in
  video ~at ~tw:e.tw []

let li_at item_steps i =
  match item_steps with
  | Some steps -> (
    match List.nth_opt steps i with
    | Some k when k > 1 ->
      [ At.class' "shine-li shine-frag"; At.v "data-step" (string_of_int k) ]
    | _ -> [ At.class' "shine-li" ])
  | None -> [ At.class' "shine-li" ]

(* Absolute placement: wrap in a positioning div so the element itself
   carries no base transform (FLIP-friendly). *)
let place (e : el) (inner : t) : t =
  match e.at with
  | None -> inner
  | Some (x, y) ->
    let tr = anchor_transform (Option.value e.anchor ~default:`NW) in
    div
      ~at:
        [ At.class' "shine-abs";
          At.style (sprintf "left:%s;top:%s;transform:%s;" (px x) (px y) tr) ]
      [ inner ]

let rec el_html (e : el) : t list =
  let node inner = [ place e inner ] in
  match e.kind with
  | Pause -> [] (* TODO M2: advances the step counter *)
  | Empty -> []
  | Gap v -> node (div ~at:(el_attrs e "" ("height:" ^ px v)) [])
  | Steps els -> List.concat_map el_html els (* TODO M2: step attrs *)
  | Col { gap; pad; els } -> node (box_html e "column" gap pad els)
  | Row { gap; pad; els } -> node (box_html e "row" gap pad els)
  | Stack els ->
    node
      (div ~at:(el_attrs e "shine-stack" (el_base_style e)) ~tw:e.tw
         (List.concat_map el_html els))
  | H1 s -> node (text_el e [ txt s ])
  | H2 s -> node (text_el e [ txt s ])
  | Sub s -> node (text_el e [ txt s ])
  | Txt s -> node (text_el e [ txt s ])
  | Rich runs -> node (text_el e (Markup.runs_html runs))
  | Quote s -> node (text_el e [ txt s ])
  | Code { src; _ } -> node (text_el e [ txt src ])
  | Bullets { items; item_steps; _ } ->
    node
      (text_el e
         [
           ul
             (List.mapi
                (fun i s -> li ~at:(li_at item_steps i) [ txt s ])
                items);
         ])
  | Bullets_rich { items; item_steps; _ } ->
    node
      (text_el e
         [
           ul
             (List.mapi
                (fun i r ->
                  li ~at:(li_at item_steps i) [ span (Markup.runs_html r) ])
                items);
         ])
  | Math { src; display } ->
    let at =
      [ At.class' "shine-math"; At.v "data-tex" src ]
      @ if display then [ At.true' "data-display" ] else []
    in
    node (text_el e [ span ~at [] ])
  | Image { src; fit; rounded } -> node (image_el e src fit rounded)
  | Video { src; autoplay; loop; muted; controls; poster; rounded } ->
    node (video_el e src autoplay loop muted controls poster rounded)
  | Svg s ->
    node
      (div ~at:(el_attrs e "shine-svg" (el_base_style e)) ~tw:e.tw
         [ Tw_html.raw s ])
  | Live_pane { ch; pick } ->
    (* the wrapper positions; the inner pane carries the live content *)
    let inner_at =
      At.class' "shine-live"
      :: At.v "data-live" ch.lch_id
      :: (match pick with Some p -> [ At.v "data-pick" p ] | None -> [])
    in
    node
      (div ~at:(el_attrs e "shine-livewrap" (el_base_style e)) ~tw:e.tw
         [ div ~at:inner_at [ Tw_html.raw ch.lch_baked ] ])
  | Widget { ch; wid; widget; label } ->
    let common =
      [ At.v "data-live" ch.lch_id
      ; At.v "data-wid" wid
      ; At.v "data-wkind"
          (match widget with
            | W_slider _ -> "slider" | W_button -> "button"
            | W_toggle _ -> "toggle" | W_pad -> "pad")
      ]
    in
    let label_html =
      match label with
      | Some l -> [ Tw_html.span ~at:[ At.class' "shine-wlabel" ] [ txt l ] ]
      | None -> []
    in
    let inner =
      match widget with
      | W_slider { min; max; step; init } ->
        Tw_html.input
          ~at:
            (At.class' "shine-range" :: common
            @ [ At.v "type" "range"
               ; At.v "min" (string_of_float min)
               ; At.v "max" (string_of_float max)
               ; At.v "value" (string_of_float init)
               ]
            @ (match step with
               | Some s -> [ At.v "step" (string_of_float s) ]
               | None -> [ At.v "step" "any" ]))
          ()
        :: label_html
      | W_button ->
        [ Tw_html.button ~at:(At.class' "shine-wbtn" :: common) label_html ]
      | W_toggle { init } ->
        Tw_html.input
          ~at:
            (At.class' "shine-wcheck" :: common
            @ [ At.v "type" "checkbox" ]
            @ if init then [ At.true' "checked" ] else [])
          ()
        :: label_html
      | W_pad -> [ div ~at:(At.class' "shine-pad" :: common) [] ]
    in
    node
      (div ~at:(el_attrs e "shine-widget" (el_base_style e)) ~tw:e.tw inner)
  | Table { header; rows } ->
    let header_html =
      match header with
      | Some hs ->
        [
          Tw_html.thead
            [
              Tw_html.tr
                (List.map
                   (fun h -> Tw_html.th ~at:[ At.class' "shine-th" ] [ txt h ])
                   hs);
            ];
        ]
      | None -> []
    in
    let body =
      Tw_html.tbody
        (List.map
           (fun r ->
             Tw_html.tr
               (List.map
                  (fun c -> Tw_html.td ~at:[ At.class' "shine-td" ] [ txt c ])
                  r))
           rows)
    in
    node
      (text_el e
         [
           Tw_html.table ~at:[ At.class' "shine-table" ] (header_html @ [ body ]);
         ])
  | Diagram { d; scale } ->
    let tw =
      match e.w with
      | Some w -> Some w
      | None -> Option.map (fun s -> s *. fst (Svg.extent d)) scale
    in
    node (text_el e [ Svg.render ?w:tw d ])

and box_html (e : el) dir gap pad els =
  let style =
    sprintf "position:relative;display:flex;flex-direction:%s;%s%s%s" dir
      (match gap with Some g -> sprintf "gap:%s;" (px g) | None -> "")
      (match pad with Some p -> sprintf "padding:%s;" (px p) | None -> "")
      (el_base_style e)
  in
  let cls = if dir = "column" then "shine-col" else "shine-row" in
  div ~at:(el_attrs e cls style) ~tw:e.tw (List.concat_map el_html els)

(* ------------------------------------------------------------------ *)
(* Slides                                                               *)

let bg_style : bg option -> string = function
  | None | Some Bg_none -> ""
  | Some (Bg_solid c) -> sprintf "background-color:%s;" (cs c)
  | Some (Bg_image { src; dim; cover }) ->
    let dim_css =
      match dim with
      | Some d -> sprintf "linear-gradient(rgba(0,0,0,%.2g),rgba(0,0,0,%.2g))," d d
      | None -> ""
    in
    let fit =
      match cover with
      | Some false -> "background-size:contain;background-repeat:no-repeat;"
      | _ -> "background-size:cover;"
    in
    sprintf "background-image:%surl('%s');background-position:center;%s" dim_css
      (asset_url src) fit
  | Some (Bg_gradient { angle; a; b }) ->
    let deg = match angle with Some d -> sprintf "%.0fdeg" d | None -> "135deg" in
    sprintf "background-image:linear-gradient(%s,%s,%s);" deg (cs a) (cs b)

let slide_html (i : int) (s : slide) : t =
  let w, els = Steps.resolve_els { cur = 1; max = 1 } s.els in
  let flow, abs = List.partition (fun e -> e.at = None) els in
  let heading =
    (match s.title with
    | Some t ->
      [
        div
          ~at:
            [ At.class' "shine-el shine-h1";
              At.style
                (sprintf
                   "font-size:%.0fpx;font-family:%s;color:%s;font-weight:700;letter-spacing:-.02em;text-align:center;"
                   Theme.h1_size (fnt Theme.sans) (cs Theme.fg)) ]
          [ txt t ];
      ]
    | None -> [])
    @ (match s.sub with
      | Some t ->
        [
          div
            ~at:
              [ At.class' "shine-el shine-sub";
                At.style
                  (sprintf
                     "font-size:%.0fpx;font-family:%s;color:%s;font-weight:300;text-align:center;"
                     Theme.sub_size (fnt Theme.sans) (cs Theme.muted)) ]
            [ txt t ];
        ]
      | None -> [])
  in
  let flow_div =
    div
      ~at:
        [ At.class' "shine-flow";
          At.style (match s.pad with Some p -> sprintf "padding:%s;" (px p) | None -> "") ]
      (heading @ List.concat_map el_html flow)
  in
  let abs_nodes = List.concat_map el_html abs in
  let notes =
    match s.notes with
    | Some n -> [ aside ~at:[ At.class' "shine-notes" ] [ txt n ] ]
    | None -> []
  in
  let bg = bg_style s.bg in
  Tw_html.section
    ~at:
      ([ At.id (sprintf "s-%d" i); At.v "data-i" (string_of_int i);
         At.v "data-steps" (string_of_int w.max); At.class' "shine-slide" ]
      @ (match s.time with
        | Some t -> [ At.v "data-time" (sprintf "%.1f" t) ]
        | None -> [])
      @ if bg = "" then [] else [ At.style bg ])
    (flow_div :: (abs_nodes @ notes))

(* ------------------------------------------------------------------ *)
(* Page                                                                 *)

let page (d : Deck.t) : Tw_html.page =
  let d = Components.number d in
  let slides = List.mapi slide_html d.slides in
  let canvas = div ~at:[ At.id "shine-canvas"; At.class' "shine-canvas" ] slides in
  let stage = div ~at:[ At.id "shine-stage"; At.class' "shine-stage" ] [ canvas ] in
  let prelude =
    [ Tw_html.link ~at:[ At.rel "stylesheet"; At.href "/vendor/katex.min.css" ] ();
      Tw_html.style (root_vars ^ static_css);
      Tw_html.script ~at:[ At.src "/vendor/katex.min.js"; At.defer ] [] ]
  in
  let body = [ stage; Tw_html.script [ Tw_html.raw Runtime_js.js ] ] in
  Tw_html.page
    ~title:(Option.value d.title ~default:"Shine")
    ~meta:(match d.author with Some a -> [ ("author", a) ] | None -> [])
    ~prelude ~tw_css:Inline [] body

let html (d : Deck.t) : string = Tw_html.html (page d)
