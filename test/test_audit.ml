(* The audit battery: every diagnostic a blind author relies on, as a
   table; plus severity and the clean-deck baseline. *)

open Shine
open Windtrap

let has hay sub =
  let n = String.length sub in
  let found = ref false in
  if n > 0 then
    for i = 0 to String.length hay - n do
      if String.sub hay i n = sub then found := true
    done;
  !found

module S = Slide

let one_slide els = Deck.v [ S.slide els ]
let two_slides a b = Deck.v [ S.slide a; S.slide b ]

(* [msg] is on [slide]'s diagnostics *)
let on_slide diags ~slide msg =
  List.exists (fun (d : Audit.t) ->
      d.Audit.slide = slide && has d.Audit.message msg) diags

(* a name for each row, the substrings its deck must produce, and the
   1-based slide the diagnostic belongs to *)
let rows =
  [
    ( "missing image asset", 1, [ "missing asset" ],
      one_slide [ S.image ~at:(100., 200.) ~w:400. "n/a.png" ] );
    ( "missing video asset", 1, [ "missing asset" ],
      one_slide [ S.video ~at:(64., 64.) ~w:400. "n/a.mp4" ] );
    ( "fragment never visible", 1, [ "never visible" ],
      one_slide
        [ S.bullets ~frag:true [ "one"; "two" ]; S.pause; S.from ~until:2 4 (S.txt "x") ] );
    ( "presses that change nothing", 1, [ "change nothing" ],
      one_slide
        [ S.bullets ~frag:true [ "one"; "two" ]; S.pause; S.from ~until:2 4 (S.txt "x") ] );
    ( "autoplaying unmuted video", 1, [ "unmuted" ],
      one_slide [ S.video ~at:(64., 64.) ~w:400. ~autoplay:true "n/a.mp4" ] );
    ( "element beyond the canvas", 1, [ "beyond the canvas" ],
      one_slide [ S.image ~at:(1800., 100.) ~w:400. "a.png" ] );
    ( "absolute elements overlapping", 1, [ "overlaps" ],
      one_slide
        [
          S.image ~at:(100., 100.) ~w:400. "b.png";
          S.image ~at:(150., 120.) ~w:400. "c.png";
        ] );
    ( "magic-move key with no neighbour", 1, [ "never morphs" ],
      two_slides
        [ S.image ~at:(0., 0.) ~w:100. ~key:"k" "a.png" ]
        [ S.txt "nothing keyed" ] );
    ( "empty slide", 2, [ "empty" ],
      two_slides [ S.txt "content" ] [] );
    ( "unresolved reference", 1, [ "unresolved reference" ],
      one_slide [ S.rich [ `S "see "; `Ref "nope" ] ] );
    ( "low-contrast text", 1, [ "low contrast" ],
      one_slide [ S.txt ~color:(Theme.color "#0d0d0d") "dim" ] );
    ( "diagram node too small for its text", 1, [ "text needs about" ],
      one_slide
        [
          S.diagram
            (Diagram.draw
               [ Diagram.node ~at:(100., 100.) ~w:30. ~h:10. (Diagram.txt "a long label") ]);
        ] );
    ( "flow content taller than the slide", 1, [ "flow content" ],
      one_slide
        [ S.bullets (List.init 40 (fun i -> Printf.sprintf "bullet %d" i)) ] );
  ]

let battery =
  group "the audit battery"
    [
      cases "every diagnostic fires on its broken deck" ~id:(fun (n, _, _, _) -> n)
        rows
        (fun (_, slide, subs, deck) ->
           let diags = Audit.deck ~assets:"no-such-dir" deck in
           List.iter (fun sub ->
               is_true (on_slide diags ~slide sub) ~msg:sub) subs);
    ]

let severities =
  group "severity"
    [
      test "missing assets are errors; empty slides are warnings" (fun () ->
          let diags =
            Audit.deck ~assets:"no-such-dir"
              (two_slides [ S.image ~at:(0., 0.) ~w:10. "x.png" ] [])
          in
          let missing = List.find (fun d -> has d.Audit.message "missing asset") diags in
          let empty = List.find (fun d -> has d.Audit.message "empty") diags in
          is_true (missing.Audit.severity = `Error);
          is_true (empty.Audit.severity = `Warning));
    ]

let clean =
  group "clean decks"
    [
      test "a well-formed deck audits to nothing" (fun () ->
          let deck =
            Deck.v
              [
                S.slide ~title:"t"
                  [
                    S.h1 "ok";
                    S.bullets [ "a"; "b" ];
                    S.math {tex|a^2+b^2=c^2|tex};
                    S.diagram
                      (Diagram.draw
                         [ Diagram.node ~at:(200., 100.) (Diagram.txt "n") ]);
                    Components.eq {tex|E = mc^2|tex};
                  ];
              ]
          in
          let diags = Audit.deck ~assets:"no-such-dir" deck in
          is_true (diags = []) ~msg:(String.concat "; " (List.map (fun (d : Audit.t) ->
              Printf.sprintf "s%d: %s" d.Audit.slide d.Audit.message) diags)));
      test "Slide.stack layers and step-disjoint Slide.only boxes audit cleanly" (fun () ->
          let deck =
            Deck.v
              [
                S.slide ~title:"layered svg build"
                  [
                    S.stack ~at:(460., 560.) ~anchor:`Center ~w:700. ~h:540.
                      [
                        S.steps
                          [
                            S.svg ~w:700. ~h:540. "<svg viewBox=\"0 0 10 10\"></svg>";
                            S.svg ~w:700. ~h:540. "<svg viewBox=\"0 0 10 10\"></svg>";
                            S.svg ~w:700. ~h:540. "<svg viewBox=\"0 0 10 10\"></svg>";
                          ];
                      ];
                    S.only 1 (S.txt ~at:(1140., 450.) ~w:680. "Step 1 caption");
                    S.only 2 (S.txt ~at:(1140., 450.) ~w:680. "Step 2 caption");
                    S.from 3 (S.txt ~at:(1140., 450.) ~w:680. "Step 3 caption");
                  ];
              ]
          in
          let diags = Audit.deck ~assets:"no-such-dir" deck in
          is_true (diags = []) ~msg:(String.concat "; " (List.map (fun (d : Audit.t) ->
              Printf.sprintf "s%d: %s" d.Audit.slide d.Audit.message) diags)));
    ]

let () = exit (run "shine-audit" [ battery; severities; clean ])
