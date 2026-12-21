open Repr

let sprintf = Printf.sprintf

(* ------------------------------------------------------------------ *)
(* plumbing: semantic classes and label transports                      *)

(* components speak in stable classes; the stylesheet is the one place
   their look is decided *)
let with_cls cls (e : el) = { e with cls = cls @ e.cls }

(* absolute placement for the zoo: same semantics as the constructors'
   [?at]/[?anchor] *)
let placed ?at ?anchor (e : el) =
  match at with
  | Some (x, y) -> Slide.place ?anchor (x, y) e
  | None -> (
    match anchor with Some a -> { e with anchor = Some a } | None -> e)

(* labels and references travel through [id]s and Markup's [`Ref] runs;
   [number] resolves them (called automatically by the pipeline) *)
let label_id kind k = "shine-label:" ^ kind ^ ":" ^ k

let format kind n =
  match kind with
  | "eq" -> sprintf "(%d)" n
  | "fig" -> sprintf "Figure %d" n
  | "slide" -> sprintf "slide %d" n
  | k -> sprintf "%s %d" k n


(* "shine-label:eq:eq:main" -> Some ("eq", "eq:main"); labels may contain ':' *)
let parse_label_id (id : string) : (string * string) option =
  let prefix = "shine-label:" in
  let n = String.length prefix in
  if String.length id <= n || String.sub id 0 n <> prefix then None
  else
    let rest = String.sub id n (String.length id - n) in
    match String.index_opt rest ':' with
    | Some i -> Some (String.sub rest 0 i, String.sub rest (i + 1) (String.length rest - i - 1))
    | None -> None

