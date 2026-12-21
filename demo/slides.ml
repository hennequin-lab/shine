(* The showcase deck's entry point: edit [presentation.ml], save, and
   watch the browser update (Dev.main spawns [dune build --watch],
   re-renders on every rebuild, and serves the result with
   auto-reload).

   The watch target is the whole demo/ directory, so the sibling deck
   (lorenz.ml, the live-channel demo) hot-reloads too when this loop
   is the tree's watch server. *)

let () =
  Shine.Dev.main ~target:"./demo/" ~port:8765
    (fun ~dist ~assets ->
      Shine.Write.dir ~dir:dist ~assets Presentation.deck)