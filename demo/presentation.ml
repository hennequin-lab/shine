(* The demo deck: one slide per feature family, grown alongside the
   implementation. *)

open Shine

let arch =
  let module D = Diagram in
  D.draw ~w:900. ~h:500.
    [
      D.grid ~step:50. (0., 0.) (900., 500.);
      D.node ~name:"db" ~at:(100., 80.) ~w:170. ~h:64. ~shape:`Rounded
        ~fill:Theme.accent (D.txt "Database");
      D.node ~name:"api" ~at:(400., 80.) ~w:170. ~h:64. ~shape:`Rounded
        ~stroke:Theme.fg (D.txt "API");
      D.node ~name:"f" ~at:(720., 90.) ~shape:`Circle
        (D.rich [ `Math "f(x)" ]);
      D.edge ~head:`Arrow ~label:"SQL" (D.port "db" `E) (D.port "api" `W);
      D.edge ~head:`Arrow ~label:"λ" (D.port "api" `E) (D.port "f" `W);
      D.edge ~head:`Open ~dashed:true ~curve:0.3
        (D.port "api" `S) (D.shift 0. 190. (D.port "api" `S));
      D.label ~at:(450., 330.) ~color:Theme.muted "requests / s";
    ]

let deck =
  let open Slide in
  Deck.v ~title:"Shine" ~author:"demo"
    [
      slide ~time:1.0
        ~notes:"welcome; mention the tool is open-source and browser-based"
        ~bg:(Bg.gradient Theme.bg (Theme.color "#101010"))
        [
          h1 ~anchor:`Center ~size:120. "Shine";
          sub ~align:`Center "presentations as OCaml values, served hot";
        ];

      slide ~title:"Fragments" ~sub:"Beamer-style overlays" ~time:2.5
        ~notes:"the overlay semantics match Beamer exactly; press space to advance"
        [
          bullets ~frag:true
            [ "first item, on screen immediately"; "one press later"; "another" ];
          pause;
          rich [ `S "styled "; `B "bold"; `S " and "; `Code "code" ];
          steps [ txt "steps: this one..."; txt "...then that one" ];
          only 6 (txt "only on step 6");
        ];

      slide ~title:"Media" ~time:2.0
        ~notes:"the video autoplays muted; seeking works via HTTP Range (206)"
        ~bg:(Bg.image ~dim:0.4 "cover.svg")
        [
          image ~at:(64., 240.) ~w:520. ~rounded:8. "chart.svg";
          video ~at:(640., 240.) ~w:800. ~autoplay:true ~muted:true ~loop:true "demo.mp4";
          only 2 (txt ~at:(64., 990.) ~size:Theme.small_size "a caption");
        ];

      slide ~title:"Maths" ~time:2.0
        ~notes:"membrane equation; the where-line defines terms"
        [
          Components.eq
            ~where:
              [
                `S "where "; `Math {tex|\tau_m|tex};
                `S " is the membrane time constant and "; `Math {tex|R|tex};
                `S " the input resistance";
              ]
            {tex|\tau_m \dot{V} = -(V - V_\mathrm{rest}) + R\,I(t)|tex};
          pause;
          rich
            [
              `S "and inline: "; `Math {tex|e^{i\pi} + 1 = 0|tex}; `S "  ";
              `Cite "Hennequin et al, PRE 2010";
            ];
          Components.ref ~at:(96., 1000.)
            "Hennequin, McKane, Packman & Schlicht, PRE 82 041911 (2010)";
        ];

      slide ~title:"Diagrams" ~time:2.5
        ~notes:"the port syntax follows TikZ; edges trim to node boundaries"
        [ diagram ~at:(510., 240.) arch ];

      slide ~title:"Magic move" ~sub:"the same element, one keypress later" ~time:1.5
        ~notes:"watch the chip morph — FLIP animation on the shared key"
        [
          image ~at:(760., 280.) ~w:400. ~key:"chip" "chip.svg";
          txt ~at:(760., 800.) ~size:24. ~color:Theme.muted ~key:"lbl"
            "the SH-1 processor";
        ];

      slide ~title:"Magic move" ~sub:"the same element, one keypress later" ~time:1.5
        [
          image ~at:(96., 560.) ~w:180. ~key:"chip" "chip.svg";
          txt ~at:(320., 572.) ~size:24. ~color:Theme.muted ~key:"lbl"
            "the SH-1 processor";
          bullets
            [
              "shared ~key across consecutive slides";
              "position and size morph through the crossfade";
              "text, images, videos, whole diagrams — anything keyed";
            ];
        ];

      slide ~title:"Theorem & derivation" ~sub:"the component zoo" ~time:2.0
        ~notes:"definition first, then derivation; step 2 and 3 reveal"
        [
          Components.definition ~name:"stability"
            [ `S "a system is "; `B "stable"; `S " when small perturbations stay small" ];
          pause;
          Components.derivation
            [
              ({tex|\tau \dot{V} = -(V - V_r) + R\,I|tex}, None);
              ({tex|\dot{V} = 0 \;\Rightarrow\; V^* = V_r + R\,I|tex}, Some 2);
              ({tex|\text{the fixed point is stable for } R > 0|tex}, Some 3);
            ];
        ];

      slide ~title:"Figures, tables, columns" ~time:1.5
        ~notes:"columns takes weighted widths; figure caption from the component"
        [
          Components.columns
            [
              ( 1.
              , [
                  Components.figure ~label:"fig:chart"
                    ~caption:[ `S "two processes over time" ] ~w:520. "chart.svg";
                ] );
              ( 1.
              , [
                  Slide.table ~header:[ "model"; "acc"; "params" ]
                    [
                      [ "ours"; "97.2%"; "1.2M" ];
                      [ "base"; "94.1%"; "0.8M" ];
                      [ "oracle"; "99.0"; "—" ];
                    ];
                ] );
            ];
        ];

      slide ~title:"Algorithms & callouts" ~time:2.0
        ~notes:"pseudocode with per-line steps; the callout is placed absolutely (SE)"
        [
          Components.algorithm ~hl:[ 3 ]
            [
              ("function train(θ):", None);
              ("  sample batch B ~ D", Some 2);
              ("  g ← ∇θ L(θ; B)", Some 3);
              ("  θ ← θ − η·g", Some 4);
              ("  return θ", None);
            ];
          Slide.from 4
            (Components.callout ~at:(1856., 1008.) ~anchor:`SE ~kind:`Warn
               [ `S "step 3 is the magic — that is where the learning happens" ]);
        ];

      slide ~title:"People" ~sub:"collaborators as circular vignettes" ~time:1.0
        ~notes:"faces are PNG/JPEG, cropped circular; names optional"
        [
          Components.people ~size:170. ~gap:64.
            ~at:(960., 520.) ~anchor:`Center
            [
              ("face-1.jpg", Some "A. Dupont");
              ("face-2.jpg", Some "B. Labbé");
              ("face-3.jpg", Some "C. Petrov");
            ];
        ];

      Components.thanks ~contact:"shine · presentations as OCaml values" ();
    ]
