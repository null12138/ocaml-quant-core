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

let init ~bankroll_usd =
  { bankroll_usd; session_pnl_usd = 0.0; consec_losses = 0; halted_reason = None }
;;

let check_order cfg st ~order_usd =
  match st.halted_reason with
  | Some reason -> Error (sprintf "HALTED: %s" reason)
  | None ->
    if Float.( <= ) order_usd 0.0
    then Error "order_usd must be positive"
    else (
      let cap = st.bankroll_usd *. cfg.max_single_market_frac in
      if Float.( > ) order_usd cap
      then Error (sprintf "order $%.2f exceeds single-market cap $%.2f" order_usd cap)
      else Ok ())
;;

let record_settlement cfg st ~pnl_usd =
  let bankroll_usd = st.bankroll_usd +. pnl_usd in
  let session_pnl_usd = st.session_pnl_usd +. pnl_usd in
  let consec_losses = if Float.( < ) pnl_usd 0.0 then st.consec_losses + 1 else 0 in
  let halted_reason =
    match st.halted_reason with
    | Some _ as r -> r
    | None ->
      if Float.( <= ) session_pnl_usd (-.cfg.max_session_loss_usd)
      then Some (sprintf "session loss $%.2f hit limit -$%.2f" session_pnl_usd cfg.max_session_loss_usd)
      else if consec_losses >= cfg.max_consecutive_losses
      then Some (sprintf "consecutive losses %d hit limit %d" consec_losses cfg.max_consecutive_losses)
      else None
  in
  { bankroll_usd; session_pnl_usd; consec_losses; halted_reason }
;;
