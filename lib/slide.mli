(** The slide DSL: presentations are ordinary OCaml values.

    A slide is a list of elements.  An element given [~at] is placed
    absolutely on the {{!Theme.canvas}logical canvas} — [~at] names the
    element's [~anchor] point, which defaults to the top-left corner.  An
    element without [~at] {i flows}: the slide stacks flowed elements
    vertically, with {!Theme.pad} margins and {!Theme.flow_gap} between
    them.

    Every constructor takes the common options

    {[
      ?at ?anchor ?w ?h ?opacity ?tw ?key ?id
    ]}

    where [?tw] appends Tailwind utilities (an escape hatch into everything
    {!Tw} covers) and [?key] marks the element for magic-move morphing across
    consecutive slides.  Text constructors add
    [?size ?color ?font ?align ?leading]. *)

type el = Repr.el
(** A slide element.  The representation lives in the internal [Repr] module
    (not user-visible); treat [el] as abstract. *)

type slide = Repr.slide
(** A slide: content plus chrome. *)

type pt = float * float
(** A canvas point [(x, y)]. *)

type anchor = [ `NW | `N | `NE | `E | `SE | `S | `SW | `W | `Center ]

type align = [ `Left | `Center | `Right ]

type bg = Repr.bg
(** A slide background, built by {!Bg}. *)

(** {1 Slides} *)

val slide :
  ?title:string -> ?sub:string -> ?bg:bg -> ?notes:string -> ?pad:float
  -> ?time:float -> el list -> slide
