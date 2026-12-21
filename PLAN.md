# shine — plan

An OCaml DSL for highly polished, browser-hosted presentations.
Slides are ordinary OCaml values; they render to a single self-contained
HTML page styled with [tw](https://github.com/samoht/tw) (Tailwind v4 in
OCaml), typeset maths with a vendored KaTeX, and served locally by
cohttp-eio.

**Status tracking lives at the bottom — this file is the cross-session
memory.**

---

## 1. Locked decisions (from the owner)

| Topic | Decision |
|---|---|
| Canvas | **1920×1080**, scaled to fit the viewport |
| Theme | **Dark** by default; single `theme.ml`, no theming framework |
| Media | Local files (served from an assets dir): images, GIFs, videos; no YouTube |
| Maths | **KaTeX, vendored** in `vendor/` (offline-safe, no CDN); `math` element + `` `Math `` runs |
| Fragments | **Beamer-style overlays, key priority**: `pause`, `frag`, `from`, `only`, `steps`, `bullets ~frag` |
| Magic move | FLIP animation on elements sharing a `~key` across consecutive slides |
| Transitions | Crossfades only, nothing fancier |
| Auto-reload | Separate server/render roles; `dune build --watch` + respawn + browser poll (see §3) |
| Speaker notes | `slide ~notes` stored now, presenter view out of scope for v1 |
| Live interaction | **Numerics in the app, loop hosted by shine** (§10): SSE downstream + POST upstream; widget zoo = slider/button/toggle/pad/pane-pick; **no hugin/nx dep in shine** (strings + inputs across the boundary); no audience-online (the presenter manages the room, not code) |

## 2. Core architecture

```
presentation.ml (user code — plain OCaml, uses Slide/Diagram/Theme)
        │
        ▼
