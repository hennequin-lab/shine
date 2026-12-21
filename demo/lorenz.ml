(* A little presentation on the Lorenz attractor — and a working demo
   of shine's live channels (M9): the system is integrated in this
   binary, in plain OCaml with no numerical-stack dependency, and the
   slides steer it over SSE while it draws.

   Run:    dune exec ./demo/lorenz.exe       (http://localhost:8766) *)

open Shine

(* ------------------------------------------------------------------ *)
(* The system: Lorenz 1963, integrated by Euler at 6 ms, with a trail
   and an auto-fitted view (fx0..fx1, fz0..fz1) that follows the
   trajectory — and the fixed-point skeleton — with an exponential
   ease, so steering rho resizes the butterfly instead of pushing it
   out of frame: one scale for both axes, centred. *)

module Model = struct
  type st =
    { x : float; y : float; z : float
    ; sigma : float; rho : float; beta : float
    ; trail : (float * float * float) list
    ; fx0 : float; fx1 : float; fz0 : float; fz1 : float
    }

  let raw () =
    { x = 0.1; y = 0.; z = 0.
    ; sigma = 10.; rho = 28.; beta = 8. /. 3.
    ; trail = []
    ; fx0 = -22.; fx1 = 22.; fz0 = 0.; fz1 = 50. }

  let rec drop_last = function
    | [] | [ _ ] -> []
    | x :: xs -> x :: drop_last xs

  (* the window the frame should hold: the classic footprint, the wings
     implied by the fixed points (rho - 1 and their spread), and
     whatever the trail actually reaches *)
  let target st =
    let c = sqrt (st.beta *. max 0. (st.rho -. 1.)) in
    let x0 = ref (-22.) and x1 = ref 22.
    and z0 = ref 0. and z1 = ref 50. in
    if c > 0. then begin
      z0 := min !z0 (st.rho -. 1. -. 1.6 *. c);
      z1 := max !z1 (st.rho -. 1. +. 1.6 *. c)
    end;
    List.iter
      (fun (x, _, z) ->
         x0 := min !x0 x; x1 := max !x1 x;
         z0 := min !z0 z; z1 := max !z1 z)
      st.trail;
    (!x0, !x1, !z0, !z1)

  let lerp a b t = a +. t *. (b -. a)

  let step st =
    let dt = 0.006 in
    let dx = st.sigma *. (st.y -. st.x) in
    let dy = st.x *. (st.rho -. st.z) -. st.y in
    let dz = st.x *. st.y -. st.beta *. st.z in
    let st =
      { st with
        x = st.x +. dt *. dx
      ; y = st.y +. dt *. dy
      ; z = st.z +. dt *. dz
      }
    in
    let trail = (st.x, st.y, st.z) :: st.trail in
    let trail =
      if List.length trail > 900 then drop_last trail else trail
    in
    let tx0, tx1, tz0, tz1 = target st in
    let a = 0.06 in
    { st with
      trail
    ; fx0 = lerp st.fx0 tx0 a
    ; fx1 = lerp st.fx1 tx1 a
    ; fz0 = lerp st.fz0 tz0 a
    ; fz1 = lerp st.fz1 tz1 a }

  (* warm the system so even the baked first frame shows the attractor *)
  let rec warm st n = if n <= 0 then st else warm (step st) (n - 1)
  let init () = warm (raw ()) 600

  let on_input st (x : Live.input) =
    match x with
    | Num ("sigma", v) -> { st with sigma = v }
    | Num ("rho", v) -> { st with rho = v }
    | Num ("beta", v) -> { st with beta = v }
    | Vec2 ("seed", ux, uy) ->
      { st with x = (ux -. 0.5) *. 30.; y = (uy -. 0.5) *. 30.; trail = [] }
    | Fire "reset" -> init ()
    | _ -> st

  let view st =
    let w, h = 760., 620. in
    let m = 44. in
    let ew = max 1e-3 (st.fx1 -. st.fx0) and eh = max 1e-3 (st.fz1 -. st.fz0) in
    let s = min ((w -. 2. *. m) /. ew) ((h -. 2. *. m) /. eh) in
    let cx = (st.fx0 +. st.fx1) /. 2. and cz = (st.fz0 +. st.fz1) /. 2. in
    let px x = (w /. 2.) +. (x -. cx) *. s in
    let pz z = (h /. 2.) -. (z -. cz) *. s in
    let pts =
      List.map (fun (x, _, z) -> Printf.sprintf "%.1f,%.1f" (px x) (pz z)) st.trail
    in
    let head =
      match st.trail with
      | (x, _, z) :: _ ->
        Printf.sprintf {|<circle cx="%.1f" cy="%.1f" r="5" fill="#f97316"/>|}
          (px x) (pz z)
      | [] -> ""
    in
    Printf.sprintf
      {|<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 760 620" width="760" height="620">
<rect x="8" y="8" width="744" height="604" rx="14" fill="#0e141d"/>
<polyline fill="none" stroke="#d0d0d0" stroke-opacity="0.8" stroke-width="1.5" stroke-linejoin="round" points="%s"/>
%s</svg>|}
      (String.concat " " pts) head
end

let lorenz =
  Live.channel ~id:"lorenz" ~state:(Model.init ()) ~on_input:Model.on_input
    ~tick:(0.03, Model.step) ~render:Model.view ()

(* ------------------------------------------------------------------ *)

let deck =
  let module S = Slide in
  let module C = Components in
  Deck.v ~title:"The Lorenz attractor — live"
    ~author:"shine · live channels"
    [
      (* ============ 1. TITLE ============ *)
      C.title_slide ~author:"shine · live channels" "The Lorenz attractor";

      (* ============ 2. THE SYSTEM ============ *)
      S.slide ~title:"The system" ~sub:"Lorenz, 1963 — deterministic chaos in three lines"
        ~time:1.5
        ~notes:
          "Three ODEs, one nonlinearity (the xy coupling into z), and \\\
           everything else follows: at sigma=10, rho=28, beta=8/3 the \\\
           trajectory settles onto the butterfly and never repeats. The \\\
           equations are the whole model — the next slide runs them, here, \\\
           in this binary."
        [
          C.eq {tex|
\begin{aligned}
\dot x &= \sigma\,(y - x)\\
\dot y &= x\,(\rho - z) - y\\
\dot z &= x\,y - \beta z
\end{aligned}|tex};
          S.pause;
          S.bullets ~frag:true
            [ "σ — swirl rate";
              "ρ — instability: the wings live near ρ − 1";
              "β — damping of the vertical" ];
        ];

      (* ============ 3. LIVE ============ *)
      S.slide ~title:"Steer it" ~sub:"this slide runs inside this binary"
        ~time:3.0
        ~notes:
          "Everything on this slide is computed live: the channel state is \\\
           plain OCaml integrated at ~33 frames per second while anyone is \\\
           watching. Drag the sliders to change the system; click the pane \\\
           to re-seed the trajectory; reset starts over. The view fits \\\
           itself, so no parameter escapes the frame. No plotting library, \\\
           no numerical stack — shine only transports strings and inputs."
        [
          S.Live.pane ~at:(230., 250.) ~w:760. ~h:620. ~pick:"seed" lorenz;
          S.col ~at:(1070., 290.) ~w:620.
            [
              S.Live.slider lorenz ~wid:"sigma" ~label:"σ — swirl rate"
                ~min:4. ~max:20. ~init:10. ();
              S.Live.slider lorenz ~wid:"rho" ~label:"ρ — instability"
                ~min:10. ~max:45. ~init:28. ();
              S.Live.slider lorenz ~wid:"beta" ~label:"β — damping"
                ~min:1. ~max:6. ~init:(8. /. 3.) ();
              S.gap 18.;
              S.Live.button lorenz ~wid:"reset" ~label:"reset" ();
              S.rich ~size:22.
                [ `S "click the pane to re-seed the trajectory" ];
            ];
          S.txt ~at:(230., 945.) ~size:24. ~color:Theme.muted
            "state: plain OCaml · fold: on_input · clock: tick 0.03 s · \
             view: render → SVG → SSE";
        ];

      (* ============ 4. WHAT YOU STEERED ============ *)
      S.slide ~title:"What you just steered" ~sub:"the live-channel loop"
        ~time:1.0
        ~notes:
          "The architecture, in one breath: the deck program owns the state; \\\
           widgets POST inputs that fold it; a tick advances it while anyone \\\
           watches; render turns it into SVG; every pane subscribed to the \\\
           channel receives each frame over SSE. The numerics and the \\\
           drawing live in the application — shine carries strings and \\\
           inputs, and nothing else. Swap the Lorenz module for a network \\\
           model or a 23-DoF arm and nothing else changes."
        [
          S.bullets ~frag:true
            [ "the channel's state is ordinary OCaml, in this binary";
              "widget inputs fold it; a tick advances it while anyone watches";
              "render → SVG → SSE: every pane sees every frame";
              "shine carries strings and inputs — the numerics are yours" ];
          S.pause;
          C.callout ~at:(960., 780.) ~anchor:`Center [ `S "swap the model, keep the slide" ];
        ];
    ]

(* its own dist dir: a second loop on this tree must not fight the
   first over _dist *)
let () =
  Shine.Dev.main ~target:"demo/lorenz.exe" ~port:8766 ~dist:"_dist_lorenz"
    (fun ~dist ~assets -> Shine.Write.dir ~dir:dist ~assets deck)
