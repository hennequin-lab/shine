(** Live channels — closed-loop interaction between slides and the
    application's own code (PLAN.md §10).

    A channel is ordinary OCaml state owned by the deck program: inputs
    from the slides fold it, [render] turns it into an SVG document,
    and shine streams that document into every pane that watches the
    channel.  The numerics and the rendering live here, in the
    application — shine only transports strings and inputs, and takes
    no dependency on any numerical stack.

    A small example — a counter the audience can bump:

    {[
      let counter =
        Live.channel ~id:"counter" ~state:0
          ~on_input:(fun n -> function
            | Live.Fire "inc" -> n + 1
            | Live.Num ("scale", v) -> int_of_float v
            | _ -> n)
          ~render:(fun n ->
            Printf.sprintf "<svg xmlns=…>…<text>%d</text>…</svg>" n)
          ()
    ]}

    and on a slide:

    {[
      Slide.Live.pane ~w:600. ~h:400. counter;
      Slide.Live.button counter ~wid:"inc" "bump";
      Slide.Live.slider counter ~wid:"scale" ~label:"value"
        ~min:0. ~max:100. ~init:0. ()
    ]} *)

type input =
  | Num of string * float  (** a slider's [wid] and its value *)
  | Vec2 of string * float * float
  (** a pad's or pane-pick's [wid], with x and y normalized to the box,
      in [0..1] *)
  | Fire of string  (** a button press or toggle flip, by [wid] *)

type channel
(** A live channel: application state folded by inputs, rendered to SVG.
    Abstract — build one with {!channel}. *)

val channel :
  id:string ->
  state:'s ->
  on_input:('s -> input -> 's) ->
  ?tick:float * ('s -> 's) ->
  render:('s -> string) ->
  unit ->
  channel
(** [channel ~id ~state ~on_input ?tick ~render ()] is the live channel
    [id].  [on_input] folds one widget input at a time; [tick], when
    given as (seconds, step), advances the state by [step] every
    [seconds] while anyone is watching — how dynamics play out on
    screen; [render] turns a state into a complete SVG document
    (embedded inline, so it must be trusted, generated markup).

    The initial frame is [render state], computed once at construction
    and baked into the deck — the artifact stays byte-deterministic.
    Constructing a channel registers it in this process: the process
    that builds the deck hosts the engine ({!Dev}'s renderer child in
    development, the server at delivery).  Two channels with one [id]
    is the later one. *)

val id : channel -> string
(** [id c] is the channel's id — what panes and widgets address. *)

val baked : channel -> string
(** [baked c] is the initial frame, as carried by the artifact. *)

val registered : unit -> channel list
(** [registered ()] is every channel constructed in this process, by
    id — the engine serves these, and {!Audit} checks them against the
    deck's panes and widgets. *)

(** {1 Engine operations}

    These drive a channel's state; the deck program itself rarely calls
    them — the server does, on every input and tick. *)

val apply : channel -> input -> unit
(** [apply c x] folds one input into [c]'s state. *)

val step : channel -> unit
(** [step c] advances [c] by one tick, if it has one. *)

val frame : channel -> string
(** [frame c] renders [c]'s current state. *)

val tick_period : channel -> float option
(** [tick_period c] is the tick interval in seconds, if any. *)
