open! Core

type params =
  { margin : float
  ; shield_edge : float
  ; px_lo : float
  ; px_hi : float
  ; tte_lo_s : float
  ; tte_hi_s : float
  ; shares : float
  ; max_fills_per_side : int
  }
[@@deriving sexp_of]

type market_state =
  { up_fills : int
  ; dn_fills : int
  }
[@@deriving sexp_of, equal]

type action =
  | No_quote
  | Quote_bid of
      { side : Shield.side
      ; px : float
      ; fv : float
      ; shares : float
      }
[@@deriving sexp_of]

type fill_event =
  | No_hit
  | Shield_cancel of
      { side : Shield.side
      ; bid_px : float
      ; fv_lat : float
      ; edge_lat : float
      }
  | Filled of
      { side : Shield.side
      ; bid_px : float
      ; trade_px : float
      ; fv_lat : float
      ; shares : float
      }
[@@deriving sexp_of]

let default_params ~margin ~tte_hi_s =
  { margin
  ; shield_edge = 0.010
  ; px_lo = 0.05
  ; px_hi = 0.95
  ; tte_lo_s = 15.0
  ; tte_hi_s
  ; shares = 5.0
  ; max_fills_per_side = 1
  }
;;

let empty_state = { up_fills = 0; dn_fills = 0 }

let floor_cent px = Float.round_down (px *. 100.0 +. 1e-9) /. 100.0

let side_fv ~side ~fv_up =
  match side with
  | Shield.Up -> fv_up
  | Shield.Down -> 1.0 -. fv_up
;;

let fills_on_side state = function
  | Shield.Up -> state.up_fills
  | Shield.Down -> state.dn_fills
;;

let inc_fill state = function
  | Shield.Up -> { state with up_fills = state.up_fills + 1 }
  | Shield.Down -> { state with dn_fills = state.dn_fills + 1 }
;;

let quote_bid params ~state ~side ~fv_up ~tte_s =
  if Float.(tte_s < params.tte_lo_s || tte_s > params.tte_hi_s)
  then No_quote
  else if fills_on_side state side >= params.max_fills_per_side
  then No_quote
  else (
    let fv = side_fv ~side ~fv_up in
    let px = floor_cent (fv -. params.margin) in
    if Float.(px < params.px_lo || px > params.px_hi)
    then No_quote
    else Quote_bid { side; px; fv; shares = params.shares })
;;

let evaluate_trade params ~state ~side ~bid_px ~trade_px ~fv_up_lat ~require_thru_1c =
  if fills_on_side state side >= params.max_fills_per_side
  then No_hit, state
  else (
    let hit_thr = if require_thru_1c then bid_px -. 0.01 else bid_px in
    if Float.(trade_px > hit_thr +. 1e-9)
    then No_hit, state
    else (
      let fv_lat = side_fv ~side ~fv_up:fv_up_lat in
      let edge_lat = fv_lat -. bid_px in
      if Float.(edge_lat < params.shield_edge)
      then Shield_cancel { side; bid_px; fv_lat; edge_lat }, state
      else (
        let event = Filled { side; bid_px; trade_px; fv_lat; shares = params.shares } in
        event, inc_fill state side)))
;;

let settle_pnl ~shares ~side ~bid_px ~winner =
  let payout = if Shield.equal_side side winner then 1.0 else 0.0 in
  shares *. (payout -. bid_px)
;;
