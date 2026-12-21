(** Local serving on cohttp-eio.  Both functions block forever. *)

val deck :
  ?port:int -> ?host:string -> ?open_:bool -> ?assets:string -> ?vendor:string
  -> Deck.t -> unit
(** [deck d] renders [d] and serves it at [host:port] (defaults
    [localhost:8080]).  Assets come from [~assets] (default ["assets"]),
    KaTeX from [~vendor] (default ["vendor"]).  Renders once; use {!run} or
    {!Dev.main} for auto-reloading. *)

val run : ?port:int -> ?host:string -> ?open_:bool -> string -> unit
(** [run dir] serves the directory [dir] written by {!Write.dir}: [/] is
    its [index.html], [/assets/...] and [/vendor/...] are its linked
    subtrees, and [/changed] is a fingerprint of [index.html] that the page
    polls to reload itself. *)

(**
    [run] also serves the artifacts {!Write.dir} produces:
    [/report] (the JSON audit), [/preview] (ASCII of every slide) and
    [/preview/N] (one slide). *)
