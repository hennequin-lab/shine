(* The eyes-free view: ASCII boxes at true canvas coordinates, warnings
   listed per slide, nested children drawn inside their containers. *)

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

let count hay sub =
  let n = String.length sub in
  let c = ref 0 in
  if n > 0 then
    for i = 0 to String.length hay - n do
      if String.sub hay i n = sub then incr c
    done;
  !c

let preview slides = Preview.deck (Deck.v slides) []

let () =
  let headers =
    group "headers and boxes"
      [
        test "slides are numbered, in order" (fun () ->
            let txt =
              preview
                [
                  Slide.slide [ Slide.h1 "one" ];
                  Slide.slide ~title:"two" [ Slide.txt "x" ];
                  Slide.slide ~title:"three" [ Slide.txt "y" ];
                ]
            in
            starts_with ~prefix:"== slide 1/" txt;
            in_order ~subs:[ "== slide 1/"; "== slide 2/"; "== slide 3/" ] txt);

        test "elements draw as boxes with corners" (fun () ->
            let txt =
              preview
                [
                  Slide.slide
                    [
                      Slide.txt ~at:(100., 200.) ~w:400. "placed";
                      Slide.txt ~at:(900., 400.) ~w:300. "other";
                    ];
                ]
            in
            at_least int ~than:8 (count txt "+"));

        test "flow content stacks top-down, in order" (fun () ->
            let txt =
              preview
                [
                  Slide.slide
                    [ Slide.image ~w:300. "top.png"; Slide.image ~w:300. "bottom.png" ];
                ]
            in
            (* preview tags carry the element kind + content: [I src] *)
            let idx s =
              match
                List.find_index (fun l -> has l s)
                  (String.split_on_char '\n' txt)
              with
              | Some i -> i
              | None -> -1
            in
            is_true (idx "I top.png" >= 0);
            is_true (idx "I bottom.png" >= 0);
            is_true (idx "I top.png" < idx "I bottom.png"));

        test "nested children draw inside their container" (fun () ->
            let txt =
              preview
                [
                  Slide.slide
                    [ Slide.col [ Slide.txt "inner one"; Slide.txt "inner two" ] ];
                ]
            in
            (* container box + two child boxes = 12 corners *)
            at_least int ~than:12 (count txt "+"));
      ]
  in
  let warnings =
    group "diagnostics"
      [
        test "audit warnings are listed under their slide" (fun () ->
            let deck =
              Deck.v [ Slide.slide [ Slide.image ~at:(0., 0.) ~w:10. "gone.png" ] ]
            in
            let diags = Audit.deck ~assets:"no-such-dir" deck in
            let txt = Preview.deck deck diags in
            contains ~sub:"missing asset" txt);
      ]
  in
  exit (run "shine-preview" [ headers; warnings ])
