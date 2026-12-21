(** A deck: slides plus document chrome. *)

type t = Repr.deck
(** The representation lives in the internal [Repr] module (not
    user-visible); treat [t] as abstract. *)

val v : ?title:string -> ?author:string -> Slide.slide list -> t
(** [v ~title ~author slides] is the deck [slides]; [~title] is the
    browser-tab title. *)
