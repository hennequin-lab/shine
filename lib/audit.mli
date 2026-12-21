(** Build-time diagnostics — the checks a blind author needs.

    [Audit.deck] runs at every render: {!Write.dir} prints the outcome as a
    status line, writes it to [report.json] (served at [/report]), and
    [SHINE_STRICT=1] makes the renderer exit non-zero when anything is
    found.  Each diagnostic names the slide and carries the numbers an
    agent needs to act on. *)

type severity = [ `Error | `Warning ]

type t =
  { slide : int  (** 1-based; [0] is the whole deck *)
  ; severity : severity
  ; message : string
  }

val deck : assets:string -> Deck.t -> t list
(** [deck ~assets d] are [d]'s diagnostics, in slide order.  [assets] is
    the directory [~src] paths resolve against; nothing but svg headers is
    read (for aspect ratios).

    Checked: missing assets (images, videos, posters, image backgrounds);
    absolute elements off the canvas or overlapping each other or the
    flowed content; flow content taller than the slide; fragments that can
    never appear and keypresses that change nothing; magic-move keys with
    no counterpart on a neighbouring slide; autoplaying unmuted video;
    low-contrast text; diagram nodes whose text does not fit; empty
    slides. *)
