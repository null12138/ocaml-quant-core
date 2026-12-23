(** Pure L2 orderbook snapshot/delta container for crypto & prediction markets.

    Uses [Float.Map] keyed by price so best bid/ask, spread, mid, and sweep VWAP
    stay exact, deterministic, and easy to replay. *)

type side =
  | Bid
  | Ask
[@@deriving sexp_of, equal]

type level =
  { px : float
  ; size : float
  }
[@@deriving sexp_of, compare]

type sweep_quote =
  { avg_px : float
  ; filled_size : float
  ; notional_usd : float
  ; levels_used : int
  }
[@@deriving sexp_of]

type t [@@deriving sexp_of]

(** Empty orderbook. *)
val empty : t

(** Set price level [px] to [size]. If [size <= 0.0], the level is removed.
    Non-finite or non-positive prices are ignored safely. *)
val set_level : t -> side:side -> px:float -> size:float -> t

(** Replace one side of the book from a list of [(px, size)] pairs. *)
val replace_side : t -> side:side -> levels:(float * float) list -> t

val best_bid : t -> level option
val best_ask : t -> level option
val mid : t -> float option
val spread : t -> float option

(** Compute the exact VWAP cost to consume [size] starting from best price.
    Returns [None] if the book is empty on that side or has insufficient depth
    when [require_full = true]. *)
val sweep : t -> side:side -> size:float -> require_full:bool -> sweep_quote option
