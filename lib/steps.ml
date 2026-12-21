(** Internal: fragment-step resolution, shared by {!Render}, {!Audit} and
    {!Preview}.  No [.mli] on purpose. *)

open Repr

type walk = { cur : int; max : int }

let bump (w : walk) k until =
  let m = max w.max k in
  match until with Some u -> max m u | None -> m

(* the absolute step of [e] in walk [w], and the walk after it *)
let effective (w : walk) (e : el) : int * walk =
  let until = e.vis.until in
  match e.vis.from with
  | `At n -> (n, { w with max = bump w n until })
  | `Auto -> (w.cur, { w with max = bump w w.cur until })
  | `Plus d ->
    let n = w.cur + d in
    (n, { cur = n; max = bump w n until })

let pin n e = { e with vis = { from = `At n; until = e.vis.until } }

let rec resolve (w : walk) (e : el) : walk * el list =
  match e.kind with
  | Pause -> ({ w with cur = w.cur + 1 }, [])
  | Empty -> (w, [ e ])
  | Steps els ->
    (* first child appears immediately, each next one a press later: child [i]
       is pinned at [base + i].  Pinning (not [`Plus i], which bumps [cur]
       cumulatively and used to reveal children at 1, 2, 4, 7, … — a sparse
       press between each pair — found by the windtrap suite, S19) keeps the
       .mli contract: one child per keypress, no gaps.  The walk continues
       past the block, so a following [pause] steps beyond the last child. *)
    let base = w.cur in
    let n = List.length els in
    let pinned =
      List.mapi
        (fun i c ->
           match c.vis.from with
           | `Auto -> { c with vis = { from = `At (base + i); until = c.vis.until } }
           | _ -> c)
        els
    in
    let w', els' = resolve_els w pinned in
    ({ w' with cur = max w'.cur (base + max 0 (n - 1)) }, els')
  | Col { gap; pad; els } ->
    let n, w1 = effective w e in
    let w2, els' = resolve_els { w1 with cur = n } els in
    (w2, [ { (pin n e) with kind = Col { gap; pad; els = els' } } ])
  | Row { gap; pad; els } ->
    let n, w1 = effective w e in
    let w2, els' = resolve_els { w1 with cur = n } els in
    (w2, [ { (pin n e) with kind = Row { gap; pad; els = els' } } ])
  | Stack els ->
    let n, w1 = effective w e in
    let w2, els' = resolve_els { w1 with cur = n } els in
    (w2, [ { (pin n e) with kind = Stack els' } ])
  | Bullets ({ frag = Some true; _ } as b) ->
    let n, w1 = effective w e in
    let len = List.length b.items in
    let steps = List.init len (fun i -> n + i) in
    let w2 =
      {
        cur = (if len > 0 then n + len - 1 else w1.cur);
        max = List.fold_left (fun m s -> max m s) w1.max steps;
      }
    in
    (w2, [ { (pin n e) with kind = Bullets { b with item_steps = Some steps } } ])
  | Bullets_rich ({ frag = Some true; _ } as b) ->
    let n, w1 = effective w e in
    let len = List.length b.items in
    let steps = List.init len (fun i -> n + i) in
    let w2 =
      {
        cur = (if len > 0 then n + len - 1 else w1.cur);
        max = List.fold_left (fun m s -> max m s) w1.max steps;
      }
    in
    (w2, [ { (pin n e) with kind = Bullets_rich { b with item_steps = Some steps } } ])
  | _ ->
    let n, w' = effective w e in
    (w', [ pin n e ])

and resolve_els w els =
  List.fold_left
    (fun (w, acc) e ->
      let w', out = resolve w e in
      (w', acc @ out))
    (w, []) els
