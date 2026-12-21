# AGENTS.md — working on shine

A slide DSL in OCaml → one HTML page, served locally.  Everything an
agent (or human) needs to be productive in one file.

## The one command

```sh
dune exec ./demo/slides.exe      # dev loop on http://localhost:8765
dune exec ./demo/lorenz.exe      # the live-channel demo, on :8766
```

Two demos: `demo/presentation.ml` (the kitchen-sink showcase — one
slide per feature family) and `demo/lorenz.ml` (a standalone
live-channel presentation).  Each serves its own port and its own
`_dist` (`_dist`, `_dist_lorenz`); the first loop's dune watch covers
all of `demo/`, so both hot-reload.  To run the second while a loop is
already up, `dune exec` refuses to forward through a foreign watch —
`dune build ./demo/lorenz.exe` then run
`./_build/default/demo/lorenz.exe` directly.

Edits to `demo/presentation.ml` rebuild (dune watch), re-render, and the
browser reloads itself.  The orchestrator log shows renderer output —
watch it for the audit status line.

## Authoring a deck (the whole API)

The **theme is the owner's taste, by design**: black stage, light grey
text (`#d0d0d0`), one warm orange accent (`#f97316`), smaller titles,
slide titles centered at top, and **Computer Modern Bright** throughout
(the `\usepackage{cmbright}` look — sans-serif CM for body text,
CMU Typewriter for code, and KaTeX upright text overridden to CMBright
so maths blends with the body).  All of it lives in `lib/theme.ml` —
change a value there and the whole deck follows; component chrome is
the stylesheet block in `lib/render.ml`.

Read the `.mli` files — they are the contract and they are thorough:
`lib/slide.mli` (elements, fragments), `lib/diagram.mli` (TikZ-ish),
`lib/theme.mli` (all design constants — edit freely, you *are* the
theme).  Canvas is **1920×1080**; positions are canvas pixels; elements
without `~at` flow top-down.

LaTeX without OCaml escaping — quoted string literals (note the
closing tag repeats: `|tex}`, not `|}`):

```ocaml
Slide.math {tex|e^{i\pi} + 1 = 0|tex}
Slide.rich [ `S "and "; `Math {tex|\int_0^1 x\,dx|tex} ]
```

## The coordinate system and placement

- Canvas: **1920×1080 logical px** (`Theme.canvas`), fixed 16:9; the
  runtime scales it to fit the window, so coordinates are
  resolution-independent.  Origin (0,0) is the slide's top-left; y
  grows downward; positions are plain float pairs.
- **No `~at` → flow**: the slide stacks elements from (96, 96), gap 28,
  sized by content or `~w`; `col`/`row` children flow inside their
  container.
- **`~at:(x, y)` → absolute**, for every element *and every
  component*: `~at` names the canvas point where the element's
  **anchor** sits — default `` `NW `` (top-left corner on the point);
  `` `Center `` centers it on the point; all nine compass anchors.
  Anchors use translate-percentages on a wrapper, so they stay pinned
  even when rendered sizes are unknown (text wraps, images size).
- `Slide.place ?anchor (x, y) el` repositions an already-built element
  (works on any component result).
- An `~at` child of a `col`/`row` is positioned **relative to that
  container**.  Diagrams have their own px plane (svg viewBox,
  auto-extent) placed as a whole via `~at`.
- z-order is DOM order: absolute elements paint over flow, later over
  earlier.
- Audit flags off-canvas and overlaps; `/preview` draws every box at
  true coordinates; `scripts/shot.sh` is exact 1 canvas px = 1 screen
  px, so pixels are verifiable.

## Live channels (M9): simulations steered from the slides

The deck program is a running process — use it.  **The numerics and the
rendering belong to your application; shine only transports strings and
inputs** (no hugin/nx dependency — PLAN.md §10):

```ocaml
(* application side: ordinary OCaml state *)
let arm = Shine.Live.channel ~id:"arm" ~state:(Arm.init ())
    ~on_input:(fun st -> function
      | Shine.Live.Vec2 ("target", x, y) -> Arm.reach (x, y) st
      | Shine.Live.Num ("gain", v) -> Arm.with_gain v st
      | Shine.Live.Fire "reset" -> Arm.init ()
      | _ -> st)
    ~tick:(0.033, Arm.step)              (* dynamics while anyone watches *)
    ~render:(fun st -> Arm.svg st)       (* state -> SVG document *)
    ()

(* slide side *)
Slide.Live.pane ~at:(100., 200.) ~w:1080. ~h:560. ~pick:"target" arm
Slide.Live.slider arm ~wid:"gain" ~label:"loop gain" ~min:0. ~max:2. ~init:0.5 ()
Slide.Live.button arm ~wid:"reset" ~label:"reset" ()
```