let number (d : deck) : deck =
  let labels : (string, string * int) Hashtbl.t = Hashtbl.create 16 in
  let counters : (string, int) Hashtbl.t = Hashtbl.create 8 in
  let next kind =
    let n = 1 + (try Hashtbl.find counters kind with Not_found -> 0) in
    Hashtbl.replace counters kind n;
    n
  in
  (* pass 1: collect labels in document order *)
  let rec collect (e : el) =
    (match (e.id, Option.bind e.id parse_label_id) with
    | Some _, Some (kind, k) when kind <> "slide" ->
      Hashtbl.replace labels k (kind, next kind)
    | _ -> ());
    match e.kind with
    | Col { els; _ } | Row { els; _ } | Stack els -> List.iter collect els
    | _ -> ()
  in
  List.iteri
    (fun i (s : slide) ->
      List.iter
        (fun (e : el) ->
          (match Option.bind e.id parse_label_id with
          | Some ("slide", k) -> Hashtbl.replace labels k ("slide", i + 1)
          | _ -> ());
          collect e)
        s.els)
    d.slides;
  (* pass 2: rewrite [`Ref] runs *)
  let rewrite_run = function
    | `Ref k -> (
      match Hashtbl.find_opt labels k with
      | Some (kind, n) -> `S (format kind n)
      | None -> `Ref k (* stays; rendered "?", audit warns *)
      )
    | r -> r
  in
  let rec map_el (e : el) : el = { e with kind = map_kind e.kind }
  and map_kind (k : el_kind) : el_kind =
    match k with
    | Rich runs -> Rich (List.map rewrite_run runs)
    | Bullets_rich b ->
        Bullets_rich
          { b with items = List.map (List.map rewrite_run) b.items }
    | Col c -> Col { c with els = List.map map_el c.els }
    | Row c -> Row { c with els = List.map map_el c.els }
    | Stack els -> Stack (List.map map_el els)
    | _ -> k
  in
  {
    d with
    slides =
      List.map (fun (s : slide) -> { s with els = List.map map_el s.els }) d.slides;
  }

(* ------------------------------------------------------------------ *)

let full_width () = fst Theme.canvas -. 2. *. Theme.pad

(* unnumbered by default: just the display equation; [~label] opts into
   the deck-wide [(n)] numbering (rarely needed in talks); [~where] adds
   the classic "where τ is …" annotation line *)
let eq ?at ?anchor ?label ?where src =
  let main =
    match label with
    | Some k ->
      let w = full_width () in
      with_cls [ "shine-figure" ]
        {
          (Slide.row ~gap:24. ~w
             [
               Slide.math ~display:true ~w:(w -. 170.) src;
               Slide.rich ~w:140. ~align:`Right [ `Ref k ];
             ])
          with
          id = Some (label_id "eq" k);
        }
    | None -> Slide.math ~display:true src
  in
  match where with
  | None -> placed ?at ?anchor main
  | Some runs ->
    placed ?at ?anchor
    @@ with_cls [ "shine-eq" ]
      (Slide.col ~gap:6.
         [
           main;
           with_cls [ "shine-eq-where" ]
             (Slide.rich ~size:Theme.small_size ~color:Theme.muted runs);
         ])

let derivation ?at ?anchor lines =
  let line_el i (src, step) =
    let m = Slide.math src in
    let m = if i = 0 then m else with_cls [ "shine-deriv-line" ] m in
    match step with Some k -> Slide.from k m | None -> m
  in
  with_cls [ "shine-derivation" ]
    (Slide.col ~gap:10. (List.mapi line_el lines))

let figure ?at ?anchor ?label ?caption ~w src =
  let cap =
    match (label, caption) with
    | Some k, Some c -> `S "Figure " :: `Ref k :: `S " — " :: c
    | Some k, None -> [ `S "Figure "; `Ref k ]
    | None, Some c -> c
    | None, None -> []
  in
  placed ?at ?anchor
  @@ with_cls [ "shine-figure" ]
    {
      (Slide.col ~gap:10.
         [
           Slide.image ~w src;
           with_cls [ "shine-caption" ]
             (Slide.rich ~size:Theme.small_size ~color:Theme.muted cap);
         ])
      with
      id = (match label with Some k -> Some (label_id "fig" k) | None -> None);
    }

let slide ?label ?title ?sub ?bg ?notes ?pad els =
  let marker =
    match label with
    | Some k -> [ { Slide.empty with id = Some (label_id "slide" k) } ]
    | None -> []
  in
  Slide.slide ?title ?sub ?bg ?notes ?pad (marker @ els)

(* ------------------------------------------------------------------ *)
(* academic blocks                                                     *)

let thm ?at ?anchor kind ?name runs =
  placed ?at ?anchor @@ with_cls [ "shine-theorem" ]
    (Slide.col ~gap:6.
       [
         with_cls [ "shine-theorem-kind" ]
           (Slide.rich
              (`B (String.capitalize_ascii kind)
              ::
              (match name with
              | Some n -> [ `S (sprintf " (%s)" n) ]
              | None -> [])));
         Slide.rich runs;
       ])

let theorem ?at ?anchor ?name runs = placed ?at ?anchor (thm "Theorem" ?name runs)
let definition ?at ?anchor ?name runs = placed ?at ?anchor (thm "Definition" ?name runs)
let lemma ?at ?anchor ?name runs = placed ?at ?anchor (thm "Lemma" ?name runs)
let corollary ?at ?anchor ?name runs = placed ?at ?anchor (thm "Corollary" ?name runs)
let remark ?at ?anchor ?name runs = placed ?at ?anchor (thm "Remark" ?name runs)

let quotation ?at ?anchor ?author ?source runs =
  let attr =
    (match author with Some a -> [ `S ("— " ^ a) ] | None -> [])
    @ (match source with
      | Some s when author <> None -> [ `S (", " ^ s) ]
      | Some s -> [ `S s ]
      | None -> [])
  in
  placed ?at ?anchor @@ with_cls [ "shine-quotation" ]
    (Slide.col ~gap:8.
       [
         Slide.rich runs;
         (if attr = [] then Slide.empty
          else with_cls [ "shine-quotation-attr" ] (Slide.rich attr));
       ])

let algorithm ?at ?anchor ?(hl = []) lines =
  let line_el i (text, step) =
    let base =
      Slide.txt ~font:Theme.mono
        (if List.mem (i + 1) hl then text else text)
    in
    let base =
      if List.mem (i + 1) hl then with_cls [ "shine-alg-hl" ] base else base
    in
    match step with Some k -> Slide.from k base | None -> base
  in
  placed ?at ?anchor @@ with_cls [ "shine-algorithm" ]
    (Slide.col ~gap:2. (List.mapi line_el lines))

let bibliography ?at ?anchor refs =
  placed ?at ?anchor @@ with_cls [ "shine-bibliography" ]
    (Slide.col ~gap:8.
       (List.map
          (fun r -> Slide.rich ~size:Theme.small_size r)
          refs))

(* ------------------------------------------------------------------ *)
(* structure                                                           *)

let columns ?at ?anchor ?(gap = 48.) cols =
  let total = List.fold_left (fun acc (w, _) -> acc +. w) 0. cols in
  let avail = full_width () in
  placed ?at ?anchor @@ Slide.row ~gap
    (List.map
       (fun (w, els) -> Slide.col ~w:(w /. total *. avail) els)
       cols)

let section ?at ?anchor ?sub title =
  placed ?at ?anchor @@ with_cls [ "shine-section" ]
    (Slide.col ~gap:16.
       [
         Slide.h1 ~align:`Center ~size:(Theme.h1_size *. 1.5) title;
         (match sub with
         | Some s -> Slide.sub ~align:`Center s
         | None -> Slide.empty);
       ])

