(** Real-time time-weighted average price (TWAP) over a sliding window.

    Built to match Polymarket's 60-second Chainlink TWAP settlement rule
    instead of a fragile single-point open/spot snapshot. *)

type sample =
  { ts_ms : int
  ; px : float
  }
[@@deriving sexp_of, compare]

type t [@@deriving sexp_of]

(** Create an empty TWAP tracker with the given sliding window (e.g. 60_000 ms). *)
val create : window_ms:int -> t

(** Record a new price tick at [ts_ms]. Non-monotonic ticks are ignored safely. *)
val push : t -> ts_ms:int -> px:float -> t

(** Compute the exact piecewise-constant TWAP over [now_ms - window_ms, now_ms].
    Returns [None] if no valid samples exist yet. *)
val value_at : t -> now_ms:int -> float option

(** Return the most recent spot sample, if any. *)
val last : t -> sample option

(** Number of retained samples in the sliding buffer. *)
val length : t -> int
