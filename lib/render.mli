(** {!Deck} to a self-contained HTML document. *)

val page : Deck.t -> Tw_html.page
(** [page d] is [d] as a {!Tw_html.page}: the HTML document — every slide,
    the embedded runtime, the KaTeX wiring — plus exactly the CSS its
    utilities need. *)

val html : Deck.t -> string
(** [html d] is [page d] as a string: doctype, CSS inlined, JS embedded. *)
