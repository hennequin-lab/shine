(** Inline rich-text runs, shared by slide text and diagram labels.

    The constructors are ordinary polymorphic-variant tags, so no [open] is
    needed:

    {[
      Slide.rich [ `S "with "; `B "bold"; `Code "and code" ]
    ]} *)

type run =
  [ `S of string  (** plain text *)
  | `B of string  (** bold *)
  | `I of string  (** italic *)
  | `Code of string  (** inline code: mono, accent-coloured *)
  | `Colored of Theme.color * string  (** explicitly coloured text *)
  | `Math of string  (** inline maths, as KaTeX LaTeX source *)
  | `Cite of string
  (** a citation: free text rendered as ["[ … ]"] in muted, smaller type *)
  | `Ref of string
  (** a cross-reference to a labelled component ([Components.eq],
      [Components.figure], [Components.slide]); the render pipeline
      resolves it to ["(n)"] / ["Figure n"] / ["slide n"].  Unresolved
      references print [?] and {!Audit} warns. *)
  | `Br  (** a line break *)
  ]

val runs_html : run list -> Tw_html.t list
(** [runs_html runs] is the HTML for [runs] — the same rendering
    {!Slide.rich} and diagram nodes use, including the [`Math] spans the
    page runtime typesets with KaTeX. *)
