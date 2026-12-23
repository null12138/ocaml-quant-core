(** Pure high-frequency Maker quoting engine with strict per-side fill caps,
    conservative trade-through queue protection, and latency-aware cancel shield.

    Designed to sit directly on top of {!Fair_value} and {!Shield}:
    - Quotes passive BUY limit orders at [floor_cent (fv - margin)] inside
      [[px_lo, px_hi]] and [[tte_lo_s, tte_hi_s]].
    - Caps fills per side per market (default 1) to prevent multi-cycle cascade
      losses observed in live high-volatility regimes.
    - Supports both [touch] ([trade_px <= bid_px]) and queue-safe [thru1c]
      ([trade_px <= bid_px - 0.01]) fill checks.
    - Evaluates the cancel shield at delayed fair value [fv_up_lat] so the exact
      same pure logic works for both 18ms PrivateLink and 50ms public EC2. *)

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

(** Sensible default matching the Dublin free-EC2 HF Maker paper observer. *)
val default_params : margin:float -> tte_hi_s:float -> params

(** Empty market state (0 fills on both sides). *)
val empty_state : market_state

(** Round a price down to the nearest 1-cent tick (never overpays fair value). *)
val floor_cent : float -> float

(** Compute side-adjusted probability from UP fair value. *)
val side_fv : side:Shield.side -> fv_up:float -> float

(** Decide whether to rest a passive Maker BUY bid on [side]. *)
val quote_bid
  :  params
  -> state:market_state
  -> side:Shield.side
  -> fv_up:float
  -> tte_s:float
  -> action

(** Evaluate an incoming market trade print against a resting BUY bid.
    When [require_thru_1c] is [true], requires [trade_px <= bid_px - 0.01] to
    avoid optimistic FIFO queue-position assumptions. *)
val evaluate_trade
  :  params
  -> state:market_state
  -> side:Shield.side
  -> bid_px:float
  -> trade_px:float
  -> fv_up_lat:float
  -> require_thru_1c:bool
  -> fill_event * market_state

(** Exact settlement PnL (maker fee = 0, rebate conservatively excluded). *)
val settle_pnl : shares:float -> side:Shield.side -> bid_px:float -> winner:Shield.side -> float
