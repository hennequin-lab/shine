(* The component zoo: numbering and cross-references, tables, and the
   stable shine-* class contract every piece emits. *)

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

let html slides = Render.html (Deck.v ~title:"zoo" slides)

let numbering =
  group "numbering and references"
    [
      test "eq, figure and slide numbers resolve, forward and back" (fun () ->
          let deck =
            Components.number
            @@ Deck.v
                 [
                   Components.slide ~label:"s:a" [ Components.eq ~label:"eq:x" "a+b" ];
                   Slide.slide
                     [ Slide.rich
                         [ `S "see "; `Ref "eq:x"; `S " ahead: "; `Ref "fig:y";
                           `S " here: "; `Ref "s:a" ] ];
                   Slide.slide [ Components.figure ~label:"fig:y" ~w:100. "n/a.png" ];
                 ]
          in
          let h = Render.html deck in
          contains ~sub:"(1)" h;
          contains ~sub:"Figure 1" h;
          contains ~sub:"slide 1" h);

      test "unresolved refs keep their key and are flagged" (fun () ->
          let deck =
            Components.number
            @@ Deck.v [ Slide.slide [ Slide.rich [ `Ref "nope" ] ] ]
          in
          let h = Render.html deck in
          contains ~sub:{|data-ref="nope"|} h;
          let diags = Audit.deck ~assets:"no-such-dir" deck in
          is_true
            (List.exists (fun (d : Audit.t) -> has d.Audit.message "unresolved reference")
               diags));
    ]

let tables =
  group "tables"
    [
      test "header and cells render as a styled table" (fun () ->
          let h =
            html
              [
                Slide.slide
                  [ Slide.table ~header:[ "a"; "b" ] [ [ "1"; "2" ]; [ "3"; "4" ] ] ];
              ]
          in
          contains ~sub:"shine-table" h;
          contains ~sub:"<th" h;
          contains ~sub:"<td" h);
    ]

(* each zoo piece with the class contract it must keep: agents and the
   stylesheet in render.ml both rely on these names *)
let zoo_rows =
  let open Components in
  [
    ("theorem", theorem ~name:"Bayes" [ `S "P(A|B)" ], [ "shine-theorem"; "Theorem"; "Bayes" ]);
    ("definition", definition [ `S "x" ], [ "shine-theorem"; "Definition" ]);
    ("lemma", lemma [ `S "x" ], [ "Lemma" ]);
    ("corollary", corollary [ `S "x" ], [ "Corollary" ]);
    ("remark", remark [ `S "x" ], [ "Remark" ]);
    ("eq", eq {tex|a+b|tex}, [ "shine-eq"; "shine-math" ]);
    ( "eq ~where", eq ~where:[ `S "where τ is a time constant" ] {tex|\tau\dot v = -v|tex},
      [ "shine-eq-where"; "where τ is a time constant" ] );
    ( "derivation",
      derivation [ ("a = b", None); ("c = d", Some 2) ],
      [ "shine-derivation"; "shine-deriv-line"; {|data-step="2"|} ] );
    ( "algorithm",
      algorithm ~hl:[ 2 ] [ ("x ← 1", None); ("x ← x + 1", Some 3) ],
      [ "shine-algorithm"; "shine-alg-hl" ] );
    ("callout warn", callout ~kind:`Warn [ `S "careful" ], [ "shine-callout"; "shine-callout-warn" ]);
    ("callout ok", callout ~kind:`Ok [ `S "fine" ], [ "shine-callout"; "shine-callout-ok" ]);
    ("stat", stat ~label:"acc" "97%", [ "shine-stat"; "acc"; "97%" ]);
    ( "quotation",
      quotation ~author:"Twain" [ `S "reports of my death" ],
      [ "shine-quotation"; "shine-quotation-attr"; "Twain" ] );
    ("bibliography", bibliography [ [ `S "Hennequin et al, PRE 2010" ] ], [ "shine-bibliography" ]);
    ("citation", ref "Hennequin et al, PRE 2010", [ "shine-cite"; "[ Hennequin et al, PRE 2010 ]" ]);
    ("person", person ~name:"A" "face.jpg", [ "shine-person"; "shine-face"; "shine-face-name" ]);
    ("agenda", agenda ~current:1 [ "intro"; "methods" ], [ "shine-agenda"; "methods" ]);
    ("section", section ~sub:"three" "Part I", [ "shine-section"; "Part I"; "three" ]);
    ( "columns",
      columns [ (0.5, [ Slide.txt "left column" ]); (0.5, [ Slide.txt "right column" ]) ],
      [ "left column"; "right column" ] );
    ( "compare",
      compare ~left_label:"before" ~right_label:"after"
        [ Slide.txt "l" ] [ Slide.txt "r" ],
      [ "shine-compare-box"; "before"; "after" ] );
    ( "filmstrip",
      filmstrip ~w:1000. [ "a.png"; "b.png" ],
      [ {|src="/assets/a.png"|}; {|src="/assets/b.png"|} ] );
  ]

let zoo =
  group "the zoo"
    [
      cases "every component emits its class contract" ~id:(fun (n, _, _) -> n)
        zoo_rows
        (fun (_, el, subs) ->
           let h = html [ Slide.slide [ el ] ] in
           List.iter (fun s -> contains ~sub:s h) subs);

      test "title_slide and thanks" (fun () ->
          let h =
            Render.html
              (Deck.v ~title:"zoo"
                 [ Components.title_slide ~author:"Me" ~venue:"CMU" "My talk"; Components.thanks () ])
          in
          contains ~sub:"My talk" h;
          contains ~sub:"Me" h;
          contains ~sub:"CMU" h;
          contains ~sub:"Thanks!" h);
    ]

let () = exit (run "shine-components" [ numbering; tables; zoo ])
