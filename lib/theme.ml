(** The taste file.  See {!Theme} — edit freely. *)

type color = string
type font = string

let color (s : string) : color = s
let font ?(backups = "sans-serif") (f : string) : font =
  Printf.sprintf "%s, %s" f backups

let canvas = (1920., 1080.)

(* Palette: black stage, light grey text, one warm orange accent.
   This is the owner's taste — edit freely, the deck follows. *)
let bg : color = "#000000"
let fg : color = "#d0d0d0"
let muted : color = "#8a8a8a"
let accent : color = "#f97316"
let accent2 : color = "#58a6ff"
let ok : color = "#3fb950"
let warn : color = "#e3b341"

let edge : color = "#8a8a8a"
let node_fill : color = "#141414"
let node_stroke : color = "#8a8a8a"
let grid : color = "#1c1c1c"

(* Families available on this system (fc-list); swap for bundled webfonts at
   will — see the plan's M7. *)
let sans : font = font ~backups:"sans-serif" "CMU Bright"
let serif : font = font ~backups:"serif" "CMU Bright"
let mono : font = font ~backups:"monospace" "CMU Typewriter Text"

let h1_size = 56.
let h2_size = 42.
let sub_size = 30.
let body_size = 34.
let small_size = 24.
let code_size = 28.

let leading = 1.45

let pad = 96.
let flow_gap = 28.

let fade_ms = 350
let frag_ms = 250
let morph_ms = 600
let ease = "cubic-bezier(0.4, 0.0, 0.2, 1)"
