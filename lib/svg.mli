(** {!Diagram} to inline SVG.  Used by {!Render}; not part of the authoring
    API. *)

val render : ?w:float -> Repr.diagram -> Tw_html.t
(** [render ~w d] is [d] as an [<svg>] element, [~w] rescaling it to that
    width (default: its natural width, {!extent}).  Arrowhead [<marker>]
    definitions are included; node text with [`Math] runs goes through
    [<foreignObject>] for KaTeX to typeset. *)

val extent : Repr.diagram -> float * float
(** [extent d] is the natural size of [d] — what {!Diagram.size} reports. *)