let agenda ?at ?anchor ?(current = 0) items =
  placed ?at ?anchor @@ with_cls [ "shine-agenda" ]
    (Slide.col ~gap:10.
       (List.mapi
          (fun i it ->
            Slide.txt
              ~color:
                (if i = current then Theme.accent else Theme.muted)
              (sprintf "%d.  %s" (i + 1) it))
          items))

let filmstrip ?at ?anchor ?(gap = 16.) ~w srcs =
  let n = max 1 (List.length srcs) in
  let iw = (w -. (gap *. float_of_int (n - 1))) /. float_of_int n in
  placed ?at ?anchor @@ Slide.row ~gap (List.map (fun s -> Slide.image ~w:iw s) srcs)

let compare ?at ?anchor ?(left_label = "before") ?(right_label = "after") l r =
  placed ?at ?anchor @@ columns ~gap:64.
    [
      ( 1.
      , [
          with_cls [ "shine-compare-box" ]
            (Slide.col ~gap:6.
               [
                 Slide.txt ~align:`Center ~color:Theme.muted left_label;
                 Slide.col l;
               ]);
        ] );
      ( 1.
      , [
          with_cls [ "shine-compare-box" ]
            (Slide.col ~gap:6.
               [
                 Slide.txt ~align:`Center ~color:Theme.muted right_label;
                 Slide.col r;
               ]);
        ] );
    ]

(* ------------------------------------------------------------------ *)

let callout ?at ?anchor ?(kind = `Info) runs =
  placed ?at ?anchor @@ with_cls
    [ "shine-callout"
    ; (match kind with `Info -> "" | `Warn -> "shine-callout-warn" | `Ok -> "shine-callout-ok")
    ]
    (Slide.col [ Slide.rich runs ])

let stat ?at ?anchor ~label value =
  placed ?at ?anchor @@ with_cls [ "shine-stat" ]
    (Slide.col ~gap:2.
       [
         Slide.txt ~align:`Center ~size:(Theme.h1_size *. 1.3) value;
         Slide.txt ~align:`Center ~size:Theme.small_size ~color:Theme.muted label;
       ])

(* ------------------------------------------------------------------ *)

(* ------------------------------------------------------------------ *)
(* citations and people                                                *)

(* [ Hennequin et al, PRE 2010 ] — darker grey, small *)
let ref ?at ?anchor text =
  placed ?at ?anchor
  @@ with_cls [ "shine-cite" ]
       (Slide.rich ~size:Theme.small_size [ `S ("[ " ^ text ^ " ]") ])

(* a face in a circular vignette, optionally named *)
let person ?(size = 160.) ?name ?at ?anchor src =
  let face =
    {
      (Slide.image ~w:size ~h:size src) with
      Repr.cls = [ "shine-face" ];
    }
  in
  placed ?at ?anchor
  @@ with_cls [ "shine-person" ]
       (Slide.col ~gap:8.
          [
            face;
            (match name with
            | Some n ->
              with_cls [ "shine-face-name" ]
                (Slide.txt ~size:Theme.small_size n)
            | None -> Slide.empty);
          ])

let people ?(size = 160.) ?(gap = 56.) ?at ?anchor persons =
  placed ?at ?anchor
  @@ Slide.row ~gap
       (List.map (fun (src, name) -> person ~size ?name src) persons)

let title_slide ?author ?venue ?date title =
  Slide.slide ~pad:340.
    [
      Slide.col ~gap:20.
        [
          Slide.h1 ~align:`Center ~size:120. title;
          (match author with
          | Some a -> Slide.sub ~align:`Center a
          | None -> Slide.empty);
          (match venue with
          | Some v -> Slide.txt ~align:`Center ~size:Theme.small_size ~color:Theme.muted v
          | None -> Slide.empty);
          (match date with
          | Some d -> Slide.txt ~align:`Center ~size:Theme.small_size ~color:Theme.muted d
          | None -> Slide.empty);
        ];
    ]

let thanks ?contact () =
  Slide.slide
    [
      Slide.col ~gap:16.
        [
          Slide.h1 ~align:`Center "Thanks!";
          (match contact with
          | Some c -> Slide.txt ~align:`Center ~color:Theme.muted c
          | None -> Slide.empty);
        ];
    ]
