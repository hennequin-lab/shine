(* Render contract: document shape, determinism, fragments, placement,
   magic-move, media markup, rich-text runs. *)

open Shine
open Windtrap

(* ------------------------------------------------------------------ *)
(* Helpers                                                             *)

let has hay sub =
  let n = String.length sub in
  let found = ref false in
  if n > 0 then
    for i = 0 to String.length hay - n do
      if String.sub hay i n = sub then found := true
    done;
  !found

let count_sub hay sub =
  let n = String.length sub in
  let c = ref 0 in
  if n > 0 then
    for i = 0 to String.length hay - n do
      if String.sub hay i n = sub then incr c
    done;
  !c

let html_of slides = Render.html (Deck.v ~title:"render suite" ~author:"A. Author" slides)

(* the first occurrence of [sub] in [hay] at or after [from] *)
let index_from_sub hay from sub =
  let n = String.length sub in
  let rec loop i =
    if i + n > String.length hay then None
    else if String.sub hay i n = sub then Some i
    else loop (i + 1)
  in
  loop (max 0 from)

(* the runtime is the last bare <script> block: extract it for node *)
let runtime_js html =
  let tag = "<script>" in
  let tlen = String.length tag in
  let last =
    let rec loop i best =
      if i + tlen > String.length html then best
      else loop (i + 1) (if String.sub html i tlen = tag then Some i else best)
    in
    loop 0 None
  in
  match (last, index_from_sub html 0 "</script>") with
  | Some i, _ when index_from_sub html i "</script>" <> None ->
    let close = Option.get (index_from_sub html i "</script>") in
    String.sub html (i + tlen) (close - i - tlen)
  | _ -> ""

(* ------------------------------------------------------------------ *)
(* Fixtures                                                            *)

let rich_deck () =
  let module S = Slide in
  [
    S.slide [ S.h1 "Hello"; S.bullets [ "a"; "b" ] ];
    S.slide ~title:"two"
      [
        S.math {tex|e^{i\pi} + 1 = 0|tex};
        S.rich [ `S "see "; `Math {tex|\int_0^1 x\,dx|tex}; `S " and "; `Cite "lab, 2024" ];
        S.rich [ `S "ref "; `Ref "eq:q" ];
      ];
  ]

(* ------------------------------------------------------------------ *)

let determinism =
  group "determinism"
    [
      test "two fresh decks render byte-identically" (fun () ->
          equal string (html_of (rich_deck ())) (html_of (rich_deck ())));

      test "numbering is deterministic too" (fun () ->
          let a = Render.html (Components.number (Deck.v (rich_deck ()))) in
          let b = Render.html (Components.number (Deck.v (rich_deck ()))) in
          equal string a b);
    ]