Shine.Deck.t ──Render──▶ Tw_html.page (typed HTML + collected CSS + runtime JS + KaTeX wiring)
        │
        ├─▶ Serve.deck  : render once, serve from memory            (quick view)
        ├─▶ Write.dir   : write _dist/index.html + link assets/ vendor/
        └─▶ Dev.main   : the dev loop (below)
                        Serve.run _dist : / + /assets/* + /vendor/* + /changed
```

**Key choices**

- **One HTML document, all slides stacked** as absolutely-positioned
  `<section>`s; active one at `opacity:1`, others `0`, CSS transitions do
  the crossfades. Seeing both slides at once is also what makes magic-move
  cheap (FLIP needs old and new element simultaneously).
- **Fixed 1920×1080 logical canvas**, scaled by the runtime to fit the
  viewport. All DSL coordinates are canvas pixels; FLIP coordinates stay
  stable under scaling.
- **tw for style, inline styles for geometry**: `~tw:Tw.[...]` utilities for
  typography/colour/transition; computed positions/sizes via `At.style`
  (tw's typed positions are rem-scale, right tool for theme, wrong for
  computed px). `Tw_html.page ~tw_css:Inline` collects exactly the CSS used.
- **Handwritten JS runtime (~250 lines, no deps, embedded as a string)**:
  canvas scaling, keyboard/pointer navigation, hash sync, crossfades,
  fragment stepping, FLIP morphs, KaTeX typesetting, reload polling.
- **Fragments** are data: every element carries a step visibility; the
  runtime advances a per-slide step counter. Semantics (v1):
  steps count from 1; arriving on a slide shows step 1; a press first
  exhausts steps, then moves on. `pause` bumps the counter; `frag e` is
  `e` one press later and bumps the counter; `steps`/`bullets ~frag`
  reveal items one per press, **first item immediately** (Beamer
  `\item<+->`); `from ?until n` / `only n` pin absolute steps.
- **KaTeX vendored** in `vendor/katex` (js + css + fonts). The page loads
  `/vendor/katex/...`; the runtime typesets `.shine-math` spans
  synchronously on load. Diagram labels with `` `Math `` runs render via
  `<foreignObject>` inside the SVG.

## 3. The dev loop (auto-reload)

```
$ dune exec ./demo/slides.exe            # never rebuilt by hand again
  ├─ parent (Dev.main, long-lived, generic):
  │    ├─ spawns  dune build --watch demo/slides.exe
  │    ├─ on binary change → spawns itself with SHINE_DEV_CHILD=1,
  │    │   in which [action ~dist ~assets] writes _dist/  (always the
  │    │   FRESH binary — the deck data lives in the child, the parent
  │    │   only orchestrates)
  │    └─ serves _dist/ : /  /assets/*  /vendor/*  /changed
  └─ child: renders the deck to _dist/ and exits
Browser: polls /changed (fingerprint of index.html) → location.reload()
```

The server thus never needs to reload code — the deck is re-rendered by a
fresh child process per rebuild, and the page hot-reloads itself. Falls
back gracefully when dune/`_build` is absent: one render + serve.

## 4. Module map (the `.mli` files are the contract)

| Module | Role |
|---|---|
| `Theme` | the taste file: palette, fonts, sizes, motion constants |
| `Markup` | rich-text runs incl. `` `Math `` |
| `Diagram` | TikZ-inspired: nodes+anchors, trimmed edges, labels, grid |
| `Slide` | elements (text/media/math/diagrams/col/row) + fragments API |
| `Deck` | slides + chrome |
| `Svg` | Diagram → inline SVG (internal) |
| `Live` | live channels: the app-facing actor (public) |
| `Livecore` | *(internal, no .mli)* the engine: mailboxes, SSE, tick fibres, routes, host |
| `Render` | Deck → `Tw_html.page` / html string (internal) |
| `Runtime_js` | the embedded JS runtime |
| `Write` | deck → self-contained `_dist/` |
| `Serve` | cohttp-eio: `deck` (memory) and `run` (dir + `/changed`) |
| `Repr` | *(internal, no .mli)* shared concrete representations; public mlis alias it, `private_modules` hides it |
| `Dev` | the watch/respawn/serve loop |

The demo (`demo/`) doubles as API exerciser: `presentation.ml` is a deck,
`slides.ml` is its entry point.

## 5. Milestones

| # | Milestone | Status |
|---|---|---|
| M0 | Skeleton: all `.mli` + data-level `.ml`, `dune build @check` green | ✅ done |
| M1 | Render core + runtime (scaling, keyboard, crossfades) + `Serve.deck`; vendor KaTeX; demo navigable in a browser | ✅ |
| M2 | **Fragments** (step walking in render, stepping in runtime) | ✅ |
| M3 | Media: images/GIFs/videos absolutely positioned; `/assets` serving incl. HTTP Range for video seeking | ✅ |
| M4 | Diagrams → SVG (geometry, trimming, markers, foreignObject maths) | ✅ |
| M5 | Magic move: FLIP on `~key` across consecutive slides | ✅ |
| M6 | Dev loop: `Write.dir`, `Serve.run` (`/changed`), `Dev.main` (dune watch, respawn, poll) | ✅ |
| M7 | Agent amenability (§8) | ✅ |
| M8 | Taste pass II: progress bar, print-to-PDF, standalone export (§9.4) | ⏳ |
| M9 | Live substrate: `Shine.Live` channels, `Slide.Live` widgets/panes, SSE+POST transport, dev-loop engine/proxy split, audit + probe (§10) | ✅ |
| M10 | geom-repr pilot: local pin, `talks/` bridge (`Shine_raven`), CGA explainer with steered 23-DoF arm (§10) | planned |
| M11 | Live delivery: PDF export bakes live panes, cockpit `/live` stats (§10) | planned |

Within each milestone: implement `.ml`, grow `demo/presentation.ml`,
verify in browser, update §6.

## 6. Session log

- **S1** (plan): desiderata → PLAN.md; environment audit (tw 1.2.0,
  cohttp-eio 6.3.0, eio 1.7, dune 3.25, OCaml 5.5.2 — all installed; fonts:
  Noto Sans, Liberation, JetBrainsMono NF); owner decisions locked (§1).
- **S3 (M1+M2, done)**: rendered deck served and browser-verified
  headlessly: crossfades + keyboard/click/hash navigation, 1920×1080 canvas
  scaling, KaTeX v0.19.1 vendored (woff2-only, 592K) and typesetting display
  + inline math, assets/videos served (no Range yet — M3), `/changed`
  fingerprint + poll; **fragments**: Beamer `<+->` semantics implemented
  (resolve pass → `data-step`/`data-until`, `data-steps` per slide; runtime
  steps engine), verified in DOM (bullets at steps 1/2/3, `only 7`,
  `from ?until`). Architecture note: added internal `Repr` module (no .mli,
  `private_modules`) — sibling modules can't see through .mli sealing, and
  cross-module abstract-type identity fails; mlis now alias `Repr`
  transparently. Eio notes: `Eio.Switch.run` for the switch (no
  `Stdenv.sw`); eio refuses symlink traversal, so `Serve.run` serves
  assets/vendor from their real dirs. **Lesson: `node --check` the runtime
  before serving** (lost an outer `})();` in a rewrite — cost an hour).
  Next: **M3** (media polish: Range requests) or **M4** (diagrams).
- **S4 (M3, done)**: HTTP Range in [Serve]: [bytes=a-b], [a-], [-n]
  → byte-exact 206 (verified against [head]/[tail] of the file), 416 beyond
  EOF, malformed/multi-range ignored (200, RFC-legal); slices read via
  [Eio.File.pread_exact] (no whole-file loads); ETag (inode+mtime) with
  If-None-Match → 304, [Accept-Ranges: bytes] everywhere. Runtime video
  lifecycle: autoplay videos start on slide arrival (verified headlessly —
  the testsrc frame paints, YAVG 118/SAT 104), pause on leaving.
  Note: [File.Stat] fields need annotated params to resolve. Next: **M4**
  (diagrams → SVG) — or M5/M6 out of order if preferred.
- **S5 (M4, done)**: [Svg] renders the diagram DSL: nodes auto-sized from
  text (explicit [~w]/[~h] wins), anchored per [~anchor] (default [`Center],
  TikZ-style); edges trimmed to node boundaries along the travel direction
  (rect/ellipse/diamond ray intersection, gap = 3 + stroke/2 — verified:
  [M 189 80 L 311 80] is exactly db.E→api.W); [~curve] bows via quadratic
  bezier ([Q 371.5 211] verified); arrowheads as [context-stroke] markers
  (arrow/open/dot/diamond, one def set, color follows the edge); edge
  labels with [paint-order:stroke] halos; grids; free shapes/labels.
  Math-in-nodes via [<foreignObject>] — KaTeX typesets INSIDE the svg
  (verified: katex-html within foreignObject). [Diagram.size] now = Svg
  extent; [Markup.runs_html] shared by Render+Svg (runs rendering moved
  there). Lesson: capital identifiers in patterns are constructors —
  [let W, H = ...] fails; lowercase them. Note: headless screenshots have
  a viewport-scale quirk (~0.92 reported 1.0) — trust DOM coords, calibrate
  crops empirically. Next: **M5** (magic move / FLIP).
- **S6 (M5, done)**: magic move in the runtime: [morph(from, to)] —
  FLIP on every shared [data-shine-key] across *consecutive* slides only
  (multi-slide jumps crossfade plainly); translate+scale from the old
  center to the new, duration/easing read from [--morph]/[--ease];
  generation counter guards stale cleanups; inline transition also
  carries opacity so fragment elements keep their fades. Added a
  [hashchange] listener (deep links navigate the deck). Demo: chip pair
  ([image] + keyed [txt]) on slides 6-7. **Bug found & fixed: [<img>] had
  no [src] since M1** (image_el dropped it; video was fine) — images
  had never actually painted; verified now via pixel scans (chip
  saturation 141 on #6, video green 255 on #3, chart trace confirmed at
  full res). Lesson: pixel-verify each media type, not just HTTP 200.
  Next: **M6** (dev loop: dune watch + respawn + /changed polling).
- **S7 (M6, done)**: the dev loop, live-verified end-to-end: edit
  [presentation.ml] → [dune build --watch] rebuilds → orchestrator detects
  the new binary → spawns the *fresh* [slides.exe] as a renderer child →
  [_dist/index.html] atomically replaced (tmp+rename) → browser's
  [/changed] poll reloads. Architecture: one executable, three roles via
  internal argv ([--shine-serve], [--shine-child]); orchestrator is plain
  Unix (no eio), server child owns its own event loop — no nested
  [Eio_main.run], no mli changes. [Write.dir] now atomic. Found & fixed a
  real race: dune promotes the new binary *without the exec bit first*
  (rename→chmod), so the first re-render can hit EACCES — the orchestrator
  now commits its fingerprint only after a successful spawn, so the next
  poll retries until the bit lands (verified: clean retry→render in the
  log). Ctrl-C reaches the whole process group; orchestrator kills the
  dune child when the server child dies. Next: **M7** (taste pass:
  typography polish, overflow warnings, progress bar, print-to-PDF,
  presenter-notes plumbing).
- **S9 (M7, done)**: agent amenability, live-verified. [Audit] (public
  mli) checks missing assets, off-canvas, abs-vs-abs and abs-vs-flow
  overlaps, flow overflow, never-visible fragments, dead presses, orphan
  keys, unmuted autoplay, contrast, diagram node fit, empty slides;
  surfaced as a renderer status line, [report.json] → [/report], and
  [SHINE_STRICT=1] → renderer exit 1 (orchestrator reports it).
  [Preview] (public mli) renders every slide as ASCII boxes at true
  canvas coords → [preview.txt] → [/preview], [/preview/N] — verified
  readable.  First live run caught two real demo bugs invisible until
  now: slide 7's chip/lbl painted over the subtitle/bullets, and a dead
  keypress on the fragments slide — both fixed; demo now audits clean.
  Shared internals extracted: [steps.ml] (fragment resolution),
  [metrics.ml] (mono-exact/sans-table text metrics, el_size, UTF-8-safe
  snippet — svg node sizing now uses it too).  [scripts/shot.sh]
  screenshot at exact scale 1 (calibrated: window-size 2075,1167 —
  compositor insets ~155x87; scale verified `scale(1)`),
  [scripts/verify.sh] one-shot checks, [AGENTS.md] bootstrap doc,
  [test/] determinism + audit battery in `dune runtest`.  Break/restore
  cycle verified through the live dev loop.  Next: **M8** (taste pass,
  progress bar, print-to-PDF).
- **S10 (components zoo, done)**: [Shine.Components] — reusable
  academic pieces: theorem family, [eq]/[figure] with automatic
  deck-wide numbering ([Markup `Ref] runs + [Components.number], wired
  into Render and Write; labels survive slide moves, forward refs
  work), [columns]/[section]/[agenda]/[filmstrip]/[compare],
  [algorithm] with per-line steps, [callout]/[stat]/[quotation]/
  [bibliography], [title_slide]/[thanks]; [Slide.table] as a new
  primitive.  All styling via stable [shine-*] classes in ONE render
  stylesheet block (the M8 tuning surface).  Bugs the audit caught in
  the process: eq/figure initially never *declared* their labels;
  label ids needed colon-aware parsing (labels contain ':'); audit
  double-counted nested children into flow height (fixed with a
  nested mode); OCaml quoted strings close with the tag repeated
  ([|tex}], not [|}]) — AGENTS.md corrected.  Preview now draws nested
  children inside their containers.  Demo: 11 slides exercising the
  zoo, audits clean, refs verified in DOM ((1), Figure 1, slide 8).
  Tests: numbering (forward + unresolved) and table.
- **S11 (neuroscience retool, done)**: owner note — equations are
  shown one or two per slide, without numbering.  [eq] is now the
  unnumbered centred display equation by default ([~where] adds the
  "where τ is …" line — the neuroscience idiom); [~label] opts into
  numbering, which stays as tested machinery ([dune runtest]) for
  decks that want it.  New [Components.derivation]: step-revealed
  maths lines (line-by-line derivations).  Demo retooled to the
  neuroscience idiom (membrane equation + where-line; derivation
  replaces the numbered zoo slide; no labels in the deck).  Audit
  clean, KaTeX verified in the maths slide (4 renderings), steps
  verified (derivation 2,2,3; algorithm 2,3,4+callout).
- **S12 (placement, done)**: owner requirement — every component
  placeable anywhere in absolute canvas coordinates, flowing when
  unspecified.  Core already had [?at/?anchor] (wrapper +
  translate-percentages, anchor-pinned without knowing rendered sizes);
  the gap was the zoo: components had no [?at] and no public way to
  reposition a built [el].  Added [Slide.place ?anchor pt el] (public)
  and threaded [?at ?anchor] through all 18 zoo constructors; the
  anchor stays optional so [place] preserves any existing one.  Demo:
  SE-anchored callout at (1856,1008) — DOM-verified
  [translate(-100%,-100%)].  Tests: place + threaded + SE translate.
  AGENTS.md gained the canonical coordinate/placement section.
- **S13 (taste pass I, done)**: owner's styling preferences are now the
  defaults: black stage, light grey fg, orange accent [#f97316],
  muted grey, smaller titles (h1 56), slide titles/sub centered at top;
  diagram palette + demo assets retuned to match (cover/chart/chip).
  New zoo: [Components.ref] ([ free text ] darker grey + small;
  inline [`Cite] run), [person]/[people] — faces as circular
  vignettes (w=h+object-fit:cover+border-radius:50%, accent ring,
  optional name), demo faces generated (3 portraits).  Pixel-verified:
  black stage (YAVG 16-18), circular crop (face centre 77 vs box
  corner 16), orange chip, titles centered, citations in DOM.  12
  slides, audit clean, tests cover theme/citations/faces.
- **S14 (cockpit, done)**: the presenter's cockpit — three features
  the podium actually needs.  (a) **Timing**: [slide ~time:2.5] minutes;
  the status line reports the deck total ("19:30 budget");
  [slides.json] carries per-slide budgets; the cockpit clock runs,
  shows per-slide remaining, and turns orange when over.  (b)
  **Speaker notes**: [~notes] (carried in the DOM since M1) now
  surfaces — [aside class=shine-notes] inside each section, read by
  the cockpit.  (c) **The [/presenter] route**: a second browser
  window (same origin) — current + next slide titles, both notes,
  fragment depth, per-slide time remaining, talk progress bar, Start
  button.  Sync via BroadcastChannel("shine-deck"): the deck
  broadcasts {slide, step} on every [applyFrag()]; the cockpit fetches
  [/slides.json] once for metadata, then listens.  Demo: 11 of 12
  slides have time budgets (19:30 total) and 10 have speaker notes.
- **S15 (laser pointer, done)**: a virtual laser pointer — the
  cockpit broadcasts normalized [{laser:{x,y}}] over the existing
  BroadcastChannel when the professor sweeps a 16:9 laser pad; the
  deck tab renders a 28px glowing orange dot (box-shadow halo,
  z-index 9999) at the corresponding canvas position, fades on
  mouse-leave.  The cockpit shows a local 14px preview dot.  Both
  JS blocks pass [node --check]; the deck's [onmessage] ignores
  slide messages (which it sends itself), and the cockpit ignores
  laser messages (which it sends) — clean bidirectional channel.
  Fixed a latent bug from S14: the [broadcast()] function was
  called in [applyFrag] but never defined (a failed patch left the
  definition missing); now properly in place.
- **S17 (vision + paper talk rewrite, done)**: the agent got a
  vision-capable model; switched to reading screenshots.  **Talk
  rewritten from the actual paper** (Jensen, Hennequin & Mattar, Nat
  Neurosci 27:1340–1348, 2024 — title, authors, numbers verified via
  Crossref; *the earlier draft's title and statistics were
  hallucinated*: r was 0.186 ± 0.007 (not 0.35), no "↓60%").  17
  slides / 30:00 / 16 notes, every claim backed by a real figure panel:
  cropped 19 panels from the 4 Nature figures (PIL-less; ImageMagick +
  grid overlays to find coordinates), **hue-preserving dark inversion**
  (`magick in -alpha off -negate -modulate 100,100,0`) — note
  `-negate` flips alpha too, which made the first attempt invisible.
  Hand-drawn diagrams replaced by Fig. 1a/b.  Audit gained raster
  aspect reading (PNG/JPEG/GIF headers) — the old SVG-only reader
  estimated PNGs at 3:4 and produced false overlap warnings.  Vision
  caught what the audit couldn't: (1) absolutely-positioned centered
  text is shrink-to-fit capped at (canvas_w - x) = 960px → headings
  wrapped and collided; fix is explicit `~w` + `~align:`Center`;
  (2) several panel crops clipped axis labels; (3) titles looked
  off-centre.  Added `?step=N` (runtime) + 3rd arg to shot.sh so
  fragment-end states can be screenshotted (`shot.sh 6 out.png 5`).
  All 17 slides re-shot and inspected visually; audit `[]`; 30:00.
- **S16 (CMBright fonts, done)**: the owner's preferred LaTeX fonts —
  [\usepackage{cmbright}] — are now the default.  Downloaded the
  [cm-unicode] OTF fonts from CTAN (CMU Bright Roman, Bold, Oblique,
  BoldOblique + CMU Typewriter Regular, Bold; 1.3MB total), self-hosted
  in [vendor/fonts/].  [Theme.sans] = CMU Bright, [Theme.mono] = CMU
  Typewriter Text.  Added 10 [@font-face] rules: 6 for the CMU fonts +
  4 overriding [KaTeX_Main] to CMU Bright so upright text *inside*
  KaTeX math (function names, text in equations) follows the body
  font — the math symbols (italic variables, operators, integrals)
  stay in the default KaTeX CM fonts, which already look "LaTeX".
  Key detail: the prelude was reordered (KaTeX CSS link BEFORE the
  style block) so the [@font-face] overrides win — [@font-face]
  resolves in reverse source order, so the last definition of
  [KaTeX_Main] takes precedence.  All font files serve at 200,
  KaTeX renders, tests pass, verify.sh clean.
- **S2 (M0, done)**: full `.mli` set written as the API contract; pure-data
  `.ml` implemented for real (slide/diagram constructors are just values);
  render/serve/svg/write/dev stubbed loudly; math support added to the
  contract (KaTeX, vendored); `dune build @check` and full `dune build`
  green — `demo/slides.exe` links, and pre-M1 it fails at the `Dev.main`
  stub by design. Committed as `37c6cfa`. Next: **M1**.
- **S18 (live-talk planning + SSE spike, done)**: the owner's next
  frontier — simulations (raven/nx, e.g. the 23-DoF CGA arm) steered
  *from the slides*, backend rendering SVG frames live.  Boundary
  locked (§1/§10): numerics + artifact→SVG stay in the application;
  shine exchanges strings + inputs only (no hugin dep).  Decisions:
  straight to **SSE + POST** (no polling ladder); widget zoo v1 =
  slider/button/toggle/pad/pane-pick; the bridge lives in geom-repr
  `talks/` (extract a `shine-raven` package only on a second consumer);
  audience-online explicitly out of scope; naming `Shine.Live`/
  `Slide.Live`.  §10 written.  **Transport spike verified live**
  ([test/sse_spike.ml](test/sse_spike.ml), kept as the M9 reference): a
  custom `Eio.Flow.source` blocking on `Eio.Mutex`+`Eio.Condition`
  handed to `Cohttp_eio.Server.respond` streams — `text/event-stream` +
  `transfer-encoding: chunked`, frames at the client ~1–200 ms after
  emission, two concurrent subscribers each get every frame, late
  joiners get the latest frame only (exactly the M9 backpressure
  semantics).  A mid-stream disconnect with `use_rw ~protect:false`
  poisoned the shared mutex and cascaded fatally — `~protect:true`
  fixes the cascade (exit 0; one cosmetic teardown report remains — M9
  must cancel safely by design).  Lessons: `Eio.Flow.Pi.source` modules
  live at toplevel (no `module … in`); `Cstruct.blit_from_string`
  (`blit_string` is long gone); `Eio.Mutex.use_rw`'s `protect` is a
  required labelled arg.  Next: **M9** — `Shine.Live` channels,
  `Slide.Live` panes/widgets, SSE+POST routes, engine-in-renderer +
  `/live/*` proxy in Dev, audit entries, toy demo channel (pure OCaml
  dynamics, no nx — proving the boundary); then **M10**.
- **S19 (windtrap test suite, done)**: the whole suite rewritten on
  **windtrap 0.3.1** (owner-installed; raven's framework — `test`/
  `group`/`cases` tables, worker processes, per-test temp dirs), six
  executables in [test/]: **render** (22: determinism across fresh
  decks, document shape incl. CMBright/KaTeX_Main font ordering, node
  `--check` of the extracted runtime, Beamer fragment attrs, all nine
  anchors, media markup, rich runs), **audit** (a 13-row table covering
  every diagnostic + severities + the clean-deck baseline),
  **components** (the zoo's `shine-*` class contract, 20 pieces +
  numbering/refs/table), **diagram** (the S5 hand-verified geometry
  automated at last: exact box trim `M 144.0 100.0 L 256.0 100.0`,
  shift, ellipse/diamond shape-membership properties, quad control
  point, markers, extent, foreignObject maths), **preview** (headers,
  boxes, stacking order, warnings under slides), **serve** (Write.dir
  self-containedness + byte-determinism, and a real forked [Serve.run]
  probed with the cohttp-eio client: routes, `/preview/N` slicing,
  path-traversal 404, byte-exact 206 `bytes 4-7/200`, suffix ranges,
  416, ETag 304).  **The suite caught a real bug in `Slide.steps`**:
  children were revealed at steps 1, 2, 4, 7… (the `` `Plus i ``
  assignment double-bumps `cur`) against the .mli's "one per keypress"
  contract — now child [i] pins at `base + i` and the walk advances
  past the block (demo unaffected; nothing used `steps` with ≥3
  children).  Lessons: **(a) dune language stays ≤ 3.24** — 3.25's
  Landlock sandboxing is on by default, breaks windtrap (its log
  capture writes `<build>/_tests` with no override) and refuses
  `(sandbox none)` for runtest rules; raven stays pre-3.25 for the same
  reason (pinned + commented in [dune-project]); (b) windtrap's
  `temp_dir` already creates the dir (EEXIST if you mkdir it again);
  (c) a `let x = e;` inside a fun body needs `in` — the missing `in`
  made the parser swallow the rest of the enclosure and report at its
  far end (an hour of phantom paren-counting); (d) eyes-free details:
  the runtime `<script>` is the last bare script tag; preview tags are
  kind-prefixed and clipped (`I src`, not the raw text); (e) an edge's
  far end trims towards the other endpoint's RAW point — a shifted
  port bends it (`M 154.0 120.0 L 256.0 105.9`, now pinned as a
  test).  `dune runtest` stays the gate; 51 tests green;
  [scripts/verify.sh] unchanged and green.
- **S20 (M9, live substrate — done)**: the closed loop is real.  **API**:
  [`Live.channel`] (state folded by [`Live.input`] — `Num`/`Vec2`/`Fire`
  — optional `~tick:(dt, step)`, `render : state → SVG string`; the
  initial frame is baked at construction, so the artifact stays
  byte-deterministic) and [`Slide.Live`] — `pane ?pick`, `slider`,
  `button`, `toggle`, `pad` — plus [`Slide.svg`] (the static degenerate
  case).  **Engine** ([lib/livecore.ml], private): per-subscriber
  mailboxes on promise chains (no shared-cell awaits — the S18 lesson),
  one fibre per channel (inputs first, ticks while watched, parked
  otherwise), keepalive comments every 15 s; **routes** `/live/channels`,
  `/live/<id>/input` (POST), `/stream` (SSE), `/probe` (scripted steer +
  ms/bytes — the agent's eyes for dynamics).  **Dev loop**: the renderer
  child now stays alive hosting the engine on an ephemeral loopback port
  announced at `_dist/live.port`; the static server child (spawned with
  `--shine-live-proxy`) proxies `/live/*` — short requests relayed
  eagerly, streams through a producer fibre + ordered pump.  Rebuild =
  fresh engine = fresh state (by design); the browser's EventSource
  reconnects.  Delivery (`--shine-serve`, and the tests) mounts the
  engine directly.  **Runtime JS** (+~100 lines, node-checked): panes
  subscribe over EventSource and swap frames by rev; widgets coalesce
  per widget per 16 ms and POST; panes pulse while a frame is pending;
  clicks on widgets/pads/picks no longer advance the deck.  **Audit**:
  unregistered-channel panes/widgets (defensive), duplicate wids,
  empty/giant baked frames, registered-but-unshown channels, panes in
  FLIP.  **Demo**: slide 18 of the Jensen deck — a steered Lorenz
  attractor, pure OCaml + hand-rolled SVG, no nx: the §10 boundary
  proof by construction (σ/ρ/β sliders, pane-click re-seed, reset).
  **Tests**: [test/test_live.ml] (11): the actor, markup, audit, and
  the full closed loop through a forked real server — event- and
  clock-driven frames over SSE, input folding, probe.  All 62 tests
  green; verify.sh green; live-verified end-to-end through the dev loop
  (33 fps proxied, steering lands in the stream).
  **Lessons (hard-won)**: (a) **the lost-wake race** — deciding from a
  snapshot and then awaiting a promise is not atomic: a wake landing
  between them resolves a promise nobody holds, parking the fibre
  forever despite waiting work; nondeterministic across spawns, which
  masqueraded as three different bugs for an hour.  The loop now takes
  its decision (process/tick/park) *and* the promise it parks on under
  one lock.  (b) **eio's Buf_write flushes when the writing fibre
  suspends** — SSE through cohttp's respond+custom-source works exactly
  because each park flushes; a busy loop never flushes (a repro spun
  119 MB of writes the client never saw).  (c) a per-read
  `Eio.Switch.run` in a streaming source releases the upstream when the
  body returns — the proxy's upstream must live under the server's
  switch, in a producer fibre feeding an ordered pump.  (d) process
  hygiene is part of debugging: `pkill -f` self-matches the invoking
  shell, and stale children fighting over `live.port` bred phantom
  bugs; kill by exact name, check `ps`, and distrust a port file until
  the tree is quiet.  (e) v1 simplification, accepted and documented:
  subscriber mailboxes live as long as the process (bounded by page
  loads; the dev loop respawns per rebuild).  **Addendum (S20, remote
  session)**: the proxy showed the same lost-wake symptom (one frame,
  then stall — spawn-nondeterministic; direct-to-engine always fine).
  Could not reproduce across six instrumented spawns: the trace writes
  close the sub-millisecond window between the producer's first line
  and the reader's first wait.  Two more lessons: (f) **the static
  server child never respawns on rebuilds** — instrumenting proxy code
  requires restarting the whole loop, which is why earlier proxy
  traces silently never ran (a stale server binary masquerading as
  current code); (g) the fix for this class is not to trust any
  single wake: the proxy consumer now re-polls its queue every 250 ms
  alongside the promise (`Fiber.any`), so a lost wake is a hiccup,
  never a stall — verified across four fresh spawns at ~33 fps.
  **Addendum 2 (the real proxy bug, found while demoing remotely)**:
  the "stall" was never a lost wake — it was **stream corruption**.
  A custom `Eio.Flow.source`'s [single_read] receives cohttp's
  4096-byte buffer; the proxy copied [min(chunk, 4096)] bytes and
  **dropped the remainder** — whenever the producer outpaced the
  reader past 4 KiB, events were glued into one unparseable line
  (782 KB with a single line-start `data:` was the tell).  Spawn
  "nondeterminism" was pacing: fat frames (rho high, ~11 KB) or a
  fast producer tripped it; tiny test frames never did — which is
  also why every earlier test passed.  The proxy now carries its
  leftover like Livecore's [Sub] always did; its producer also
  retires on queue pressure (~4 MB backlog), so a cancelled
  downstream releases its upstream instead of pumping at a corpse.
  New regression tests: 9 KB frames through the direct mount AND
  through a real two-server proxy ([SHINE_LIVE_PROXY], the env alias
  of the dev flag, added for exactly this).  Test-hygiene lessons:
  derived ports ([engine + 1]) collide with unrelated services —
  scan like any server; a test's forked children must log somewhere
  visible (/dev/null cost an hour once already); [read_events] must
  let EOF raise, never swallow it into a spin.  All 62 tests green.
- **S21 (lorenz as its own deck, done)**: the live demo moved out of
  the Jensen talk (whose appendix it was) into [demo/lorenz.ml] — a
  four-slide presentation (title, the system's three equations as one
  aligned block, the steered attractor with the auto-fitted view, and
  a "what you steered" architecture slide), served on its own port
  (8766) and its own dist ([_dist_lorenz]).  Running two loops on one
  tree taught the operational rules, now in AGENTS.md: separate dists,
  separate ports, and the first loop's dune watch target widened to
  [./demo/] so every deck hot-reloads through the tree's single watch
  server (a second [dune build --watch] only forwards).  Gotchas paid
  for: [dune exec] refuses to forward through a foreign watch — build,
  then run the binary; [pkill -xf] matches the whole command line, so
  killing "dune build --watch" without its target kills nothing and
  leaves a stale watch squatting the lock (check [ps], kill by pid).
  Both loops verified live on 0.0.0.0, reports clean, attractor
  streaming at ~33 fps.
- **S22 (external-package pin readiness for `geom-repr`, done)**:
  pinning `shine` into `geom-repr` via `(pin (url "../../shine") ...)`
  exposed five package-boundary bugs invisible inside `shine`'s own
  workspace: (1) `lib/dune` had `(package shine)` without
  `(public_name shine)`, hiding the library from external consumers;
  (2) `dune-project` omitted `dune`, `cstruct`, and `yojson` from
  `(depends ...)`, needed by `dune pkg lock`; (3) `type pt = Repr.pt`
  (and `anchor`, `align`, `arrowhead`, `shape`) in `slide.mli` /
  `diagram.mli` had their `Repr.*` manifests stripped from installed
  `.cmi`s because `repr` is in `private_modules`, making `(960., 350.)`
  and `` `Center `` abstract outside `shine` — fixed by spelling the
  tuple/variant equations directly in the `.mli`s and marking `svg`
  private; (4) `Write.dir` passed relative `"assets"`/`"vendor"` to
  `symlink` inside `_dist/`, creating circular `assets -> assets`
  self-links (`ELOOP`), and `Serve.run` hardcoded `./assets` and
  `./vendor` instead of following `dist/{assets,vendor}` — fixed via
  `Unix.realpath` + restricted `Eio.Path` roots on `Stdenv.fs`; and
  (5) added `vendor/dune` installing KaTeX + CMU Bright under
  `(section share)` (`share/shine/vendor/...`) with automatic
  lookup in `Repr.resolve_vendor` so downstream repos need no copied
  `vendor/` tree.  Note: when a consumer pins `shine` via `file://`
  (`../../shine`), remove `shine/_dist*` first because `dune pkg`'s
  source-tree copier rejects directory symlinks inside a `file://`
  source tree.  All 62 windtrap tests green.
- **S23 (public repo trim, done)**: before pushing to
  github.com/hennequin-lab/shine, the demos were trimmed to a minimal
  showcase: the Jensen talk and its 19 dark-inverted Nature-figure
  crops are gone (owner's call — and the right one for a public repo:
  taste plus copyright), leaving [demo/presentation.ml] (the
  kitchen-sink showcase) and [demo/lorenz.ml] (the live demo);
  [slides.ml] now serves the showcase.  The three generated portraits
  were downscaled 600 KB → 12 KB each.  Also noted: the M10 pilot
  beyond S22 is already running in geom-repr ([talks/intro.exe],
  pinned against shine) — its leftover process was found squatting
  :8765 as a hung one-shot verification pipeline; killed, and its
  wrapper then completed.  All 62 tests green, verify.sh green,
  nothing left running.
- **S24 (cockpit v2, done)**: the presenter view was text cards plus
  a laser pad pointing at nothing, could not navigate the deck, and
  ignored rebuilds — the audit.  Now the cockpit mounts the deck
  itself as two mirrors ([?mirror=1] current — it renders the laser;
  [?mirror=next] next), driven over same-origin postMessage ({slide,
  step}); mirror mode in the runtime is a follower (no broadcast, no
  self-navigation — a focused mirror *forwards* nav keys to the
  cockpit instead of swallowing them — and no reload polling: the
  cockpit reloads its mirrors on [/changed], keeping its clock).  The
  leader deck obeys cockpit commands ({cmd: next/prev/goto}, negative
  slide = from the end).  The laser pad is gone: sweeping the
  current-slide preview points at the real slide, dot rendered in the
  mirror and on the projection.  New: agenda strip (jump), talk-total
  budget in the top bar.  Verified with a same-origin browser
  harness ([assets/cockpit-selftest.html], kept): headless chromium
  runs the leader + a mirror, drives commands/postMessage/laser over
  BroadcastChannel and prints PASS lines into the DOM — 7/7, twice.
  Lesson: fixed sleeps under [--virtual-time-budget] race real-time
  BroadcastChannel delivery — the harness now polls adaptively for
  each expected condition.  (The one true red herring this session:
  a needle [src="/?mirror=1"] that cannot match [src="/?mirror=1#1"]
  — an hour of "stale binary" theories over a quote.)  All 62 tests
  green; test_serve now pins the cockpit's mirror structure.
  **Addendum (S24, found live by the owner)**: the laser was dead in
  the real cockpit — the listener sat on the wrapper around the
  current-slide mirror, and **an iframe swallows every pointer event
  that lands on it**: pointermove never fired.  The selftest had
  driven only the BroadcastChannel side and never the pointer path —
  so the harness grew a third iframe mounting [/presenter] itself,
  dispatching synthetic PointerEvents on the new invisible laser
  glass ([#laser-glass], which sits above the mirror and captures the
  sweep; pointerleave does not bubble, so the listeners live on the
  glass).  10/10 PASS twice — this bug class is now pinned.
  Also worth knowing: BroadcastChannel is per-browser on one machine —
  the cockpit's mirrors/notes work on any device (they live inside
  the cockpit page), but the laser and the deck-following need the
  deck tab and the cockpit in the same browser.
- **S24 addendum 2 (owner-found, live)**: the laser was (a) offset
  vertically and (b) lighting the next-slide mirror.  Root causes:
  (a) the glass normalized coordinates over the whole pane, but the
  mirror's 16:9 canvas letterboxes inside it — the sweep now maps
  through the canvas' own rect (iframe offset + in-iframe rect,
  same-origin), clamping over the bars.  (b) a **var-hoisting bug**:
  [isMirror]/[mirrorLaser] were declared *below* the listener
  install that guards on them — at install time both read
  [undefined], so [!isMirror] was true on every page and
  mirror=next received the laser handler (mirrors also received
  click-to-advance and /changed polling from the same broken
  guards).  Declarations moved above every use; one ordering, three
  bugs.  The selftest now pins both: a [mirror=next] frame that must
  stay dark, and a pane-bottom sweep whose dot must sit on the
  slide's bottom edge, not the pane's — 10/10 twice.
  Next: **M10** — the
  geom-rep pilot (`talks/` + `Shine_raven` bridge, 10-min CGA intro
  and steered 23-DoF arm).


## 8. Agent amenability — design note (post-M6)

Presentations will mostly be *authored and iterated by coding agents* that
cannot see the rendered deck.  Every mechanism below is grounded in a real
incident from the build sessions so far (§6):

1. **[Shine.Audit]** — a pure `Deck.t -> diagnostic list` pass, run at every
   render, catching what a blind author cannot:
   - *missing assets* (src not in assets dir — the `<img>`-without-src bug
     lived for four milestones; never again), off-canvas / overflowing
     elements, overlapping absolute elements;
   - *unreachable fragments* (`only 9` on a 5-step slide; `from 4 ~until:2`),
     *sparse steps* (presses that reveal nothing — made one in M2);
   - *non-adjacent* magic-move keys (never morph), *autoplay without muted*
     (browsers block it), low fg/bg contrast, diagram node text overflowing
     its box, empty slides.
   Surfaced three ways, all agent-digestible: a renderer **status line**
   (`shine: 7 slides, 2 warnings — s5: missing asset "chip.png"`), a
   **`/report` JSON route** (slide, element, kind, message — curlable), and
   **`~strict`** rendering (warnings exit 1, which the orchestrator already
   reports).  Diagnostics describe elements machine-readably (kind, ~key,
   ~at, text/src snippet).

2. **[Shine.Preview] — the agent's eyes**: a deterministic *ASCII rendering*
   of a slide at ~120x34 with every element's box, tag, and label at true
   canvas coordinates (`slides.exe --shine-preview N`).  Kills the whole
   class of "which pixel region is the video in" probes that cost M4/M5 an
   hour.  Shares geometry with Audit.

3. **Text metrics**: exact widths for mono (JetBrainsMono = 0.6em/char),
   table-approximate for sans/serif — shared by Audit (code overflow),
   Preview, and diagram node auto-sizing (replacing the 0.58 hack).

4. **Repo ergonomics**: `AGENTS.md` (bootstrap: build/run commands,
   verification recipes, invariants, `{tex|...|}` for LaTeX without OCaml
   escaping, "what to check after changing render/runtime"); `scripts/shot.sh`
   (screenshot at **fixed** `--window-size=1920,1080
   --force-device-scale-factor=1` — no more viewport-scale lies);
   `scripts/verify.sh` (build + `node --check` + curl probes + golden diff,
   one command); grow the demo into the kitchen sink.

5. **Determinism as an invariant**: `index.html` is byte-stable for a given
   deck (inline CSS, no hashes/timestamps) — agents *diff* it to see exactly
   what an edit changed; keep it true, assert it in a golden test.

Deliberately *not* proposed: layout-constraint types, theming machinery,
or a bigger API — the leverage is in diagnostics + preview + diffability,
not in more types.  `M7` becomes this (agent amenability), the taste pass
and print-to-PDF move to `M8` — taste-tuning itself benefits from
Preview/Audit.  Note: headless `--print-to-pdf` + `pdftotext` then gives
agents one more eyes-free channel (per-slide text presence).


## 9. The professor's five — design note (post-taste-I)

The lifecycle of a working academic's talk: **write → rehearse → present →
share → compound**.  Each stage has a killer feature; each is made
stronger by agentic authoring.

1. **Variants — one source, many talks.**  The same deck file yields the
   60-min seminar, the 25-min conference cut, the 8-min grant-panel flash:
   slides/fragments carry [~in:]/[~skip:] variant tags; [slides.exe
   --variant conference] renders that cut; audit, preview, /report, and
   timing all run per variant.  The agent's "make the 12-minute version"
   becomes a verified selection, not a copy-paste fork that drifts.

2. **Time budgets + rehearsal mode.**  [slide ~time:2.5] minutes; the
   status line and [/timing.json] always report the total (vs the budget
   you declared); a corner clock during delivery turns orange when the
   slide's time is spent.  [?rehearse] mode measures your actual dwell
   per slide and POSTs the result — the agent then reads *measured*
   timing and proposes cuts with numbers.

3. **The presenter's cockpit.**  [~notes] is already carried in the DOM
   since M1 — render it at last: [/presenter] is a second browser window
   with notes, current + next slide, elapsed vs budget, fragment depth
   (3/5 revealed), synced from the deck tab via BroadcastChannel (same
   origin, zero server state).  Notes are authored in OCaml — so agents
   write them.

4. **PDF + standalone exports.**  [slides.exe --pdf talk.pdf] (headless
   chromium, print CSS: one exact 1920×1080 page per slide, fragments
   expanded) and [slides.exe --standalone talk.html] (one self-contained
   file, KaTeX inlined — open offline, host anywhere, survive the venue
   laptop).  PDF + pdftotext doubles as an eyes-free per-slide text
   check for agents.

5. **The slide corpus — talks borrow from talks.**  Slides as tagged,
   timed, addressable values across years of talks: a [library/] of slide
   modules with metadata (tags, minutes, assets), [Shine.find ~tag:…]
   at assembly time.  "Prepare the Bernstein colloquium" → the agent
   greps your past methods/intro/figure slides, assembles, audits, and
   time-fits them.  The talk becomes a database that compounds, not a
   document that decays.

## 7. Risks & fallbacks

- **tw typed-API gaps** → escape hatches: `At.style`, raw CSS prelude.
- **Range requests** for video seeking — verify cohttp-eio behaviour in M3;
  implement 206 manually if needed.
- **FLIP fidelity**: transform-only morphing distorts non-uniform resizes
  (same as Keynote); acceptable, duration/easing in `theme.ml`.
- **KaTeX in SVG** via `foreignObject` (M4): fallback is to render maths as
  plain text inside the diagram.
- **Node auto-sizing** without font metrics: estimate from text length
  (`chars × size × 0.6`); `~w`/`~h` overrides always available.
- **SSE cancellation** (M9, from the S18 spike): a cancelled subscriber
  must not poison shared state — `use_rw ~protect:true` stops the cascade,
  but M9 should use per-subscriber mailboxes (no shared-cell awaits) and a
  ~15 s keepalive comment so dead connections are reaped by a failed write.
- **Runtime JS growth** (M9): cap ~400 lines total; `node --check` stays the
  gate; live panes do not participate in magic-move FLIP (Audit warns).

## 10. The live talk — design note (post-S18)

The next frontier: **simulations living inside the slides**.  An OCaml
model on the raven/nx stack (the 23-DoF CGA arm) runs while the deck is
presented, steered from the slide itself — sliders, target picks on the
figure — the backend rendering fresh SVG frames on the fly.  The talk
stops being a report *about* the model and becomes *the model*.

**The boundary (owner decision, §1):** numerics and simulation→SVG
rendering belong to the *application*; shine hosts the stage and the
instruments.  shine takes **no hugin/nx dependency** — it exchanges
strings and inputs only: the app supplies `render : state -> string`
(an SVG document); shine supplies widgets, panes, transport, the state
harness, and verification.  This keeps the determinism invariant intact:
a live pane *bakes* `render init_state` at render time, so `index.html`
stays byte-stable; runtime frames travel outside the artifact.

### The contract

```ocaml
(* app side — closures live in the deck executable *)
Shine.Live.channel ~id:"arm" ~state:(Arm.default ())
  ~on_input:(fun st -> function
    | Shine.Live.Num ("gain", v) -> Arm.with_gain v st
    | Shine.Live.Vec2 ("target", x, y) -> Arm.reach (x, y) st
    | Shine.Live.Fire "reset" -> Arm.default ()
    | _ -> st)
  ~tick:(0.033, Arm.step)     (* dynamics play out while anyone watches *)
  ~render:(fun st -> Sv.svg_of Arm.view st)

(* slide side *)
Slide.Live.pane ~w:900. ~h:520. ~pick:"target" arm   (* picker ON the figure *)
Slide.Live.slider ~id:"gain" ~min:0. ~max:2. ~label:"loop gain" 0.5
Slide.Live.button ~id:"reset" "reset"
```

Inputs are a small closed ADT (`Num`/`Vec2`/`Fire`); what a pad *means*
is application logic.  Channels are stateful for the life of the server
— revisiting a slide reconnects to the same state.

### Transport — SSE + POST (owner decision: no polling ladder)

Downstream: server-sent events, one long-lived chunked response per
subscriber.  Upstream: plain POSTs, coalesced per widget per frame by
the runtime (latest value wins).  **Verified by the S18 spike**
([test/sse_spike.ml](test/sse_spike.ml)): a custom `Eio.Flow.source`
blocking on `Eio.Condition` handed to `Cohttp_eio.Server.respond`
streams with `text/event-stream` + `chunked`; concurrent subscribers
fan out from one broadcast cell; late joiners receive the latest frame
immediately — the backpressure semantics we want (only the newest frame
matters).  The spike's lessons (mutex poisoning on cancellation,
`blit_from_string`, toplevel source modules) are paid for and recorded in
§6/§7; the engine itself will use per-subscriber mailboxes rather than
shared-cell awaits, and ~15 s keepalive comments to reap dead
connections.

### The engine and the dev loop

The app closures exist only in the renderer binary, so in interactive
develop the **renderer child stays alive and hosts the engine** on a
Unix socket at a conventional path under `_dist/`; the static server
child proxies `/live/*` to the current socket (reconnect-on-change).
Rebuild = fresh renderer = fresh state — a feature (new code, new
state); the browser's EventSource auto-reconnects.  Delivery mode
(`--shine-serve`) hosts channels and static in one process.  One compute
fibre per channel; `/live/:id/probe` steers programmatically and
reports latency + frame sizes — the `/report` of dynamics, the agent's
eyes for live behaviour.

Audit grows live entries (widget without channel, channel without pane,
empty/giant baked frame); `Slide.svg ~w ~h:string` — the static degenerate
case of a pane — lands with M9 and covers baked hugin figures with no
transport at all.

### Milestones

- **M9 — DONE (S20)**: live substrate in shine: `Shine.Live` + `Slide.Live` +
  `Slide.svg`, SSE/POST routes, engine + dev-loop proxy, audit entries,
  and a toy demo channel (pure OCaml dynamics, no nx — proving the
  boundary by construction).
- **M10** — geom-repr pilot: pin shine locally (`(pin (url …)` like the
  `../murder` pin), `talks/` with the `Shine_raven` bridge —
  Shine.Theme → Hugin.Theme (ink/paper/accent single-sourced from
  `theme.ml`), picture → SVG string, sim-channel harness — and the CGA
  explainer deck with the arm steered by `pane ~pick`.  The pilot is the
template that lets an agent working in geom-repr build its own shine
  presentation; extract a `shine-raven` package only when a second
  consumer appears.
- **M11** — delivery: PDF export bakes the current frame into live panes;
  standalone export bakes init and documents the server requirement;
  `/live` stats in the cockpit.

Out of scope (owner decision): audience-online guest pages and voting —
the presenter manages the room live; that is not code.
