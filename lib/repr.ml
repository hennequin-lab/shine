(** Internal shared representations.

    No [.mli] on purpose: {!Slide}, {!Deck} and {!Diagram} re-export these
    types abstractly through their interfaces, while {!Render} and {!Svg},
    inside the library, see them concretely.  Not part of the public API. *)

(* ------------------------------------------------------------------ *)
(* Geometry                                                            *)

type pt = float * float

type anchor = [ `NW | `N | `NE | `E | `SE | `S | `SW | `W | `Center ]

type align = [ `Left | `Center | `Right ]

(* ------------------------------------------------------------------ *)
(* Fragments                                                           *)

type from = [ `Auto | `Plus of int | `At of int ]

type vis = { from : from; until : int option }

(* ------------------------------------------------------------------ *)
(* Diagrams (defined before slides: [el_kind] embeds a diagram)         *)

type dtext = T_plain of string | T_rich of Markup.run list

type endpoint =
  | Pt of pt
  | Port of string * anchor
  | Shift of float * float * endpoint

type arrowhead = [ `None | `Arrow | `Open | `Dot | `Diamond ]
type shape = [ `Box | `Rounded | `Circle | `Ellipse | `Diamond ]

type del =
  | Node of
      { n_name : string option
      ; n_at : pt
      ; n_anchor : anchor
      ; n_w : float option
      ; n_h : float option
      ; n_r : float option
      ; n_shape : shape
      ; n_fill : Theme.color option
      ; n_stroke : Theme.color option
      ; n_stroke_w : float option
      ; n_rounded : float option
      ; n_opacity : float option
      ; n_size : float option
      ; n_color : Theme.color option
      ; n_font : Theme.font option
      ; n_text : dtext
      }
  | Edge of
      { e_head : arrowhead option
      ; e_tail : arrowhead option
      ; e_curve : float option
      ; e_label : string option
      ; e_label_at : float option
      ; e_label_dy : float option
      ; e_color : Theme.color option
      ; e_width : float option
      ; e_dashed : bool option
      ; e_opacity : float option
      ; e_a : endpoint
      ; e_b : endpoint
      }
  | Line of
      { l_head : arrowhead option
      ; l_color : Theme.color option
      ; l_width : float option
      ; l_dashed : bool option
      ; l_opacity : float option
      ; l_a : pt
      ; l_b : pt
      }
  | Rect of
      { r_fill : Theme.color option
      ; r_stroke : Theme.color option
      ; r_stroke_w : float option
      ; r_rounded : float option
      ; r_opacity : float option
      ; r_at : pt
      ; r_w : float
      ; r_h : float
      }
  | Ellipse of
      { e_fill : Theme.color option
      ; e_stroke : Theme.color option
      ; e_stroke_w : float option
      ; e_opacity : float option
      ; e_at : pt
      ; e_rx : float
      ; e_ry : float
      }
  | Polyline of
      { p_fill : Theme.color option
      ; p_stroke : Theme.color option
      ; p_width : float option
      ; p_dashed : bool option
      ; p_closed : bool option
      ; p_head : arrowhead option
      ; p_pts : pt list
      }
  | Label of
      { b_size : float option
      ; b_color : Theme.color option
      ; b_font : Theme.font option
      ; b_align : align option
      ; b_angle : float option
      ; b_at : pt
      ; b_text : string
      }
  | Grid of
      { g_step : float option
      ; g_color : Theme.color option
      ; g_width : float option
      ; g_a : pt
      ; g_b : pt
      }

type diagram = { dw : float option; dh : float option; els : del list }

(* ------------------------------------------------------------------ *)
(* Live channels (M9): lightweight handles — the engine state lives in
   [Live] and its closures, never in the deck. *)

type lchan = { lch_id : string; lch_baked : string }

type widget =
  | W_slider of { min : float; max : float; step : float option; init : float }
  | W_button
  | W_toggle of { init : bool }
  | W_pad

(* ------------------------------------------------------------------ *)
(* Slides                                                              *)

type topt =
  { size : float option
  ; color : Theme.color option
  ; font : Theme.font option
  ; align : align option
  ; leading : float option
  }

type bg =
  | Bg_none
  | Bg_solid of Theme.color
  | Bg_image of { src : string; dim : float option; cover : bool option }
  | Bg_gradient of { angle : float option; a : Theme.color; b : Theme.color }

type el_kind =
  | Table of { header : string list option; rows : string list list }
  | H1 of string
  | H2 of string
  | Sub of string
  | Txt of string
  | Rich of Markup.run list
  | Quote of string
  | Bullets of { frag : bool option; item_steps : int list option; items : string list }
  | Bullets_rich of { frag : bool option; item_steps : int list option; items : Markup.run list list }
  | Code of { lang : string option; src : string }
  | Math of { src : string; display : bool }
  | Image of
      { src : string
      ; fit : [ `Cover | `Contain ] option
      ; rounded : float option
      }
  | Video of
      { src : string
      ; autoplay : bool option
      ; loop : bool option
      ; muted : bool option
      ; controls : bool option
      ; poster : string option
      ; rounded : float option
      }
  | Diagram of { scale : float option; d : diagram }
  | Svg of string  (* a raw SVG document, embedded inline (trusted) *)
  | Live_pane of { ch : lchan; pick : string option }
  | Widget of
      { ch : lchan
      ; wid : string
      ; widget : widget
      ; label : string option
      }
  | Col of { gap : float option; pad : float option; els : el list }
  | Row of { gap : float option; pad : float option; els : el list }
  | Stack of el list
  | Gap of float
  | Empty
  | Pause
  | Steps of el list

and el =
  { at : pt option
  ; anchor : anchor option
  ; w : float option
  ; h : float option
  ; opacity : float option
  ; tw : Tw.t list
  ; key : string option
  ; id : string option
  ; cls : string list  (* semantic classes, for the component zoo *)
  ; vis : vis
  ; topt : topt
  ; kind : el_kind
  }

type slide =
  { title : string option
  ; sub : string option
  ; bg : bg option
  ; notes : string option
  ; pad : float option
  ; time : float option  (* minutes budget, for the presenter *)
  ; els : el list
  }

type deck = { slides : slide list; title : string option; author : string option }

(* ------------------------------------------------------------------ *)
(* Filesystem resolution helpers shared by [Write] and [Serve]         *)

let realpath_opt (p : string) : string option =
  try Some (Unix.realpath p) with _ -> None

(* Follow any Dune install symlink on [katex.min.css] so the returned
   directory holds real files and never trips Eio's symlink boundary. *)
let canonical_vendor_dir (dir : string) : string option =
  match realpath_opt (Filename.concat dir "katex.min.css") with
  | Some css -> Some (Filename.dirname css)
  | None -> realpath_opt dir

let build_root_of_exe () : string option =
  let exe = Sys.executable_name in
  let sep = "/_build/" in
  let n = String.length exe and m = String.length sep in
  let rec find i =
    if i + m > n then None
    else if String.sub exe i m = sep then Some (String.sub exe 0 (i + 7))
    else find (i + 1)
  in
  match find 0 with
  | Some b -> Some b
  | None -> realpath_opt "_build"

let find_pkg_vendor (build_root : string) : string option =
  let pkg_root = Filename.concat build_root "_private/default/.pkg" in
  match Sys.readdir pkg_root with
  | exception _ -> None
  | entries ->
    let rec pick = function
      | [] -> None
      | e :: rest ->
        if String.starts_with ~prefix:"shine." e || e = "shine" then
          match
            canonical_vendor_dir
              (Filename.concat (Filename.concat pkg_root e)
                 "target/share/shine/vendor")
          with
          | Some v -> Some v
          | None -> pick rest
        else pick rest
    in
    pick (Array.to_list entries)

let resolve_vendor (vendor : string) : string option =
  match canonical_vendor_dir vendor with
  | Some v -> Some v
  | None ->
    if vendor <> "vendor" then None
    else (
      match build_root_of_exe () with
      | None ->
        let exe_dir = Filename.dirname Sys.executable_name in
        canonical_vendor_dir (Filename.concat exe_dir "../share/shine/vendor")
      | Some b -> (
        match
          canonical_vendor_dir
            (Filename.concat b "install/default/share/shine/vendor")
        with
        | Some v -> Some v
        | None -> (
          match find_pkg_vendor b with
          | Some v -> Some v
          | None ->
            let exe_dir = Filename.dirname Sys.executable_name in
            canonical_vendor_dir
              (Filename.concat exe_dir "../share/shine/vendor"))))
