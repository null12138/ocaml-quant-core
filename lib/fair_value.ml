open! Core

type model =
  { twap_window_s : float
  ; jump_prob : float
  ; jump_vol_mult : float
  ; basis_sigma_rel : float
  ; micro_weight : float
  }
[@@deriving sexp_of]

type inputs =
  { spot_px : float
  ; strike : float
  ; sigma_1s : float
  ; tte_s : float
  ; twap_so_far : float option
  ; book_micro_px : float option
  }
[@@deriving sexp_of]

type breakdown =
  { fv_up : float
  ; eff_target : float
  ; eff_sigma : float
  ; z_score : float
  }
[@@deriving sexp_of]

let default_crypto_twap =
  { twap_window_s = 60.0
  ; jump_prob = 0.08
  ; jump_vol_mult = 3.0
  ; basis_sigma_rel = 0.00025
  ; micro_weight = 0.0
  }
;;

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

let clamp_prob p = Float.clamp_exn p ~min:0.001 ~max:0.999

let microprice ~bid_px ~bid_sz ~ask_px ~ask_sz =
  if Float.( <= ) bid_sz 0.0
     || Float.( <= ) ask_sz 0.0
     || (not (Float.is_finite bid_px))
     || (not (Float.is_finite ask_px))
     || Float.( < ) ask_px bid_px
  then None
  else (
    let mp = ((bid_px *. ask_sz) +. (ask_px *. bid_sz)) /. (bid_sz +. ask_sz) in
    Some (clamp_prob mp))
;;

let legacy_gaussian_up ~spot_px ~strike ~sigma_1s ~tte_s =
  if Float.( <= ) spot_px 0.0 || Float.( <= ) strike 0.0
  then 0.5
  else (
    let denom = sigma_1s *. Float.sqrt (Float.max 1.0 tte_s) in
    if Float.( <= ) denom 1e-9
    then if Float.( >= ) spot_px strike then 0.999 else 0.001
    else clamp_prob (norm_cdf (Float.log (spot_px /. strike) /. denom)))
;;

let price_up m inp =
  if (not (Float.is_finite inp.spot_px))
     || (not (Float.is_finite inp.strike))
     || Float.( <= ) inp.spot_px 0.0
     || Float.( <= ) inp.strike 0.0
  then { fv_up = 0.5; eff_target = inp.strike; eff_sigma = 0.0; z_score = 0.0 }
  else (
    let t_avg = Float.max 1.0 m.twap_window_s in
    let tte = Float.max 0.0 inp.tte_s in
    let sig1 = Float.max 1e-8 inp.sigma_1s in
    (* 1. Exact remaining-TWAP target & Brownian integral variance (1/3 factor). *)
    let eff_target, twap_var =
      if Float.( <= ) tte t_avg
      then (
        let elapsed = t_avg -. tte in
        let rem = Float.max 0.5 tte in
        let target =
          match inp.twap_so_far with
          | Some avg when Float.is_finite avg && Float.( > ) avg 0.0 ->
            ((inp.strike *. t_avg) -. (avg *. elapsed)) /. rem
          | _ -> inp.strike
        in
        let var_rem =
          sig1 *. sig1 *. (rem *. rem *. rem) /. (3.0 *. t_avg *. t_avg)
        in
        target, var_rem)
      else (
        let var_full = sig1 *. sig1 *. ((tte -. t_avg) +. (t_avg /. 3.0)) in
        inp.strike, var_full)
    in
    (* 2. Add oracle/basis uncertainty floor so FV never falsely locks to 0.999. *)
    let total_var = twap_var +. (m.basis_sigma_rel *. m.basis_sigma_rel) in
    let eff_sigma = Float.sqrt (Float.max 1e-12 total_var) in
    (* If locked-in TWAP already mathematically guarantees UP (eff_target <= 0). *)
    let model_fv, z_score =
      if Float.( <= ) eff_target 0.0
      then 0.999, 10.0
      else (
        let z = Float.log (inp.spot_px /. eff_target) /. eff_sigma in
        (* 3. Two-component Gaussian mixture (diffusion + fat-tail jump regime). *)
        let jp = Float.clamp_exn m.jump_prob ~min:0.0 ~max:0.5 in
        let jm = Float.max 1.0 m.jump_vol_mult in
        let p_diff = norm_cdf z in
        let p_jump = norm_cdf (z /. jm) in
        let fv = clamp_prob (((1.0 -. jp) *. p_diff) +. (jp *. p_jump)) in
        fv, z)
    in
    (* 4. Optional microprice blend. *)
    let w = Float.clamp_exn m.micro_weight ~min:0.0 ~max:1.0 in
    let fv_up =
      match inp.book_micro_px with
      | Some mp when Float.( > ) w 0.0 && Float.is_finite mp ->
        clamp_prob (((1.0 -. w) *. model_fv) +. (w *. clamp_prob mp))
      | _ -> model_fv
    in
    { fv_up; eff_target; eff_sigma; z_score })
;;
