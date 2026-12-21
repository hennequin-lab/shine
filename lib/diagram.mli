(** A diagram DSL in the spirit of TikZ.

    A diagram is a list of {!el}s on a plane of pixels; {!draw} fixes its
    extent.  Nodes are named shapes carrying text; edges join node anchors or
    free points, trimmed to node boundaries, with arrowheads, curves and
    labels.  {!Slide.diagram} places the result on a slide; node and label
    text can be {!rich}, including inline [`Math]. *)

type t = Repr.diagram
(** A complete diagram.  The representation lives in the internal [Repr]
    module (not user-visible); treat [t] as abstract. *)

type el = Repr.del
(** A diagram element. *)

type pt = float * float
(** A point, [(x, y)]. *)

type anchor = [ `NW | `N | `NE | `E | `SE | `S | `SW | `W | `Center ]
(** A point of interest on a shape, as on a compass. *)

type text = Repr.dtext
(** Node and label content. *)

val txt : string -> text
(** [txt s] is the text [s]; newlines break lines. *)

val rich : Markup.run list -> text
(** [rich runs] is styled runs — [`Math] included. *)

type endpoint = Repr.endpoint
(** One end of an {!edge}. *)

val xy : float -> float -> endpoint
(** [xy x y] is the free point [(x, y)]. *)

val port : string -> anchor -> endpoint
(** [port name a] is the anchor [a] of the node called [name]; the edge is
    trimmed to that node's boundary. *)

val shift : float -> float -> endpoint -> endpoint
(** [shift dx dy ep] is [ep] translated by [(dx, dy)] — TikZ's
    [($(a.east)+(0.5,0)$)]. *)

type arrowhead = [ `None | `Arrow | `Open | `Dot | `Diamond ]

type shape = [ `Box | `Rounded | `Circle | `Ellipse | `Diamond ]

val draw : ?w:float -> ?h:float -> el list -> t
(** [draw ~w ~h els] is the diagram [els] within [(w, h)] pixels; without
    [~w]/[~h] the extent is computed to fit [els] with a small margin.
    @raise Invalid_argument if an {!edge} takes a {!port} that names no node
    of [els]. *)

val size : t -> float * float
(** [size d] is the extent of [d], in pixels. *)

val node :
  ?name:string -> ?at:pt -> ?anchor:anchor -> ?w:float -> ?h:float -> ?r:float
  -> ?shape:shape -> ?fill:Theme.color -> ?stroke:Theme.color
  -> ?stroke_w:float -> ?rounded:float -> ?opacity:float -> ?size:float
  -> ?color:Theme.color -> ?font:Theme.font -> text -> el
(** [node text] is a shape carrying [text].  [~at] fixes the point of the
    shape given by [~anchor] (default [`Center], TikZ-style); [~w]/[~h] size
    it (estimated from the text when omitted); [~r] sizes circles; [~name]
    makes anchors addressable from {!port}; [~size]/[~color]/[~font] style
    the text.  Without [~fill] the shape is transparent; without [~stroke] it
    has no outline. *)

val edge :
  ?head:arrowhead -> ?tail:arrowhead -> ?curve:float -> ?label:string
  -> ?label_at:float -> ?label_dy:float -> ?color:Theme.color -> ?width:float
  -> ?dashed:bool -> ?opacity:float -> endpoint -> endpoint -> el
(** [edge a b] joins [a] to [b]; endpoints given by {!port} are trimmed to
    the node boundary.  [~curve c] bows the line — positive bows to the left
    of the direction of travel, roughly TikZ's [bend right].  [~label] rides
    the edge at fraction [~label_at] (default [0.5]), [~label_dy] pixels off
    the line (default [-12]).  [~head]/[~tail] cap the ends (default [`Arrow]
    and [`None]). *)

val line :
  ?head:arrowhead -> ?color:Theme.color -> ?width:float -> ?dashed:bool
  -> ?opacity:float -> pt -> pt -> el
(** [line a b] is a free line from [a] to [b]. *)

val rect :
  ?fill:Theme.color -> ?stroke:Theme.color -> ?stroke_w:float -> ?rounded:float
  -> ?opacity:float -> pt -> float -> float -> el
(** [rect at w h] is the rectangle of width [w] and height [h] whose
    [~anchor] (default [`Center]) sits at [at]. *)

val ellipse :
  ?fill:Theme.color -> ?stroke:Theme.color -> ?stroke_w:float -> ?opacity:float
  -> pt -> float -> float -> el
(** [ellipse at rx ry] is the ellipse centred at [at]. *)

val polyline :
  ?fill:Theme.color -> ?stroke:Theme.color -> ?width:float -> ?dashed:bool
  -> ?closed:bool -> ?head:arrowhead -> pt list -> el

val label :
  ?size:float -> ?color:Theme.color -> ?font:Theme.font
  -> ?align:[ `Left | `Center | `Right ] -> ?angle:float -> at:pt -> string -> el
(** [label ~at s] is free text at a point. *)

val grid : ?step:float -> ?color:Theme.color -> ?width:float -> pt -> pt -> el
(** [grid a b] is what TikZ's [\draw (a) grid (b)] draws: lines every
    [~step] pixels (default [40]) spanning the rectangle [(a, b)]. *)
