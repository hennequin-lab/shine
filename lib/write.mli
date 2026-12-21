(** A deck written to a directory: the artifact {!Serve.run} presents, and
    the artifact {!Dev} keeps fresh. *)

val dir : ?assets:string -> ?vendor:string -> dir:string -> Deck.t -> unit
(** [dir ~assets ~vendor dir d] renders [d] to [dir]/index.html and links
    [assets] (default ["assets"]) at [dir]/assets and the KaTeX bundle
    [vendor] (default ["vendor"]) at [dir]/vendor, making [dir]
    self-contained.  An existing [dir] is replaced. *)

(**
    [dir] also audits the deck: the outcome is printed as a status line,
    written to [dir]/report.json (served at [/report] by {!Serve.run}),
    and [dir]/preview.txt holds the ASCII rendering ({!Preview}, served
    at [/preview] and [/preview/N]).  With [SHINE_STRICT=1] in the
    environment, diagnostics make the renderer exit 1, which the dev loop
    reports. *)
