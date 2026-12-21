(** The taste file: every design constant lives here.

    There is no theming framework — you are the theme.  Edit these values,
    rebuild, and the whole deck follows.  Colours are CSS colour expressions,
    sizes are pixels on the {{!canvas}logical canvas}, and the motion values
    drive the deck runtime. *)

type color = private string
(** A CSS colour expression, e.g. ["#58a6ff"] or ["oklch(0.7 0.1 250)"]. *)

type font = private string
(** A CSS [font-family] value. *)

val color : string -> color
(** [color s] is [s] taken as any CSS colour expression. *)

val font : ?backups:string -> string -> font
(** [font ~backups f] is the family [f] with fallbacks [backups] (default
    ["sans-serif"]). *)

val canvas : float * float
(** [canvas] is the logical slide size [(width, height)].  All positions and
    sizes in the DSL are in these units; the browser scales the canvas to fit
    the viewport. *)

(** {1 Palette} *)

val bg : color
(** Slide background. *)

val fg : color
(** Main text colour. *)

val muted : color
(** Secondary text and captions. *)

val accent : color
(** Highlights and emphasis. *)

val accent2 : color
(** A second accent, for contrast against {!accent}. *)

val ok : color
val warn : color
(** Status colours. *)

(** {1 Diagram palette} *)

val edge : color
(** Default edge and line colour. *)

val node_fill : color
(** Default node background. *)

val node_stroke : color
(** Default node outline. *)

val grid : color
(** Grid and ruler lines. *)

(** {1 Typography} *)

val sans : font
val serif : font
val mono : font
(** The three families; every [?font] option takes one of these. *)

val h1_size : float
val h2_size : float
val sub_size : float
val body_size : float
val small_size : float
val code_size : float
(** Type scale, in canvas pixels. *)

val leading : float
(** Line-height multiplier for body text. *)

(** {1 Layout} *)

val pad : float
(** Default slide padding. *)

val flow_gap : float
(** Gap between flowed elements. *)

(** {1 Motion} *)

val fade_ms : int
(** Crossfade between slides, in milliseconds. *)

val frag_ms : int
(** Fragment fade-in, in milliseconds. *)

val morph_ms : int
(** Magic-move morph, in milliseconds. *)

val ease : string
(** The CSS [transition-timing-function] for fades and morphs. *)
