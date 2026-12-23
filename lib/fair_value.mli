(** Research-backed binary & TWAP fair-value pricing engine.

    Upgrades naive Gaussian spot-vs-strike pricing with 4 improvements drawn
    from short-maturity Asian/TWAP and crypto microstructure literature:
    1. Exact remaining-TWAP target & integral variance scaling (fixes final-60s
       averaging distortion; standard Brownian integral variance factor 1/3).
    2. Closed-form Gaussian-mixture jump-diffusion tail (captures crypto jumps
       & fat tails without slow numerical integration, replacing thin Gaussian tails).
    3. Explicit oracle/basis uncertainty variance floor (prevents false 0.999
       certainty when underlying feed differs from settlement oracle).
    4. Bounded L1 microprice helper (Stoikov-style queue-imbalance anchor). *)

type model =
  { twap_window_s : float
  ; (** Probability weight on the jump / fat-tail regime in [0.0, 0.5]. *)
    jump_prob : float
  ; (** Volatility multiplier for the jump regime (e.g. 2.5 to 4.0). *)
    jump_vol_mult : float
  ; (** Additional relative basis uncertainty (e.g. 0.0002 = 2 bps) between
        reference spot feed and settlement oracle. *)
    basis_sigma_rel : float
  ; (** Blend weight in [0.0, 1.0] for orderbook microprice vs model FV. *)
    micro_weight : float
  }
[@@deriving sexp_of]

type inputs =
  { spot_px : float
  ; strike : float
  ; sigma_1s : float
  ; tte_s : float
  ; (** Current running TWAP average inside the final averaging window, if started. *)
    twap_so_far : float option
  ; (** Optional L1 orderbook microprice in (0, 1) to blend with model FV. *)
    book_micro_px : float option
  }
[@@deriving sexp_of]

type breakdown =
  { fv_up : float
  ; (** Effective target price required over remaining averaging time. *)
    eff_target : float
  ; (** Effective remaining log-return standard deviation (incl. TWAP + basis). *)
    eff_sigma : float
  ; (** Signed z-score ln(spot / eff_target) / eff_sigma. *)
    z_score : float
  }
[@@deriving sexp_of]

(** Sensible default for crypto 5m/15m contracts with 60s TWAP settlement. *)
val default_crypto_twap : model

(** Standard normal CDF (max error < 1.5e-7). *)
val norm_cdf : float -> float

(** Bounded L1 queue-imbalance microprice in [0.001, 0.999].
    Returns [None] if either side is missing or empty. *)
val microprice : bid_px:float -> bid_sz:float -> ask_px:float -> ask_sz:float -> float option

(** Compute full fair-value breakdown for the UP binary outcome. *)
val price_up : model -> inputs -> breakdown

(** Convenience comparison: naive spot Gaussian CDF (legacy baseline). *)
val legacy_gaussian_up : spot_px:float -> strike:float -> sigma_1s:float -> tte_s:float -> float
