(** Pure zero-leverage risk & circuit-breaker state machine (anti-LTCM guards). *)

open! Core

type config =
  { max_single_market_frac : float
  ; max_consecutive_losses : int
  ; max_session_loss_usd : float
  }
[@@deriving sexp_of]

type state =
  { bankroll_usd : float
  ; session_pnl_usd : float
  ; consec_losses : int
  ; halted_reason : string option
  }
[@@deriving sexp_of]

val init : bankroll_usd:float -> state

val check_order
  :  config
  -> state
  -> order_usd:float
  -> (unit, string) Result.t

val record_settlement : config -> state -> pnl_usd:float -> state
