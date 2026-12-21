# shine

Presentations as OCaml values — a slide DSL that renders a talk into
one self-contained HTML page, served locally with a live dev loop.

```ocaml
open Shine

let deck =
  Deck.v ~title:"Why care" ~author:"A. Speaker"
    [
      Slide.slide ~title:"the claim" ~sub:"one line of setup"
        ~notes:"open with the punchline, not the outline"
        [
          Slide.h1 ~at:(960., 400.) ~anchor:`Center ~size:64. ~w:1700.
            ~align:`Center "Planning is compressed rollout";
          Slide.rich ~at:(960., 520.) ~anchor:`Center ~size:30.
            ~color:Theme.muted ~w:1700. ~align:`Center
            [ `S "a recurrent network that "; `Math {tex|\textit{thinks}|tex};
              `S " before it moves" ];
        ];

      Slide.slide ~title:"the equation" ~time:1.5
        [
          Components.eq {tex|\tau \dot v = -v + W\,\phi(v) + u|tex};
          Slide.bullets ~frag:true
            [ "one idea per slide, one or two equations per slide";
              "fragments are Beamer semantics"; "audits as you edit" ];
        ];
    ]
```

## Quick start

```sh
dune exec ./demo/slides.exe     # the showcase, on http://localhost:8765
dune exec ./demo/lorenz.exe     # a live, steerable Lorenz attractor, :8766
```

Edit the deck, save, watch the browser reload itself. The page is a
single deterministic HTML file — inline CSS, embedded runtime, vendored
KaTeX and fonts — that scales a 1920×1080 canvas to any window.

## What's in the box

- **A slide DSL** — `Slide` elements with Beamer-style fragments
  (`pause`, `frag`, `steps`, `only`), placement by `~at`/anchor on a
  fixed canvas, and magic-move (FLIP) morphing between slides.
- **The component zoo** — `Components`: theorem/definition blocks,
  display equations with `~where` lines, step-revealed derivations,
  algorithms, figures with captions, agendas, callouts, quotations,
  bibliographies, title slides — each placeable anywhere, each with a
  stable class contract.
- **Diagrams** — a TikZ-inspired DSL: nodes with addressable ports,
  edges trimmed to node boundaries, arrowheads, grids, maths labels.
- **Live channels** — closed-loop interaction: an OCaml model of yours
  (any state, any numerical stack) runs inside the deck program;
  sliders, buttons, 2-D pads and click-to-pick panes on the slide fold
  it, and every pane watching the channel streams its rendered SVG
  frames over SSE. The numerics and the drawing belong to your
  application — shine only transports strings and inputs.
- **The presenter's cockpit** — `/presenter`: speaker notes, current
  and next slide, per-slide time budgets, a virtual laser pointer.
- **Eyes-free verification** — the renderer audits every deck
  (missing assets, off-canvas, overlaps, dead presses, contrast…),
  serves `/report` and an ASCII `/preview` of every slide at true
  coordinates, and the output is byte-deterministic so you can diff a
  talk like code. `dune runtest` runs the full windtrap suite.

## Reading the sources

Start with the `.mli` files — they are the contract and they are
thorough: `lib/slide.mli`, `lib/components.mli`, `lib/theme.mli`,
`lib/live.mli`. `AGENTS.md` is the field manual; `PLAN.md` is the
design history and session log.

 ISC license.
