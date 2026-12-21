(** The dev loop: edit slides, save, watch the browser update.

    [main action] is the entry point of a deck executable.  In {i parent}
    mode it runs [dune build --watch] on [~target] (disable with
    [~dune:false] if you run your own watcher), re-runs itself — in {i
    child} mode, where [action ~dist ~assets] regenerates [~dist] — whenever
    the build changes, and serves [~dist] with auto-reload as {!Serve.run}
    does.  Child mode is selected by the [SHINE_DEV_CHILD] environment
    variable, which also carries the parent's [~dist]/[~assets] (defaults
    ["_dist"]/["assets"]).  [~target] defaults to the executable's own dune
    target when discoverable. *)

val main :
  ?port:int -> ?host:string -> ?dist:string -> ?assets:string -> ?target:string
  -> ?dune:bool -> ?interval_ms:int
  -> (dist:string -> assets:string -> unit) -> unit

(**
    The executable plays its three roles through internal argv flags
    ([--shine-serve], [--shine-child]); the [SHINE_DEV_CHILD] environment
    variables select the renderer from outside. *)
