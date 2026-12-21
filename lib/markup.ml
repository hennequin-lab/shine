type run =
  [ `S of string
  | `B of string
  | `I of string
  | `Code of string
  | `Colored of Theme.color * string
  | `Math of string
  | `Cite of string
  | `Ref of string
  | `Br
  ]

let rec run_html : run -> Tw_html.t = function
  | `S s -> Tw_html.txt s
  | `B s -> Tw_html.strong [ Tw_html.txt s ]
  | `I s -> Tw_html.em [ Tw_html.txt s ]
  | `Code s -> Tw_html.code [ Tw_html.txt s ]
  | `Colored (c, s) ->
    Tw_html.span ~at:[ Tw_html.At.style ("color:" ^ (c :> string)) ]
      [ Tw_html.txt s ]
  | `Math s ->
    Tw_html.span
      ~at:[ Tw_html.At.class' "shine-math"; Tw_html.At.v "data-tex" s ]
      []
  | `Cite t ->
    Tw_html.span
      ~at:[ Tw_html.At.class' "shine-cite-run" ]
      [ Tw_html.txt ("[ " ^ t ^ " ]") ]
  | `Ref k ->
    Tw_html.span
      ~at:[ Tw_html.At.class' "shine-ref"; Tw_html.At.v "data-ref" k ]
      [ Tw_html.txt "?" ]
  | `Br -> Tw_html.br ()

let runs_html runs = List.map run_html runs
