(** Pure NegRisk multi-leg bundle arbitrage evaluation and legged-risk planner.

    Follows Polymarket's real per-leg feeSchedule:
      fee(p) = fee_rate * (p * (1 - p)) ** fee_exponent
    and enforces complete, non-augmented, accepting-orders events only. *)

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
  ; (** Ordered thinnest-size-first to minimize legged-execution risk. *)
    exec_order : plan_leg list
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

(** Per-share taker fee for a single leg at execution price [px]. *)
val leg_fee : fee_rate:float -> fee_exponent:int -> px:float -> float

(** Evaluate [Buy_all] or [Sell_all] net of real per-leg fees.
    Returns [Ok opportunity] with [exec_order] sorted thinnest-leg-first. *)
val evaluate
  :  event
  -> kind:kind
  -> min_net_edge:float
  -> min_size:float
  -> (opportunity, rejection) Result.t

(** Estimate immediate worst-case loss if a partial [Buy_all] fill must be
    unwound into current best bids (plus taker fee) instead of completing the merge. *)
val estimate_unwind_pnl_usd : filled:(leg * float) list -> float
