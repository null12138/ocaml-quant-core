open! Core

type kind =
  | Buy_all
  | Sell_all
[@@deriving sexp_of, equal]

type leg =
  { token_id : string
  ; label : string
  ; best_ask : float option
  ; ask_size : float
  ; best_bid : float option
  ; bid_size : float
  ; fee_rate : float
  ; fee_exponent : int
  ; accepting_orders : bool
  }
[@@deriving sexp_of]

type event =
  { slug : string
  ; neg_risk : bool
  ; augmented : bool
  ; legs : leg list
  }
[@@deriving sexp_of]

type plan_leg =
  { token_id : string
  ; limit_px : float
  ; size : float
  ; fee_per_share : float
  }
[@@deriving sexp_of]

type opportunity =
  { kind : kind
  ; slug : string
  ; n_legs : int
  ; sum_px : float
  ; fee_sum : float
  ; net_edge : float
  ; size : float
  ; est_profit_usd : float
  ; est_capital_usd : float
  ; exec_order : plan_leg list
  }
[@@deriving sexp_of]

type rejection =
  | Not_negrisk
  | Augmented_incomplete
  | Too_few_legs of int
  | Leg_not_accepting of string
  | Missing_quote of string
  | Insufficient_depth of float
  | Edge_below_min of float
[@@deriving sexp_of]

let leg_fee ~fee_rate ~fee_exponent ~px =
  if Float.( <= ) fee_rate 0.0 || fee_exponent <= 0
  then 0.0
  else (
    let base = Float.max 0.0 (px *. (1.0 -. px)) in
    fee_rate *. Float.int_pow base fee_exponent)
;;

let extract_quote leg ~kind =
  match kind with
  | Buy_all -> Option.map leg.best_ask ~f:(fun px -> px, leg.ask_size)
  | Sell_all -> Option.map leg.best_bid ~f:(fun px -> px, leg.bid_size)
;;

let evaluate ev ~kind ~min_net_edge ~min_size =
  if not ev.neg_risk
  then Error Not_negrisk
  else if ev.augmented
  then Error Augmented_incomplete
  else if List.length ev.legs < 3
  then Error (Too_few_legs (List.length ev.legs))
  else (
    let open Result.Let_syntax in
    let%bind priced =
      List.fold_result ev.legs ~init:[] ~f:(fun acc leg ->
        if not leg.accepting_orders
        then Error (Leg_not_accepting leg.label)
        else (
          match extract_quote leg ~kind with
          | None -> Error (Missing_quote leg.label)
          | Some (px, sz) ->
            let fee =
              leg_fee ~fee_rate:leg.fee_rate ~fee_exponent:leg.fee_exponent ~px
            in
            Ok ((leg, px, sz, fee) :: acc)))
    in
    let min_sz =
      List.fold priced ~init:Float.infinity ~f:(fun acc (_, _, sz, _) ->
        Float.min acc sz)
    in
    if Float.( < ) min_sz min_size
    then Error (Insufficient_depth min_sz)
    else (
      let sum_px, fee_sum =
        List.fold priced ~init:(0.0, 0.0) ~f:(fun (sp, sf) (_, px, _, fee) ->
          sp +. px, sf +. fee)
      in
      let net_edge =
        match kind with
        | Buy_all -> 1.0 -. sum_px -. fee_sum
        | Sell_all -> sum_px -. 1.0 -. fee_sum
      in
      if Float.( < ) net_edge min_net_edge
      then Error (Edge_below_min net_edge)
      else (
        let exec_order =
          List.sort priced ~compare:(fun (_, _, sz_a, _) (_, _, sz_b, _) ->
            Float.compare sz_a sz_b)
          |> List.map ~f:(fun (leg, px, _, fee) ->
            { token_id = leg.token_id; limit_px = px; size = min_sz; fee_per_share = fee })
        in
        let est_capital_usd =
          match kind with
          | Buy_all -> (sum_px +. fee_sum) *. min_sz
          | Sell_all -> min_sz
        in
        Ok
          { kind
          ; slug = ev.slug
          ; n_legs = List.length ev.legs
          ; sum_px
          ; fee_sum
          ; net_edge
          ; size = min_sz
          ; est_profit_usd = net_edge *. min_sz
          ; est_capital_usd
          ; exec_order
          })))
;;

let estimate_unwind_pnl_usd ~filled =
  List.fold filled ~init:0.0 ~f:(fun acc (leg, entry_px) ->
    let exit_bid = Option.value leg.best_bid ~default:0.0 in
    let exit_fee =
      leg_fee ~fee_rate:leg.fee_rate ~fee_exponent:leg.fee_exponent ~px:exit_bid
    in
    acc +. (exit_bid -. exit_fee -. entry_px))
;;
