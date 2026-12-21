open Repr

type pt = Repr.pt
type anchor = Repr.anchor
type align = Repr.align
type el = Repr.el
type slide = Repr.slide
type bg = Repr.bg

module Bg = struct
  let none = Bg_none
  let solid c = Bg_solid c
  let image ?dim ?cover src = Bg_image { src; dim; cover }
  let gradient ?angle a b = Bg_gradient { angle; a; b }
end

let default_vis = { from = `Auto; until = None }

let mk ?at ?anchor ?w ?h ?opacity ?tw ?key ?id ?size ?color ?font ?align
    ?leading ?(vis = default_vis) kind =
  { at
  ; anchor
  ; w
  ; h
  ; opacity
  ; tw = (match tw with None -> [] | Some l -> l)
  ; key
  ; id
  ; cls = []
  ; vis
  ; topt = { size; color; font; align; leading }
  ; kind
  }

let slide ?title ?sub ?bg ?notes ?pad ?time els =
  { title; sub; bg; notes; pad; time; els }

let h1 ?at ?anchor ?w ?h ?opacity ?tw ?key ?id ?size ?color ?font ?align s =
  mk ?at ?anchor ?w ?h ?opacity ?tw ?key ?id ?size ?color ?font ?align
    ?leading:None (H1 s)

let h2 ?at ?anchor ?w ?h ?opacity ?tw ?key ?id ?size ?color ?font ?align s =
  mk ?at ?anchor ?w ?h ?opacity ?tw ?key ?id ?size ?color ?font ?align
    ?leading:None (H2 s)

let sub ?at ?anchor ?w ?h ?opacity ?tw ?key ?id ?size ?color ?font ?align s =
  mk ?at ?anchor ?w ?h ?opacity ?tw ?key ?id ?size ?color ?font ?align
    ?leading:None (Sub s)

let txt ?at ?anchor ?w ?h ?opacity ?tw ?key ?id ?size ?color ?font ?align
    ?leading s =
  mk ?at ?anchor ?w ?h ?opacity ?tw ?key ?id ?size ?color ?font ?align
    ?leading (Txt s)

let rich ?at ?anchor ?w ?h ?opacity ?tw ?key ?id ?size ?color ?font ?align
    ?leading runs =
  mk ?at ?anchor ?w ?h ?opacity ?tw ?key ?id ?size ?color ?font ?align
    ?leading (Rich runs)

let quote ?at ?anchor ?w ?h ?opacity ?tw ?key ?id ?size ?color ?font ?align
    ?leading s =
  mk ?at ?anchor ?w ?h ?opacity ?tw ?key ?id ?size ?color ?font ?align
    ?leading (Quote s)

let bullets ?frag ?at ?anchor ?w ?h ?opacity ?tw ?key ?id ?size ?color ?font
    ?align items =
  mk ?at ?anchor ?w ?h ?opacity ?tw ?key ?id ?size ?color ?font ?align
    ?leading:None (Bullets { frag; item_steps = None; items })

let bullets_rich ?frag ?at ?anchor ?w ?h ?opacity ?tw ?key ?id ?size ?color
    ?font ?align items =
  mk ?at ?anchor ?w ?h ?opacity ?tw ?key ?id ?size ?color ?font ?align
    ?leading:None (Bullets_rich { frag; item_steps = None; items })

let code ?lang ?at ?anchor ?w ?h ?opacity ?tw ?key ?id ?size ?align src =
  mk ?at ?anchor ?w ?h ?opacity ?tw ?key ?id ?size ?color:None ?font:None
    ?align ?leading:None (Code { lang; src })

let math ?(display = true) ?at ?anchor ?w ?h ?opacity ?tw ?key ?id ?size
    ?color ?align src =
  mk ?at ?anchor ?w ?h ?opacity ?tw ?key ?id ?size ?color ?font:None ?align
    ?leading:None (Math { src; display })

let image ?fit ?rounded ?at ?anchor ?w ?h ?opacity ?tw ?key ?id src =
  mk ?at ?anchor ?w ?h ?opacity ?tw ?key ?id ?size:None ?color:None
    ?font:None ?align:None ?leading:None (Image { src; fit; rounded })

let video ?autoplay ?loop ?muted ?controls ?poster ?rounded ?at ?anchor ?w ?h
    ?opacity ?tw ?key ?id src =
  mk ?at ?anchor ?w ?h ?opacity ?tw ?key ?id ?size:None ?color:None
    ?font:None ?align:None ?leading:None
    (Video { src; autoplay; loop; muted; controls; poster; rounded })

let diagram ?scale ?at ?anchor ?w ?h ?opacity ?tw ?key ?id d =
  mk ?at ?anchor ?w ?h ?opacity ?tw ?key ?id ?size:None ?color:None
    ?font:None ?align:None ?leading:None (Diagram { scale; d })

let col ?gap ?pad ?at ?anchor ?w ?h ?opacity ?tw ?key ?id els =
  mk ?at ?anchor ?w ?h ?opacity ?tw ?key ?id ?size:None ?color:None
    ?font:None ?align:None ?leading:None (Col { gap; pad; els })

let row ?gap ?pad ?at ?anchor ?w ?h ?opacity ?tw ?key ?id els =
  mk ?at ?anchor ?w ?h ?opacity ?tw ?key ?id ?size:None ?color:None
    ?font:None ?align:None ?leading:None (Row { gap; pad; els })

let stack ?at ?anchor ?w ?h ?opacity ?tw ?key ?id els =
  mk ?at ?anchor ?w ?h ?opacity ?tw ?key ?id ?size:None ?color:None
    ?font:None ?align:None ?leading:None (Stack els)

let table ?header ?at ?anchor ?w ?h ?opacity ?tw ?key ?id ?size rows =
  mk ?at ?anchor ?w ?h ?opacity ?tw ?key ?id ?size ?color:None ?font:None
    ?align:None ?leading:None (Table { header; rows })

let place ?anchor (x, y) e =
  {
    e with
    at = Some (x, y);
    anchor = (match anchor with Some a -> Some a | None -> e.anchor);
  }

let gap v = mk (Gap v)
let empty = mk Empty

let pause = mk Pause

let frag e = { e with vis = { from = `Plus 1; until = None } }

