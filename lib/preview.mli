(** The eyes-free view of a deck: every slide as an ASCII box.

    [Write.dir] writes it to [preview.txt] (served at [/preview] and
    [/preview/N]); the boxes are drawn at true canvas coordinates
    (scaled), so an agent can read off where everything sits without a
    browser.  Warnings from {!Audit} are listed under each slide. *)

val deck : Deck.t -> Audit.t list -> string
(** [deck d diags] is the ASCII rendering of every slide of [d], with the
    matching [diags] listed per slide. *)
