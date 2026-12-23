(** Minimal zero-dependency replay runner for Dublin JSONL logs using the
    exact same Jane Street OCaml core ([Shield], [Risk], [Negrisk]) modules. *)

open! Core
open Quant_core

let extract_field line key =
  let needle = sprintf "\"%s\":" key in
  match String.substr_index line ~pattern:needle with
  | None -> None
  | Some idx ->
    let start = idx + String.length needle in
    let rest = String.drop_prefix line start |> String.lstrip in
    if String.is_prefix rest ~prefix:"\""
    then (
      let inner = String.drop_prefix rest 1 in
      match String.index inner '"' with
      | None -> None
      | Some stop -> Some (String.prefix inner stop))
    else (
      let value =
        String.take_while rest ~f:(fun c ->
          not (Char.equal c ',' || Char.equal c '}' || Char.is_whitespace c))
      in
      if String.is_empty value then None else Some value)
;;

let extract_float line key =
  Option.bind (extract_field line key) ~f:(fun s -> Float.of_string_opt s)
;;

let extract_int line key =
  Option.bind (extract_field line key) ~f:(fun s -> Int.of_string_opt s)
;;

let max_drawdown curve =
  let _, _, dd =
    List.fold curve ~init:(0.0, 0.0, 0.0) ~f:(fun (cum, peak, dd) x ->
      let cum = cum +. x in
      let peak = Float.max peak cum in
      let dd = Float.max dd (peak -. cum) in
      cum, peak, dd)
  in
  dd
;;

let replay_tail path ~bankroll_usd ~max_single_frac ~max_consec ~max_loss_usd =
  let lines = In_channel.read_lines path in
  let risk_cfg : Risk.config =
    { max_single_market_frac = max_single_frac
    ; max_consecutive_losses = max_consec
    ; max_session_loss_usd = max_loss_usd
    }
  in
  let shield_params : Shield.params =
    { px_lo = 0.85
    ; px_hi = 0.98
    ; tte_lo_s = 10.0
    ; tte_hi_s = 180.0
    ; min_edge = 0.01
    ; shield_edge = 0.01
    }
  in
  let raw_wins, raw_losses, raw_pnl, raw_curve, guarded_st, guarded_pnl, shield_hits =
    List.fold
      lines
      ~init:(0, 0, 0.0, [], Risk.init ~bankroll_usd, 0.0, 0)
      ~f:(fun (w, l, pnl, curve, rst, gpnl, sh) line ->
        match extract_field line "kind" with
        | Some "fill" ->
          let px = extract_float line "px" |> Option.value ~default:0.0 in
          let fv = extract_float line "fv_18ms" |> Option.value ~default:0.0 in
          let side =
            match extract_field line "side" with
            | Some "DN" -> Shield.Down
            | _ -> Shield.Up
          in
          let fv_up =
            match side with
            | Up -> fv
            | Down -> 1.0 -. fv
          in
          let decision =
            Shield.check_fill_or_cancel
              shield_params
              ~bid_side:side
              ~bid_px:px
              ~eff_px:(px -. 0.001)
              ~fv_up_18ms:fv_up
          in
          let sh =
            match decision with
            | Cancel_toxic _ -> sh + 1
            | Ignore | Accept_fill _ -> sh
          in
          w, l, pnl, curve, rst, gpnl, sh
        | Some "settle" ->
          let h_pnl = extract_float line "hold_pnl" |> Option.value ~default:0.0 in
          let w = if Float.( > ) h_pnl 0.0 then w + 1 else w in
          let l = if Float.( < ) h_pnl 0.0 then l + 1 else l in
          let order_usd = 9.0 in
          let allowed = Result.is_ok (Risk.check_order risk_cfg rst ~order_usd) in
          let rst, gpnl =
            if allowed
            then Risk.record_settlement risk_cfg rst ~pnl_usd:h_pnl, gpnl +. h_pnl
            else rst, gpnl
          in
          w, l, pnl +. h_pnl, h_pnl :: curve, rst, gpnl, sh
        | _ -> w, l, pnl, curve, rst, gpnl, sh)
  in
  let dd = max_drawdown (List.rev raw_curve) in
  printf
    "[TAIL] %s | settled=%d (%dW/%dL) raw_pnl=$%+.2f dd=$%.2f shield_cxl=%d | risk_guarded_pnl=$%+.2f halted=%s\n"
    path
    (raw_wins + raw_losses)
    raw_wins
    raw_losses
    raw_pnl
    dd
    shield_hits
    guarded_pnl
    (Option.value guarded_st.halted_reason ~default:"none")
;;

let replay_negrisk path =
  let lines = In_channel.read_lines path in
  let total_n, total_prof, cap_n, cap_prof, cap_5leg_n, cap_5leg_prof =
    List.fold lines ~init:(0, 0.0, 0, 0.0, 0, 0.0) ~f:(fun (tn, tp, cn, cp, c5n, c5p) line ->
      let prof = extract_float line "peak_profit_usd" |> Option.value ~default:0.0 in
      let dur = extract_int line "duration_ms" |> Option.value ~default:0 in
      let legs = extract_int line "n_legs" |> Option.value ~default:99 in
      let in_pub = dur >= 50 && dur <= 60_000 in
      let in_5leg = in_pub && legs <= 5 in
      ( tn + 1
      , tp +. prof
      , (if in_pub then cn + 1 else cn)
      , (if in_pub then cp +. prof else cp)
      , (if in_5leg then c5n + 1 else c5n)
      , (if in_5leg then c5p +. prof else c5p) ))
  in
  printf
    "[NEGRISK] %s | all=%d ($%.2f) | 50ms-60s=%d ($%.2f) | <=5legs_50ms-60s=%d ($%.2f)\n"
    path
    total_n
    total_prof
    cap_n
    cap_prof
    cap_5leg_n
    cap_5leg_prof
;;

let () =
  match Sys.get_argv () |> Array.to_list with
  | [ _; "tail"; path ] ->
    replay_tail path ~bankroll_usd:100.0 ~max_single_frac:0.15 ~max_consec:2 ~max_loss_usd:15.0
  | [ _; "negrisk"; path ] -> replay_negrisk path
  | _ ->
    eprintf "Usage: pm_replay (tail|negrisk) <jsonl-path>\n";
    Stdlib.exit 2
;;