let from ?until n e = { e with vis = { from = `At n; until } }

let only n e = { e with vis = { from = `At n; until = Some n } }

let steps els = mk (Steps els)

(* ------------------------------------------------------------------ *)
(* M9: inline SVG and live channels *)

let svg ?at ?anchor ?opacity ?tw ?id ~w ~h s =
  mk ?at ?anchor ~w ~h ?opacity ?tw ?key:None ?id ?size:None ?color:None
    ?font:None ?align:None ?leading:None (Svg s)

(* [Chan] is the engine-facing channel module — aliased before the
   [Live] submodule below shadows the name *)
module Chan = Live

module Live = struct
  let lchan (c : Chan.channel) = { lch_id = Chan.id c; lch_baked = Chan.baked c }

  (* the pane shows the channel's baked frame; [~pick] makes the pane
     itself a 2D picker whose normalized point arrives as [Vec2] *)
  let pane ?at ?anchor ?opacity ?tw ?id ?pick ~w ~h (c : Chan.channel) =
    mk ?at ?anchor ~w ~h ?opacity ?tw ?key:None ?id ?size:None ?color:None
      ?font:None ?align:None ?leading:None
      (Live_pane { ch = lchan c; pick })

  let slider ?at ?anchor ?w ?h ?opacity ?tw ?id ?label (c : Chan.channel) ~wid
      ~min ~max ?step ~init () =
    mk ?at ?anchor ?w ?h ?opacity ?tw ?key:None ?id ?size:None ?color:None
      ?font:None ?align:None ?leading:None
      (Widget
         { ch = lchan c
         ; wid
         ; widget = W_slider { min; max; step; init }
         ; label
         })

  let button ?at ?anchor ?w ?h ?opacity ?tw ?id (c : Chan.channel) ~wid
      ~label () =
    mk ?at ?anchor ?w ?h ?opacity ?tw ?key:None ?id ?size:None ?color:None
      ?font:None ?align:None ?leading:None
      (Widget { ch = lchan c; wid; widget = W_button; label = Some label })

  let toggle ?at ?anchor ?w ?h ?opacity ?tw ?id ?label (c : Chan.channel) ~wid
      ~init () =
    mk ?at ?anchor ?w ?h ?opacity ?tw ?key:None ?id ?size:None ?color:None
      ?font:None ?align:None ?leading:None
      (Widget { ch = lchan c; wid; widget = W_toggle { init }; label })

  let pad ?at ?anchor ?w ?h ?opacity ?tw ?id (c : Chan.channel) ~wid () =
    mk ?at ?anchor ?w ?h ?opacity ?tw ?key:None ?id ?size:None ?color:None
      ?font:None ?align:None ?leading:None
      (Widget { ch = lchan c; wid; widget = W_pad; label = None })
end
