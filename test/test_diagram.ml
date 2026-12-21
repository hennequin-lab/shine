(* Diagram → SVG geometry: the trimming, bowing, markers and sizing that
   were only ever verified by hand in S5.  Exact numbers where they are
   computable; shape-membership properties where they are not. *)

open Shine
open Windtrap

(* ------------------------------------------------------------------ *)
(* Path extraction and parsing                                         *)

(* every d="…" payload in the document, in order *)
let paths html =
  let sep = {|d="|} in
  let slen = String.length sep in
  let rec loop i acc =
    if i + slen > String.length html then List.rev acc
    else if String.sub html i slen = sep then
      let close = String.index_from html (i + slen) '"' in
      let payload = String.sub html (i + slen) (close - i - slen) in
      loop (close + 1) (payload :: acc)
    else loop (i + 1) acc
  in
  loop 0 []

(* token-shaped parsers: a straight edge is exactly [M x y L x y], a bowed
   one [M x y Q cx cy x y] — node boxes and markers carry more points, so
   shape alone selects the edge among all [d="…"] payloads *)
let line_of_path d =
  match String.split_on_char ' ' d with
  | [ "M"; ax; ay; "L"; bx; by ] ->
    Some ((float_of_string ax, float_of_string ay), (float_of_string bx, float_of_string by))
  | _ -> None

let quad_of_path d =
  match String.split_on_char ' ' d with
  | [ "M"; ax; ay; "Q"; cx; cy; bx; by ] ->
    Some
      ( (float_of_string ax, float_of_string ay)
      , (float_of_string cx, float_of_string cy)
      , (float_of_string bx, float_of_string by) )
  | _ -> None

let first_line_path html = List.find_map line_of_path (paths html)
let first_quad_path html = List.find_map quad_of_path (paths html)

let dist (x0, y0) (x1, y1) =
  let dx = x1 -. x0 and dy = y1 -. y0 in
  sqrt ((dx *. dx) +. (dy *. dy))

let render_diagram els =
  Render.html
    (Deck.v [ Slide.slide [ Slide.diagram (Diagram.draw els) ] ])

(* ------------------------------------------------------------------ *)
(* Trimming                                                            *)

(* two 80x40 boxes; the trimmed straight edge is exactly computable:
   centres (100,100) and (300,100), gap 3 + stroke/2 = 4, so the arrow
   runs (144,100) → (256,100) — the numbers S5 verified by hand *)
let box_deck =
  [
    Diagram.node ~name:"a" ~at:(100., 100.) ~w:80. ~h:40. (Diagram.txt "a");
    Diagram.node ~name:"b" ~at:(300., 100.) ~w:80. ~h:40. (Diagram.txt "b");
    Diagram.edge (Diagram.port "a" `E) (Diagram.port "b" `W);
  ]

(* trimmed endpoints sit [gap] pixels OUTSIDE the shape along the ray
   from its centre: stepping back [gap] lands exactly on the boundary.
   Pure geometry — no implementation math restated. *)
let boundary_membership name shape ~cx ~cy ~a ~b ~gap deck =
  test name (fun () ->
      let pa = fst (require_some (first_line_path (render_diagram deck))) in
      let dx, dy = (fst pa -. cx, snd pa -. cy) in
      let l = sqrt ((dx *. dx) +. (dy *. dy)) in
      let bx, by = (fst pa -. gap *. dx /. l, snd pa -. gap *. dy /. l) in
      let sx = (bx -. cx) /. a and sy = (by -. cy) /. b in
      let f =
        match shape with
        | `Ellipse -> (sx *. sx) +. (sy *. sy)
        | `Diamond -> abs_float sx +. abs_float sy
        | `Box -> max (abs_float sx) (abs_float sy)
      in
      equal (float 0.02) 1. f)

let trimming =
  group "edge trimming"
    [
      test "straight edge between two boxes is exact" (fun () ->
          let h = render_diagram box_deck in
          contains ~sub:{|M 144.0 100.0 L 256.0 100.0|} h);

      test "ports name nothing: draw raises" (fun () ->
          raises_match Exn.invalid_arg (fun () ->
              Diagram.draw
                [ Diagram.edge (Diagram.port "nope" `E) (Diagram.xy 0. 0.) ]));

      test "shift moves a trimmed endpoint by exactly its offset" (fun () ->
          let h =
            render_diagram
              [
                Diagram.node ~name:"a" ~at:(100., 100.) ~w:80. ~h:40. (Diagram.txt "a");
                Diagram.node ~name:"b" ~at:(300., 100.) ~w:80. ~h:40. (Diagram.txt "b");
                Diagram.edge
                  (Diagram.shift 10. 20. (Diagram.port "a" `E))
                  (Diagram.port "b" `W);
              ]
          in
          (* a's end is a's trim plus the offset: (144,100) + (10,20).
             b trims towards a's RAW shifted point (150,120), which bends
             its exit ray: (256.0, 105.9) — both exact. *)
          contains ~sub:{|M 154.0 120.0 L 256.0 105.9|} h);

      boundary_membership "ellipse trim lands on the boundary" `Ellipse
        ~cx:100. ~cy:100. ~a:40. ~b:20. ~gap:4.
        [
          Diagram.node ~name:"a" ~at:(100., 100.) ~w:80. ~h:40. ~shape:`Ellipse
            (Diagram.txt "a");
          Diagram.node ~name:"b" ~at:(300., 160.) ~w:80. ~h:40. (Diagram.txt "b");
          Diagram.edge (Diagram.port "a" `E) (Diagram.port "b" `W);
        ];

      boundary_membership "diamond trim lands on the boundary" `Diamond
        ~cx:100. ~cy:100. ~a:40. ~b:20. ~gap:4.
        [
          Diagram.node ~name:"a" ~at:(100., 100.) ~w:80. ~h:40. ~shape:`Diamond
            (Diagram.txt "a");
          Diagram.node ~name:"b" ~at:(300., 160.) ~w:80. ~h:40. (Diagram.txt "b");
          Diagram.edge (Diagram.port "a" `E) (Diagram.port "b" `W);
        ];
    ]