(** [slide els] is a slide showing [els].  [~title]/[~sub] render themed
    headings above the flow; [~bg] overrides the background; [~pad] overrides
    the flow margins.  [~notes] is speaker notes, shown by the presenter
    view ([/presenter]); [~time] is the budget in minutes for the
    presenter's clock (the status line reports the deck total). *)

(** {1 Backgrounds} *)

module Bg : sig
  val none : bg
  (** The deck-wide default. *)

  val solid : Theme.color -> bg

  val image : ?dim:float -> ?cover:bool -> string -> bg
  (** [image src] is [src] (an assets path) covering the slide; [~dim]
      (black overlay opacity) keeps text readable. *)

  val gradient : ?angle:float -> Theme.color -> Theme.color -> bg
  (** [gradient ~angle a b] fades [a] into [b] (default angle [135]
      degrees). *)
end

(** {1 Text} *)

val h1 :
  ?at:pt -> ?anchor:anchor -> ?w:float -> ?h:float -> ?opacity:float
  -> ?tw:Tw.t list -> ?key:string -> ?id:string -> ?size:float
  -> ?color:Theme.color -> ?font:Theme.font -> ?align:align -> string -> el

val h2 :
  ?at:pt -> ?anchor:anchor -> ?w:float -> ?h:float -> ?opacity:float
  -> ?tw:Tw.t list -> ?key:string -> ?id:string -> ?size:float
  -> ?color:Theme.color -> ?font:Theme.font -> ?align:align -> string -> el

val sub :
  ?at:pt -> ?anchor:anchor -> ?w:float -> ?h:float -> ?opacity:float
  -> ?tw:Tw.t list -> ?key:string -> ?id:string -> ?size:float
  -> ?color:Theme.color -> ?font:Theme.font -> ?align:align -> string -> el
(** [sub] is subtitle-sized text. *)

val txt :
  ?at:pt -> ?anchor:anchor -> ?w:float -> ?h:float -> ?opacity:float
  -> ?tw:Tw.t list -> ?key:string -> ?id:string -> ?size:float
  -> ?color:Theme.color -> ?font:Theme.font -> ?align:align -> ?leading:float
  -> string -> el

val rich :
  ?at:pt -> ?anchor:anchor -> ?w:float -> ?h:float -> ?opacity:float
  -> ?tw:Tw.t list -> ?key:string -> ?id:string -> ?size:float
  -> ?color:Theme.color -> ?font:Theme.font -> ?align:align -> ?leading:float
  -> Markup.run list -> el
(** [rich runs] is styled runs — including inline [`Math]. *)

val quote :
  ?at:pt -> ?anchor:anchor -> ?w:float -> ?h:float -> ?opacity:float
  -> ?tw:Tw.t list -> ?key:string -> ?id:string -> ?size:float
  -> ?color:Theme.color -> ?font:Theme.font -> ?align:align -> ?leading:float
  -> string -> el

val bullets :
  ?frag:bool ->
  ?at:pt -> ?anchor:anchor -> ?w:float -> ?h:float -> ?opacity:float
  -> ?tw:Tw.t list -> ?key:string -> ?id:string -> ?size:float
  -> ?color:Theme.color -> ?font:Theme.font -> ?align:align -> string list
  -> el
(** [bullets items] is a bulleted list.  [~frag:true] reveals the items one
    keypress at a time, Beamer's [\item<+->]: the first is on screen when
    the slide appears, each next item on one press. *)

val bullets_rich :
  ?frag:bool ->
  ?at:pt -> ?anchor:anchor -> ?w:float -> ?h:float -> ?opacity:float
  -> ?tw:Tw.t list -> ?key:string -> ?id:string -> ?size:float
  -> ?color:Theme.color -> ?font:Theme.font -> ?align:align
  -> Markup.run list list -> el
(** [bullets_rich] is {!bullets} with styled items. *)

val code :
  ?lang:string ->
  ?at:pt -> ?anchor:anchor -> ?w:float -> ?h:float -> ?opacity:float
  -> ?tw:Tw.t list -> ?key:string -> ?id:string -> ?size:float
  -> ?align:align -> string -> el
(** [code s] is the preformatted block [s] in mono; [~lang] is carried along
    (syntax highlighting is future work). *)

(** {1 Math} *)

val math :
  ?display:bool ->
  ?at:pt -> ?anchor:anchor -> ?w:float -> ?h:float -> ?opacity:float
  -> ?tw:Tw.t list -> ?key:string -> ?id:string -> ?size:float
  -> ?color:Theme.color -> ?align:align -> string -> el
(** [math s] is the LaTeX source [s], typeset by KaTeX; [~display]
    (default [true]) selects display style.  Inline maths goes through
    {!Markup}'s [`Math] runs inside {!rich} text. *)

(** {1 Media} *)

val image :
  ?fit:[ `Cover | `Contain ] -> ?rounded:float ->
  ?at:pt -> ?anchor:anchor -> ?w:float -> ?h:float -> ?opacity:float
  -> ?tw:Tw.t list -> ?key:string -> ?id:string -> string -> el
(** [image src] shows [src] (an assets path: PNG, JPEG, SVG, GIF, ...).
    [~w]/[~h] size it; with only [~w] the aspect ratio is kept. *)

val video :
  ?autoplay:bool -> ?loop:bool -> ?muted:bool -> ?controls:bool
  -> ?poster:string -> ?rounded:float ->
  ?at:pt -> ?anchor:anchor -> ?w:float -> ?h:float -> ?opacity:float
  -> ?tw:Tw.t list -> ?key:string -> ?id:string -> string -> el
(** [video src] plays [src] (an assets path); [~autoplay] usually wants
    [~muted:true], as browsers require it.  [~poster] is an assets path. *)

(** {1 Diagrams} *)

val diagram :
  ?scale:float ->
  ?at:pt -> ?anchor:anchor -> ?w:float -> ?h:float -> ?opacity:float
  -> ?tw:Tw.t list -> ?key:string -> ?id:string -> Diagram.t -> el
(** [diagram d] is the diagram [d]; [~w] (or [~h]) rescales it. *)

(** {1 Tables} *)

val table :
  ?header:string list ->
  ?at:pt -> ?anchor:anchor -> ?w:float -> ?h:float -> ?opacity:float
  -> ?tw:Tw.t list -> ?key:string -> ?id:string -> ?size:float
  -> string list list -> el
(** [table ~header rows] is the rows [rows] as a styled table;
    [~header] renders a heading row. *)

(** {1 Inline SVG and live channels} *)

val svg :
  ?at:pt -> ?anchor:anchor -> ?opacity:float -> ?tw:Tw.t list
  -> ?id:string -> w:float -> h:float -> string -> el
(** [svg ~w ~h s] embeds the SVG document [s] inline, scaled to the
    [~w] × [~h] box (its own [width]/[height] are overridden).  The
    string is spliced as-is: it must be trusted, generated markup —
    e.g. a figure rendered by the application's own drawing code.
    The degenerate case of a live pane with no channel. *)

(** Live panes and widgets — the slide-facing half of the closed loop;
    the channel is built with {!Live.channel}.  Widgets address their
    channel's inputs by [~wid] (the [id] in {!Live.input}). *)
module Live : sig
  val pane :
    ?at:pt -> ?anchor:anchor -> ?opacity:float -> ?tw:Tw.t list
    -> ?id:string -> ?pick:string -> w:float -> h:float
    -> Live.channel -> el
  (** [pane ~w ~h c] shows channel [c]'s current frame, baked at
      build time and refreshed live over SSE.  [~pick] makes the pane
      itself a 2D picker: clicks and drags arrive as {!Live.Vec2}
      ([pick], x, y), normalized to the pane — “choose the target on
      the figure”.  Panes do not participate in magic-move. *)

  val slider :
    ?at:pt -> ?anchor:anchor -> ?w:float -> ?h:float -> ?opacity:float
    -> ?tw:Tw.t list -> ?id:string -> ?label:string
    -> Live.channel -> wid:string -> min:float -> max:float
    -> ?step:float -> init:float -> unit -> el
  (** [slider c ~wid ~min ~max ~init ()] is a slider steering [c]'s
      [Num (wid, v)] input. *)

  val button :
    ?at:pt -> ?anchor:anchor -> ?w:float -> ?h:float -> ?opacity:float
    -> ?tw:Tw.t list -> ?id:string
    -> Live.channel -> wid:string -> label:string -> unit -> el
  (** [button c ~wid ~label ()] fires [c]'s [Fire wid] on click. *)

  val toggle :
    ?at:pt -> ?anchor:anchor -> ?w:float -> ?h:float -> ?opacity:float
    -> ?tw:Tw.t list -> ?id:string -> ?label:string
    -> Live.channel -> wid:string -> init:bool -> unit -> el
  (** [toggle c ~wid ~init ()] flips between [Num (wid, 0.)] and
      [Num (wid, 1.)]. *)

  val pad :
    ?at:pt -> ?anchor:anchor -> ?w:float -> ?h:float -> ?opacity:float
    -> ?tw:Tw.t list -> ?id:string
    -> Live.channel -> wid:string -> unit -> el
  (** [pad c ~wid ()] is a 2D pad steering [c]'s [Vec2 (wid, x, y)]
      input, normalized to the pad — drags steer continuously. *)
end

(** {1 Placement} *)

val place : ?anchor:anchor -> pt -> el -> el
(** [place ?anchor (x, y) e] puts [e] absolutely at the canvas point
    [(x, y)] — the point its [~anchor] (default [`NW]) sits on, exactly
    like the [?at] of the constructors.  Every element and every
    component can be placed this way; without it, [e] flows. *)

(** {1 Structure} *)

val col :
  ?gap:float -> ?pad:float ->
  ?at:pt -> ?anchor:anchor -> ?w:float -> ?h:float -> ?opacity:float
  -> ?tw:Tw.t list -> ?key:string -> ?id:string -> el list -> el
(** [col els] stacks [els] vertically inside one box; [?gap]/[?pad] set the
    inner spacing.  {!row} is its horizontal counterpart. *)

val row :
  ?gap:float -> ?pad:float ->
  ?at:pt -> ?anchor:anchor -> ?w:float -> ?h:float -> ?opacity:float
  -> ?tw:Tw.t list -> ?key:string -> ?id:string -> el list -> el

val stack :
  ?at:pt -> ?anchor:anchor -> ?w:float -> ?h:float -> ?opacity:float
  -> ?tw:Tw.t list -> ?key:string -> ?id:string -> el list -> el
(** [stack els] layers [els] on top of each other inside one box — the
    overlay counterpart of {!col} and {!row}, e.g. for building up an
    SVG scene incrementally across fragment steps. *)

val gap : float -> el
(** [gap v] is [v] pixels of space in a flow. *)

val empty : el

(** {1 Fragments — overlays, Beamer-style}

    Each slide advances through numbered steps, starting at 1.  Keypresses
    first exhaust a slide's steps, then move to the next slide; arriving on a
    slide always shows step 1.

    - {!pause} bumps the step at which everything after it appears.
    - {!frag e} is [e] appearing one press later, and counts as a pause for
      what follows it.
    - {!from}/ {!only} pin elements to absolute steps.
    - {!steps} and [~frag:true] on {!bullets} reveal lists one item per
      press, first item immediately — Beamer's [\item<+->]. *)

val pause : el

val frag : el -> el

val from : ?until:int -> int -> el -> el
(** [from n e] is [e] visible from step [n] on, until step [~until]. *)

val only : int -> el -> el
(** [only n e] is [e] visible at step [n] only. *)

val steps : el list -> el
(** [steps els] reveals [els] one per keypress; the first is on screen when
    the slide appears. *)
