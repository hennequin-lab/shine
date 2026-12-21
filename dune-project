(lang dune 3.24)

; NOT 3.25: dune language 3.25 turns on Landlock action sandboxing by
; default on Linux, which (a) breaks windtrap, whose log capture writes
; to <build-dir>/_tests with no override, and (b) refuses (sandbox none)
; for rules it deems sandbox-mandatory.  The raven monorepo stays
; pre-3.25 for the same reason.  Revisit when windtrap grows a log-dir
; override.

(package
 (name shine)
 (synopsis "Presentations as OCaml values, shown in the browser")
 (description
  "A slide DSL rendered with tw (Tailwind v4 in OCaml) into a single \
   self-contained HTML page, served locally by cohttp-eio: fragments, \
   magic-move, videos, and a TikZ-inspired diagram DSL.")
 (depends ocaml dune tw cohttp-eio eio eio_main bos logs fmt cstruct yojson))
