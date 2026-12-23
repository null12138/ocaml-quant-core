(** Pure Tail Maker pricing and 18ms cancel-shield decision logic. *)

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

(** Standard normal CDF (max error < 1.5e-7). *)
val norm_cdf : float -> float

(** Fair value of UP given TWAP spot/strike, 1s log-volatility, and time to expiry. *)
val fair_value_up : spot_twap:float -> strike_twap:float -> sigma_1s:float -> tte_s:float -> float

(** Decide whether to rest a passive maker BUY quote (and which side/price). *)
val decide_quote
  :  params
  -> fv_up:float
  -> ask_up:float
  -> ask_dn:float
  -> tte_s:float
  -> quote_decision

(** 18ms cancel-shield check when a trade-through print hits our resting BUY bid. *)
val check_fill_or_cancel
  :  params
  -> bid_side:side
  -> bid_px:float
  -> eff_px:float
  -> fv_up_18ms:float
  -> fill_decision
