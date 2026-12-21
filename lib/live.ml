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
  (** a pad's or pane-pick's [wid], with x and y normalized to the
      box, in [0..1] *)
  | Fire of string  (** a button press or toggle flip, by [wid] *)

(* The channel is a small stateful actor.  Its state is existential —
   the engine ({!Livecore}, inside the library) never sees it, only the
   [apply]/[step]/[frame] operations below — and guarded by a mutex so
   one computation runs at a time per channel. *)
type 's core =
  { id : string
  ; baked : string  (* render state, computed once here *)
  ; mutable state : 's
  ; on_input : 's -> input -> 's
  ; tick : (float * ('s -> 's)) option
  ; render : 's -> string
  ; mu : Mutex.t
  }

type impl = Impl : 's core -> impl

type channel = impl

let registry : (string, channel) Hashtbl.t = Hashtbl.create 8

let channel ~id ~state ~on_input ?tick ~render () =
  let impl =
    Impl
      { id
      ; baked = render state
      ; state
      ; on_input
      ; tick
      ; render
      ; mu = Mutex.create ()
      }
  in
  Hashtbl.replace registry id impl;
  impl

let id (Impl i) = i.id

(** [baked c] is [render state] at construction — the frame the
    artifact carries; runtime frames travel outside the artifact. *)
let baked (Impl i) = i.baked

(** [registered ()] is every channel constructed in this process, by
    id — the engine serves these, and {!Audit} checks them against the
    deck's panes and widgets. *)
let registered () =
  Hashtbl.fold (fun _ c acc -> c :: acc) registry []
  |> List.sort (fun a b -> compare (id a) (id b))

(* ------------------------------------------------------------------ *)
(* Engine-facing operations (shine's own server; harmless to leave
   public — they are the whole point of a channel) *)

let with_lock (i : 's core) f =
  Mutex.lock i.mu;
  match f () with
  | x -> Mutex.unlock i.mu; x
  | exception e -> Mutex.unlock i.mu; raise e

(** [apply c x] folds one input into [c]'s state. *)
let apply (Impl i) x = with_lock i (fun () -> i.state <- i.on_input i.state x)

(** [step c] advances [c] by one tick, if it has one. *)
let step (Impl i) = match i.tick with
  | None -> ()
  | Some (_, f) -> with_lock i (fun () -> i.state <- f i.state)

(** [frame c] renders [c]'s current state. *)
let frame (Impl i) = with_lock i (fun () -> i.render i.state)

(** [tick_period c] is the tick interval in seconds, if any. *)
let tick_period (Impl i) = Option.map fst i.tick
