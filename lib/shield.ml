open! Core

type side =
  | Up
  | Down
[@@deriving sexp_of, equal]

type params =
  { px_lo : float
  ; px_hi : float
  ; tte_lo_s : float
  ; tte_hi_s : float
  ; min_edge : float
  ; shield_edge : float
  }
[@@deriving sexp_of]

type quote_decision =
  | No_quote
  | Post_bid of
      { side : side
      ; px : float
      ; fv : float
      ; edge : float
      }
[@@deriving sexp_of]

type fill_decision =
  | Ignore
  | Accept_fill of
      { fv_18ms : float
      ; edge : float
      }
  | Cancel_toxic of
      { fv_18ms : float
      ; bid_px : float
      ; eff_px : float
      ; edge : float
      }
[@@deriving sexp_of]

let norm_cdf x =
  let a1 = 0.254829592 in
  let a2 = -0.284496736 in
  let a3 = 1.421413741 in
  let a4 = -1.453152027 in
  let a5 = 1.061405429 in
  let p = 0.3275911 in
  let sign = if Float.( < ) x 0.0 then -1.0 else 1.0 in
  let ax = Float.abs x /. Float.sqrt 2.0 in
  let t = 1.0 /. (1.0 +. (p *. ax)) in
  let poly = (((((a5 *. t) +. a4) *. t) +. a3) *. t +. a2) *. t +. a1 in
  let erf = 1.0 -. (poly *. t *. Float.exp (-.ax *. ax)) in
  0.5 *. (1.0 +. (sign *. erf))
;;

let fair_value_up ~spot_twap ~strike_twap ~sigma_1s ~tte_s =
  if Float.( <= ) strike_twap 0.0 || Float.( <= ) spot_twap 0.0
  then 0.5
  else (
    let denom = sigma_1s *. Float.sqrt (Float.max 1.0 tte_s) in
    if Float.( <= ) denom 1e-9
    then if Float.( >= ) spot_twap strike_twap then 0.999 else 0.001
    else (
      let z = Float.log (spot_twap /. strike_twap) /. denom in
      Float.clamp_exn (norm_cdf z) ~min:0.001 ~max:0.999))
;;

let round_tick px = Float.round_nearest (px *. 1000.0) /. 1000.0

let decide_quote p ~fv_up ~ask_up ~ask_dn ~tte_s =
  if Float.( < ) tte_s p.tte_lo_s || Float.( > ) tte_s p.tte_hi_s
  then No_quote
  else (
    let fv_dn = 1.0 -. fv_up in
    let cu = round_tick (Float.min (ask_up -. 0.01) (fv_up -. p.min_edge)) in
    let cd = round_tick (Float.min (ask_dn -. 0.01) (fv_dn -. p.min_edge)) in
    let eu =
      if Float.( >= ) cu p.px_lo && Float.( <= ) cu p.px_hi
      then fv_up -. cu
      else -9.0
    in
    let ed =
      if Float.( >= ) cd p.px_lo && Float.( <= ) cd p.px_hi
      then fv_dn -. cd
      else -9.0
    in
    if Float.( >= ) eu p.min_edge && Float.( >= ) eu ed
    then Post_bid { side = Up; px = cu; fv = fv_up; edge = eu }
    else if Float.( >= ) ed p.min_edge
    then Post_bid { side = Down; px = cd; fv = fv_dn; edge = ed }
    else No_quote)
;;

let check_fill_or_cancel p ~bid_side ~bid_px ~eff_px ~fv_up_18ms =
  if Float.( >= ) eff_px (bid_px -. 1e-9)
  then Ignore
  else (
    let fv_18ms =
      match bid_side with
      | Up -> fv_up_18ms
      | Down -> 1.0 -. fv_up_18ms
    in
    let edge = fv_18ms -. bid_px in
    if Float.( >= ) edge p.shield_edge
    then Accept_fill { fv_18ms; edge }
    else Cancel_toxic { fv_18ms; bid_px; eff_px; edge })
;;
