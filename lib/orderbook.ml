open! Core

type side =
  | Bid
  | Ask
[@@deriving sexp_of, equal]

type level =
  { px : float
  ; size : float
  }
[@@deriving sexp_of, compare]

type sweep_quote =
  { avg_px : float
  ; filled_size : float
  ; notional_usd : float
  ; levels_used : int
  }
[@@deriving sexp_of]

type t =
  { bids : float Float.Map.t
  ; asks : float Float.Map.t
  }
[@@deriving sexp_of]

let empty = { bids = Float.Map.empty; asks = Float.Map.empty }

let update_map m ~px ~size =
  if (not (Float.is_finite px)) || Float.( <= ) px 0.0
  then m
  else if (not (Float.is_finite size)) || Float.( <= ) size 0.0
  then Map.remove m px
  else Map.set m ~key:px ~data:size
;;

let set_level t ~side ~px ~size =
  match side with
  | Bid -> { t with bids = update_map t.bids ~px ~size }
  | Ask -> { t with asks = update_map t.asks ~px ~size }
;;

let replace_side t ~side ~levels =
  let m =
    List.fold levels ~init:Float.Map.empty ~f:(fun acc (px, size) ->
      update_map acc ~px ~size)
  in
  match side with
  | Bid -> { t with bids = m }
  | Ask -> { t with asks = m }
;;

let best_bid t =
  Map.max_elt t.bids |> Option.map ~f:(fun (px, size) -> { px; size })
;;

let best_ask t =
  Map.min_elt t.asks |> Option.map ~f:(fun (px, size) -> { px; size })
;;

let mid t =
  match best_bid t, best_ask t with
  | Some b, Some a -> Some (0.5 *. (b.px +. a.px))
  | _ -> None
;;

let spread t =
  match best_bid t, best_ask t with
  | Some b, Some a -> Some (a.px -. b.px)
  | _ -> None
;;

let sweep t ~side ~size ~require_full =
  if (not (Float.is_finite size)) || Float.( <= ) size 0.0
  then None
  else (
    let levels =
      match side with
      | Ask -> Map.to_alist ~key_order:`Increasing t.asks
      | Bid -> Map.to_alist ~key_order:`Decreasing t.bids
    in
    let remaining = ref size in
    let notional = ref 0.0 in
    let filled = ref 0.0 in
    let used = ref 0 in
    List.iter levels ~f:(fun (px, avail) ->
      if Float.( > ) !remaining 1e-12
      then (
        let take = Float.min !remaining avail in
        remaining := !remaining -. take;
        filled := !filled +. take;
        notional := !notional +. (take *. px);
        Int.incr used));
    if Float.( <= ) !filled 0.0 || (require_full && Float.( > ) !remaining 1e-9)
    then None
    else
      Some
        { avg_px = !notional /. !filled
        ; filled_size = !filled
        ; notional_usd = !notional
        ; levels_used = !used
        })
;;