let bowing =
  group "curved edges"
    [
      test "quadratic control point is exact for a known bow" (fun () ->
          let h =
            render_diagram
              (box_deck
              @ [ Diagram.edge ~curve:0.5 (Diagram.port "a" `E) (Diagram.port "b" `W) ])
          in
          contains ~sub:{|M 144.0 100.0 Q 200.0 128.0 256.0 100.0|} h);

      test "the control point sits off the midpoint, perpendicular" (fun () ->
          let h =
            render_diagram
              [
                Diagram.node ~name:"a" ~at:(100., 100.) ~w:80. ~h:40. (Diagram.txt "a");
                Diagram.node ~name:"b" ~at:(300., 100.) ~w:80. ~h:40. (Diagram.txt "b");
                Diagram.edge ~curve:0.5 (Diagram.port "a" `E) (Diagram.port "b" `W);
              ]
          in
          let pa, ctrl, pb = require_some (first_quad_path h) in
          (* |ctrl − midpoint| = curve · |b − a| / 2, on the perpendicular *)
          let mx, my = ((fst pa +. fst pb) /. 2., (snd pa +. snd pb) /. 2.) in
          equal (float 0.05) (0.5 *. dist pa pb /. 2.) (dist ctrl (mx, my));
          let cross =
            ((fst ctrl -. fst pa) *. (snd pb -. snd pa))
            -. ((snd ctrl -. snd pa) *. (fst pb -. fst pa))
          in
          is_true (cross <> 0.));
    ]

let markers =
  group "arrowheads"
    [
      test "default head is the arrow marker; opts swap it" (fun () ->
          let h = render_diagram box_deck in
          contains ~sub:{|marker-end="url(#shine-arrow)"|} h;
          let h' =
            render_diagram
              (box_deck
              @ [ Diagram.edge ~head:`Open ~tail:`Dot (Diagram.port "a" `E) (Diagram.port "b" `W) ])
          in
          contains ~sub:{|url(#shine-open)|} h';
          contains ~sub:{|url(#shine-dot)|} h');
    ]

let sizing =
  group "extent"
    [
      test "explicit ~w/~h fixes the plane" (fun () ->
          let w, h = Diagram.size (Diagram.draw ~w:400. ~h:300. box_deck) in
          equal (pair (float 0.001) (float 0.001)) (400., 300.) (w, h));

      test "auto extent covers every node" (fun () ->
          let w, h = Diagram.size (Diagram.draw box_deck) in
          at_least (float 0.1) ~than:140. w;
          at_least (float 0.1) ~than:120. h);
    ]

let extras =
  group "labels, grids, maths"
    [
      test "free labels render as svg text" (fun () ->
          let h = render_diagram [ Diagram.label ~at:(50., 50.) "note" ] in
          contains ~sub:"note" h);

      test "grids draw line elements at the step" (fun () ->
          let h =
            render_diagram [ Diagram.grid ~step:40. (0., 0.) (160., 120.) ]
          in
          (* 5 vertical + 4 horizontal = 9 <line> elements *)
          let n =
            let s = "<line" in
            let slen = String.length s in
            let c = ref 0 in
            for i = 0 to String.length h - slen do
              if String.sub h i slen = s then incr c
            done;
            !c
          in
          equal int 9 n);

      test "math in a node typesets through foreignObject" (fun () ->
          let h =
            render_diagram
              [
                Diagram.node ~at:(100., 100.)
                  (Diagram.rich [ `Math {tex|e^{i\pi}|tex} ]);
              ]
          in
          contains ~sub:"foreignObject" h;
          contains ~sub:"shine-math" h);
    ]

let () =
  exit (run "shine-diagram" [ trimming; bowing; markers; sizing; extras ])