let document =
  let html = html_of (rich_deck ()) in
  group "document shape"
    [
      test "doctype and title" (fun () ->
          starts_with ~prefix:"<!DOCTYPE html>" html;
          contains ~sub:"<title>render suite</title>" html);

      test "the owner's taste is the default theme" (fun () ->
          contains ~sub:"--bg:#000000;" html;
          contains ~sub:"--fg:#d0d0d0;" html;
          contains ~sub:"--accent:#f97316;" html);

      test "CMBright: six CMU font-faces, four KaTeX_Main overrides" (fun () ->
          equal int 6 (count_sub html {|font-family:"CMU|});
          equal int 4 (count_sub html {|font-family:"KaTeX_Main"|}));

      test "KaTeX CSS loads before the overrides that replace its fonts" (fun () ->
          (* S16: @font-face resolves in reverse source order, so the
             KaTeX_Main override must come after the KaTeX stylesheet *)
          let css = require_some (index_from_sub html 0 "/vendor/katex.min.css") in
          let over = require_some (index_from_sub html 0 {|font-family:"KaTeX_Main"|}) in
          is_true (css < over));

      test "vendored KaTeX and fonts, no CDN" (fun () ->
          contains ~sub:"/vendor/katex.min.js" html;
          contains ~sub:"/vendor/katex.min.css" html;
          contains ~sub:"/vendor/fonts/CMU-Bright-Regular.otf" html;
          not_contains ~sub:"https://cdn" html);

      test "runtime JS is embedded and parses (node --check)" (fun () ->
          if Sys.command "command -v node >/dev/null 2>&1" <> 0 then
            skip ~reason:"node is not installed" ();
          let js = runtime_js html in
          is_true (String.length js > 1000);
          let f = Filename.temp_file "shine-runtime" ".js" in
          let oc = open_out f in
          output_string oc js;
          close_out oc;
          let ok = Sys.command (Printf.sprintf "node --check %s" (Filename.quote f)) = 0 in
          Sys.remove f;
          is_true ok);
    ]

let fragments =
  group "fragments (Beamer semantics)"
    [
      test "bullets ~frag reveal one per press, first visible" (fun () ->
          let html =
            html_of
              [
                Slide.slide
                  [ Slide.bullets ~frag:true [ "one"; "two"; "three" ] ];
              ]
          in
          (* three items: steps 1..3, only items 2 and 3 carry data-step *)
          contains ~sub:{|data-step="2"|} html;
          contains ~sub:{|data-step="3"|} html;
          equal int 1 (count_sub html {|data-step="3"|});
          contains ~sub:{|data-steps="3"|} html);

      test "pause bumps the step counter" (fun () ->
          let html =
            html_of [ Slide.slide [ Slide.txt "a"; Slide.pause; Slide.txt "b" ] ]
          in
          contains ~sub:{|data-step="2"|} html;
          contains ~sub:{|data-steps="2"|} html);

      test "only n pins an absolute step window" (fun () ->
          let html =
            html_of [ Slide.slide [ Slide.only 2 (Slide.txt "x") ] ]
          in
          contains ~sub:{|data-step="2"|} html;
          contains ~sub:{|data-until="2"|} html);

      test "from ~until bounds a fragment" (fun () ->
          let html =
            html_of
              [ Slide.slide [ Slide.from ~until:4 2 (Slide.txt "x") ] ]
          in
          contains ~sub:{|data-step="2"|} html;
          contains ~sub:{|data-until="4"|} html);

      test "steps: first element immediate, rest one per press" (fun () ->
          let html =
            html_of
              [
                Slide.slide
                  [ Slide.steps [ Slide.txt "a"; Slide.txt "b"; Slide.txt "c" ] ];
              ]
          in
          contains ~sub:{|data-step="2"|} html;
          contains ~sub:{|data-step="3"|} html;
          contains ~sub:{|data-steps="3"|} html);
    ]

let placement =
  let anchor_of = function
    | "NW" -> `NW | "N" -> `N | "NE" -> `NE | "W" -> `W | "Center" -> `Center
    | "E" -> `E | "SW" -> `SW | "S" -> `S | "SE" -> `SE
    | _ -> assert false
  in
  let rows =
    [
      ("NW", "translate(0,0)"); ("N", "translate(-50%,0)");
      ("NE", "translate(-100%,0)"); ("W", "translate(0,-50%)");
      ("Center", "translate(-50%,-50%)"); ("E", "translate(-100%,-50%)");
      ("SW", "translate(0,-100%)"); ("S", "translate(-50%,-100%)");
      ("SE", "translate(-100%,-100%)");
    ]
  in
  group "placement"
    [
      cases "all nine anchors pin by translate" ~id:fst rows (fun (name, tr) ->
          let html =
            html_of
              [
                Slide.slide
                  [ Slide.txt ~at:(500., 500.) ~anchor:(anchor_of name) "x" ];
              ]
          in
          contains ~sub:tr html);

      test "Slide.place repositions an element" (fun () ->
          let el = Slide.place (100., 200.) (Components.stat ~label:"l" "v") in
          let html = html_of [ Slide.slide [ el ] ] in
          contains ~sub:"left:100px;top:200px;" html);

      test "components take ~at and keep their anchor" (fun () ->
          let html =
            html_of
              [
                Slide.slide
                  [ Components.callout ~at:(1500., 900.) ~anchor:`SE [ `S "c" ] ];
              ]
          in
          contains ~sub:"left:1500px;top:900px;" html;
          contains ~sub:"translate(-100%,-100%)" html);
    ]

let magic_move =
  group "magic move"
    [
      test "shared keys are marked on both slides" (fun () ->
          let html =
            html_of
              [
                Slide.slide [ Slide.txt ~key:"k" ~at:(100., 100.) "a" ];
                Slide.slide [ Slide.txt ~key:"k" ~at:(900., 100.) "b" ];
              ]
          in
          equal int 2 (count_sub html {|data-shine-key="k"|}));
    ]

let media =
  group "media markup"
    [
      test "images resolve under /assets" (fun () ->
          let html = html_of [ Slide.slide [ Slide.image ~w:10. "d/img.png" ] ] in
          contains ~sub:{|src="/assets/d/img.png"|} html);

      test "absolute paths pass through" (fun () ->
          let html = html_of [ Slide.slide [ Slide.image ~w:10. "/abs.svg" ] ] in
          contains ~sub:{|src="/abs.svg"|} html;
          not_contains ~sub:"/assets//abs.svg" html);

      test "video: controls by default; opts ride along" (fun () ->
          let html =
            html_of
              [
                Slide.slide
                  [ Slide.video ~w:10. ~autoplay:true ~muted:true ~poster:"p.jpg" "v.mp4" ];
              ]
          in
          contains ~sub:"shine-video" html;
          contains ~sub:"autoplay" html;
          contains ~sub:"muted" html;
          contains ~sub:{|poster="/assets/p.jpg"|} html;
          contains ~sub:{|src="/assets/v.mp4"|} html);
    ]

let markup =
  group "rich-text runs"
    [
      test "math carries its TeX for KaTeX" (fun () ->
          let html = html_of (rich_deck ()) in
          contains ~sub:"shine-math" html;
          contains ~sub:{|data-tex="e^{i\pi} + 1 = 0"|} html);

      test "citations and refs are marked inline" (fun () ->
          let html = html_of (rich_deck ()) in
          contains ~sub:"shine-cite-run" html;
          contains ~sub:"lab, 2024" html;
          contains ~sub:{|data-ref="eq:q"|} html);
    ]

let () = exit (run "shine-render" [ determinism; document; fragments; placement; magic_move; media; markup ])
