(** The component zoo: standard academic-presentation pieces, built from
    the core primitives.

    Components emit stable [shine-*] classes; all their styling lives in
    one place ([Render]'s stylesheet, under the component banner) — tune
    the look there once, every use follows.  Every component takes
    [?at]/[?anchor] like the core elements — give a canvas point and it
    is placed absolutely; omit them and it flows
    ({{!Slide.place} Slide.place} repositions any already-built
    element).  Numbered pieces take
    [~label]s and are referenced inline with Markup's [`Ref] runs;
    {{!number} numbering} is automatic and deck-wide, so labels stay
    correct as slides move. *)

(** {1 Cross-referenced pieces} *)

val eq : ?at:Slide.pt -> ?anchor:Slide.anchor -> ?label:string -> ?where:Markup.run list -> string -> Slide.el
(** [eq src] is display maths, centred — the usual one-or-two-per-slide
    form.  [~where runs] adds the annotation line under it (["where τ is
    …"]); [~label] additionally opts into deck-wide [(n)] numbering,
    which most talks will not need. *)

val figure : ?at:Slide.pt -> ?anchor:Slide.anchor ->
  ?label:string -> ?caption:Markup.run list -> w:float -> string -> Slide.el
(** [figure ~w src] is the image [src] ~w wide with a caption line
    (["Figure n: …"] when labelled, plain [~caption] otherwise). *)

val slide :
  ?label:string -> ?title:string -> ?sub:string -> ?bg:Slide.bg
  -> ?notes:string -> ?pad:float -> Slide.el list -> Slide.slide
(** [Slide.slide], plus a [~label] that [`Ref]s resolve to ["slide n"]. *)

(** Inline references: [rich [ `S "see "; `Ref "fig:overview" ]].  Formats:
    equations ["(n)"], figures ["Figure n"], slides ["slide n"].  Label
    spaces are yours — keep them distinct, e.g. ["eq:main"],
    ["fig:overview"], ["s:method"]. *)

val number : Deck.t -> Deck.t
(** [number d] resolves every [`Ref] against the deck's labels, in
    document order.  Called automatically by the render pipeline; it is
    idempotent, so calling it first (as {!Write.dir} does) just makes
    audit and preview see resolved numbers. *)

(** {1 Academic blocks} *)

val derivation : ?at:Slide.pt -> ?anchor:Slide.anchor -> (string * int option) list -> Slide.el
(** [derivation lines] is a step-revealed derivation: each line is
    display maths, appearing at its [Some step] (the first is on screen
    from the start). *)

val theorem : ?at:Slide.pt -> ?anchor:Slide.anchor -> ?name:string -> Markup.run list -> Slide.el
val definition : ?at:Slide.pt -> ?anchor:Slide.anchor -> ?name:string -> Markup.run list -> Slide.el
val lemma : ?at:Slide.pt -> ?anchor:Slide.anchor -> ?name:string -> Markup.run list -> Slide.el
val corollary : ?at:Slide.pt -> ?anchor:Slide.anchor -> ?name:string -> Markup.run list -> Slide.el
val remark : ?at:Slide.pt -> ?anchor:Slide.anchor -> ?name:string -> Markup.run list -> Slide.el
(** [theorem ~name runs] is the classic labelled block: accent rule on
    the left, kind and name in the accent colour, statement below. *)

val quotation : ?at:Slide.pt -> ?anchor:Slide.anchor ->
  ?author:string -> ?source:string -> Markup.run list -> Slide.el
(** [quotation runs] is large serif italics with an optional attribution
    line. *)

val algorithm : ?at:Slide.pt -> ?anchor:Slide.anchor -> ?hl:int list -> (string * int option) list -> Slide.el
(** [algorithm lines] is a mono block; each line is [(text, Some step)]
    to appear at that step, or [(text, None)] to be always visible;
    [~hl] colours the given line numbers in the accent. *)

val bibliography : ?at:Slide.pt -> ?anchor:Slide.anchor -> Markup.run list list -> Slide.el
(** [bibliography refs] is a small muted reference list. *)

(** {1 Structure} *)

val columns : ?at:Slide.pt -> ?anchor:Slide.anchor -> ?gap:float -> (float * Slide.el list) list -> Slide.el
(** [columns cols] lays the groups side by side across the slide, their
    widths proportional to the given weights. *)

val section : ?at:Slide.pt -> ?anchor:Slide.anchor -> ?sub:string -> string -> Slide.el
(** [section title] is a big centred divider. *)

val agenda : ?at:Slide.pt -> ?anchor:Slide.anchor -> ?current:int -> string list -> Slide.el
(** [agenda ~current items] is a numbered roadmap; item [~current] is
    accented. *)

val filmstrip : ?at:Slide.pt -> ?anchor:Slide.anchor -> ?gap:float -> w:float -> string list -> Slide.el
(** [filmstrip ~w srcs] is the images [srcs] in one row of equal
    width. *)

val compare : ?at:Slide.pt -> ?anchor:Slide.anchor ->
  ?left_label:string -> ?right_label:string -> Slide.el list -> Slide.el list -> Slide.el
(** [compare l r] is two boxed columns, for before/after layouts. *)

(** {1 Callouts and stats} *)

val callout : ?at:Slide.pt -> ?anchor:Slide.anchor -> ?kind:[ `Info | `Warn | `Ok ] -> Markup.run list -> Slide.el
(** [callout ~kind runs] is a bordered note box; border follows the
    kind ([`Info] accent, [`Warn] warning, [`Ok] green). *)

val stat : ?at:Slide.pt -> ?anchor:Slide.anchor -> label:string -> string -> Slide.el
(** [stat ~label value] is a huge accent number with a small label
    under it. *)

(** {1 Citations and people} *)

val ref : ?at:Slide.pt -> ?anchor:Slide.anchor -> string -> Slide.el
(** [ref text] is the free text shown as ["[ text ]"] — darker grey,
    smaller font; the slide-corner citation.  Inline, Markup's [`Cite]
    run does the same inside any rich text. *)

val person :
  ?size:float -> ?name:string -> ?at:Slide.pt -> ?anchor:Slide.anchor
  -> string -> Slide.el
(** [person ~size ~name src] is the face [src] (a PNG or JPEG asset) in
    a circular vignette, [~name] optionally under it. *)

val people :
  ?size:float -> ?gap:float -> ?at:Slide.pt -> ?anchor:Slide.anchor
  -> (string * string option) list -> Slide.el
(** [people persons] is a row of {!person}s — the collaborators line-up. *)

(** {1 Whole slides} *)

val title_slide :
  ?author:string -> ?venue:string -> ?date:string -> string -> Slide.slide

val thanks : ?contact:string -> unit -> Slide.slide
(** [thanks ~contact ()] closes the deck. *)