The initial frame is **baked at construction** — the artifact stays
byte-deterministic.  At runtime: widgets POST `/live/<id>/input`
(`{"id":"gain","v":1.5}` / `{"id":..,"x":..,"y":..}` / `{"id":..,"fire":true}`),
panes subscribe over SSE and swap frames by revision; `~pick` makes the
pane itself a 2D picker (click/drag = `Vec2`, normalized).  In the dev
loop the renderer child hosts the engine and the server proxies
`/live/*` — **a rebuild resets state by design** (new code, new state);
at delivery (`--shine-serve`) the server mounts the engine directly.

The reference example is a deck of its own: `demo/lorenz.ml`
(`dune exec ./demo/lorenz.exe`, port 8766) — equations, a steered
attractor with an auto-fitted view, and a "what you steered" slide.

Verify without eyes: `curl localhost:8765/live/channels`;
`curl -N localhost:8765/live/<id>/stream` (frames should flow for
ticking channels); `POST /live/<id>/probe` with a JSON list of inputs
returns per-input compute ms and frame sizes; `/report` carries the
live audit entries (unregistered channels, duplicate wids, empty or
giant baked frames, channels no pane shows).

## The component zoo (`Shine.Components`)

Standard academic pieces built from the primitives — each emits stable
`shine-*` classes; **all their styling lives in one stylesheet block in
`lib/render.ml`** (search "the component zoo"), so a future taste pass
tunes everything in one place:

- `theorem` / `definition` / `lemma` / `corollary` / `remark` — the
  labelled blocks (`~name` optional)
- `eq {tex|…|tex}` — a centred display equation, the usual
  one-or-two-per-slide form; `~where:[ … ]` adds the "where τ is …"
  annotation line under it; `~label` additionally opts into deck-wide
  `(n)` numbering (rarely needed in talks)
- `derivation` — step-revealed maths lines (`("…", Some 2)` appears on
  press 2), the line-by-line derivation idiom
- `figure ~label:"fig:x" ~caption ~w` — image + "Figure n: …" caption
- `` `Ref "…" `` inline — resolves a label to `(n)` / `Figure n` /
  `slide n`, deck-wide, forward or backward.  Optional machinery (kept
  for the decks that want it); unlabelled components simply skip it.
  Unresolved refs print `?` and Audit warns.
- `columns`, `section`, `agenda ~current`, `filmstrip`, `compare`
- `algorithm ~hl:[3]` — pseudocode with per-line steps
- `callout ~kind:`Warn`, `stat ~label`, `quotation ~author`, `bibliography`
- `ref "Hennequin et al, PRE 2010"` — the citation, `[ … ]` in darker
  grey, smaller (`` `Cite `` does it inline in any rich text)
- `person` / `people` — faces (PNG/JPEG) as circular vignettes, with
  optional names under
- `title_slide`, `thanks`

Plus `Slide.table ~header` (rows as a styled table).

## Visual checks with a vision model

When the model can see images: **look at the slides before declaring
them done.**  `scripts/shot.sh N OUT [STEP]` renders one slide at
scale 1 (`STEP` shows fragment state N: `?step=N`, e.g. the fully
revealed state).  Read the PNG with the `read` tool.

- Absolute centred text is shrink-to-fit capped at `1920 - x` — pass
  `~w:1700. ~align:`Center` on absolutely placed headings/rich lines
  or they wrap at x=960.
- Paper figure panels: crop from the paper's PNGs (ImageMagick, grid
  overlay to locate coordinates), then dark-invert with
  `magick in.png -alpha off -negate -modulate 100,100,0 out.png`
  (hue-preserving: black ground, white text, colour kept; `-alpha off`
  is essential — plain `-negate` also inverts alpha to 0/invisible).

## Verifying without eyes (the important part)

You cannot see the deck.  These are your eyes, in order of effort:

0. **`localhost:8765/presenter`** — the cockpit, in a second browser
   window: the **current and next slides rendered live** as mirror
   copies of the deck (`?mirror=` mode — followers that never navigate
   themselves), speaker notes, fragment depth, elapsed vs budget, an
   agenda strip for jumping.  **Sweeping the current-slide preview is
   the laser pointer** — mirrored on the projected deck; the cockpit's
   buttons/keys/agenda drive the deck over BroadcastChannel, and the
   cockpit follows rebuilds (reload its mirrors, keep its clock).
   Browser-level self-test of the whole protocol:
   `chromium --headless=new --virtual-time-budget=30000 --dump-dom
   "http://localhost:8765/assets/cockpit-selftest.html"` — the page
   prints PASS/FAIL lines into its own DOM.
1. **`curl localhost:8765/report`** — JSON diagnostics of the *current*
   build: missing assets, off-canvas/overlapping elements, dead
   keypresses, orphan magic-move keys, unmuted autoplay, low contrast,
   diagram nodes too small for their text.  Aim for `[]`.
2. **`curl localhost:8765/preview`** (or `/preview/N`) — every slide as
   ASCII boxes at true canvas coordinates.  Read placements off it.
3. **`scripts/shot.sh N`** — a PNG screenshot at exact canvas scale
   (window-size calibrated until the runtime reports scale 1: one canvas
   px = one screenshot px; trust the coordinates).  If you can read
   images, this is ground truth.  If you change compositor/display
   setup, recalibrate: dump the DOM and read `transform:scale(…)`,
   adjusting `--window-size` until it is exactly `1`.
4. **`scripts/verify.sh`** — build + runtime-JS syntax + routes + report
   JSON + determinism, one command.
5. **Diff `_dist/index.html`** — rendering is byte-deterministic: two
   reads are identical, and a change in the diff is exactly what your
   edit did.  This is an invariant; keep it true.

`SHINE_STRICT=1` makes the renderer exit 1 on any diagnostic — the dev
loop reports it.  Useful as a gate.

`dune runtest` runs the **windtrap suites** in `test/` (51 tests, six
executables — render / audit / components / diagram / preview / serve):
determinism, the full audit battery (missing assets, never-visible
fragments, sparse presses, autoplay, off-canvas, overlap, orphan keys,
empty slides, contrast, node fit, flow overflow), the component zoo's
`shine-*` class contract, diagram trimming/bowing geometry, preview
shape, and the HTTP surface (routes, byte-exact Range/ETag, traversal
safety) against a forked real server.  Windtrap needs dune language
≤ 3.24 — 3.25's Landlock sandboxing breaks its log capture — see the
comment in `dune-project`.

## Invariants and gotchas

- `index.html` is deterministic (inline CSS, no timestamps).  Never add
  a hash/now() to the output.
- Runtime JS: **always `node --check` it before trusting a run** (once,
  a lost `})();` cost an hour — it was silent in the server log).
- Serving: `/` and `/changed` read `_dist` fresh per request; `/assets`
  and `/vendor` come from the real directories (eio refuses symlink
  traversal).
- Media: mp4 seeking needs the Range handling in `serve.ml` — keep it.
- Fragments are Beamer semantics: steps count from 1, `pause` bumps,
  `steps`/`bullets ~frag` reveal one per press with the first already
  visible.  `Audit` flags dead presses.
- Colors/fonts are `private string` — coerce with `:> string` when
  splicing into CSS.
- OCaml patterns: capitalized identifiers in patterns are constructors
  (`let W, H = …` fails — lowercase them); inline-record or-patterns
  need same-typed fields; record fields need annotated params to
  resolve across module boundaries.

## Where things live

```
lib/repr.ml      internal shared representations (no .mli, private_modules)
lib/steps.ml     fragment resolution (private)     lib/metrics.ml  text metrics (private)
lib/render.ml    deck → Tw_html page                lib/svg.ml      diagram → SVG
lib/audit.ml/i   the diagnostics                   lib/preview.ml/i the ASCII eyes
lib/live.ml/i      live channels: the app-facing actor (state, fold, render)
lib/livecore.ml    the engine (private): mailboxes, SSE, ticks, routes, host
lib/components.ml/i  the zoo: blocks, figures, refs — styling in render's stylesheet
lib/serve.ml     cohttp-eio + Range/ETag            lib/dev.ml      the orchestrator
demo/            the deck (presentation.ml) + entry (slides.ml) — the kitchen sink
PLAN.md          roadmap + session log — READ IT FIRST at session start
```

`PLAN.md` §6 is the running log of what happened in each session,
including every lesson (JS truncation, viewport lies, dune's exec-bit
race, the `<img>` without `src`…).  When something bites, add the lesson
there; when you finish work, update the log.
