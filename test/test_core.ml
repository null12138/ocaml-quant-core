open! Core
open Quant_core

let%expect_test "60s TWAP smooths piecewise-constant prices cleanly" =
  let tw =
    Twap.create ~window_ms:60_000
    |> Twap.push ~ts_ms:0 ~px:100.0
    |> Twap.push ~ts_ms:30_000 ~px:120.0
  in
  let v = Twap.value_at tw ~now_ms:60_000 |> Option.value_exn in
  printf "twap=%.2f len=%d\n" v (Twap.length tw);
  [%expect {| twap=110.00 len=2 |}]
;;

let%expect_test "Tail Maker quote and 18ms cancel shield" =
  let params : Shield.params =
    { px_lo = 0.85
    ; px_hi = 0.96
    ; tte_lo_s = 10.0
    ; tte_hi_s = 90.0
    ; min_edge = 0.02
    ; shield_edge = 0.01
    }
  in
  let q = Shield.decide_quote params ~fv_up:0.92 ~ask_up:0.91 ~ask_dn:0.12 ~tte_s:45.0 in
  print_s [%sexp (q : Shield.quote_decision)];
  let f_ok = Shield.check_fill_or_cancel params ~bid_side:Up ~bid_px:0.90 ~eff_px:0.89 ~fv_up_18ms:0.92 in
  let f_cxl = Shield.check_fill_or_cancel params ~bid_side:Up ~bid_px:0.90 ~eff_px:0.89 ~fv_up_18ms:0.88 in
  print_s [%sexp (f_ok : Shield.fill_decision)];
  print_s [%sexp (f_cxl : Shield.fill_decision)];
  [%expect {|
    (Post_bid (side Up) (px 0.9) (fv 0.92) (edge 0.020000000000000018))
    (Accept_fill (fv_18ms 0.92) (edge 0.020000000000000018))
    (Cancel_toxic (fv_18ms 0.88) (bid_px 0.9) (eff_px 0.89)
     (edge -0.020000000000000018))
    |}]
;;

let%expect_test "Risk state machine enforces cap and circuit breakers" =
  let cfg : Risk.config =
    { max_single_market_frac = 0.10
    ; max_consecutive_losses = 2
    ; max_session_loss_usd = 15.0
    }
  in
  let st = Risk.init ~bankroll_usd:100.0 in
  print_s [%sexp (Risk.check_order cfg st ~order_usd:8.0 : (unit, string) Result.t)];
  print_s [%sexp (Risk.check_order cfg st ~order_usd:12.0 : (unit, string) Result.t)];
  let st = Risk.record_settlement cfg st ~pnl_usd:(-4.0) in
  let st = Risk.record_settlement cfg st ~pnl_usd:(-4.0) in
  print_s [%sexp (Risk.check_order cfg st ~order_usd:5.0 : (unit, string) Result.t)];
  [%expect {|
    (Ok ())
    (Error "order $12.00 exceeds single-market cap $10.00")
    (Error "HALTED: consecutive losses 2 hit limit 2")
    |}]
;;

let%expect_test "OCaml -> C stub -> Rust libpm_executor.dylib round-trip" =
  let fee1 = Ffi.taker_fee_usd ~filled_sh:6.106383 ~exec_px:0.47 ~fee_base:0.05 in
  let fee2 = Ffi.taker_fee_usd ~filled_sh:9.391305 ~exec_px:0.23 ~fee_base:0.05 in
  let resv = Ffi.worst_case_reserve_usd ~maker_usd:2.0 ~fee_base:0.05 in
  printf "abi=%d fee1=%.6f fee2=%.6f reserve=%.2f\n" (Ffi.abi_version ()) fee1 fee2 resv;
  [%expect {| abi=1 fee1=0.076055 fee2=0.083160 reserve=2.10 |}]
;;

let%expect_test "NegRisk evaluates real fees and orders thinnest leg first" =
  let mk_leg ~token_id ~label ~ask ~ask_sz ~bid =
    { Negrisk.token_id
    ; label
    ; best_ask = Some ask
    ; ask_size = ask_sz
    ; best_bid = Some bid
    ; bid_size = 50.0
    ; fee_rate = 0.01
    ; fee_exponent = 1
    ; accepting_orders = true
    }
  in
  let ev : Negrisk.event =
    { slug = "ecb-feb-2027"
    ; neg_risk = true
    ; augmented = false
    ; legs =
        [ mk_leg ~token_id:"a" ~label:"cut50" ~ask:0.05 ~ask_sz:100.0 ~bid:0.04
        ; mk_leg ~token_id:"b" ~label:"cut25" ~ask:0.24 ~ask_sz:20.0 ~bid:0.23
        ; mk_leg ~token_id:"c" ~label:"hold" ~ask:0.70 ~ask_sz:80.0 ~bid:0.69
        ]
    }
  in
  (match Negrisk.evaluate ev ~kind:Buy_all ~min_net_edge:0.002 ~min_size:5.0 with
   | Error r -> print_s [%sexp (r : Negrisk.rejection)]
   | Ok opp ->
     printf
       "sum=%.3f fee=%.5f net=%.5f sz=%.1f prof=$%.3f first=%s\n"
       opp.sum_px
       opp.fee_sum
       opp.net_edge
       opp.size
       opp.est_profit_usd
       (List.hd_exn opp.exec_order).token_id);
  let bad_ev = { ev with augmented = true } in
  print_s
    [%sexp
      (Negrisk.evaluate bad_ev ~kind:Buy_all ~min_net_edge:0.002 ~min_size:5.0
       : (Negrisk.opportunity, Negrisk.rejection) Result.t)];
  [%expect {|
    sum=0.990 fee=0.00440 net=0.00560 sz=20.0 prof=$0.112 first=b
    (Error Augmented_incomplete)
    |}]
;;

let%expect_test "Orderbook BBO, spread, and sweep VWAP" =
  let bk =
    Orderbook.empty
    |> Orderbook.replace_side ~side:Bid ~levels:[ 0.48, 10.0; 0.47, 25.0 ]
    |> Orderbook.replace_side ~side:Ask ~levels:[ 0.50, 10.0; 0.52, 20.0 ]
    |> Orderbook.set_level ~side:Bid ~px:0.49 ~size:5.0
  in
  let mid = Orderbook.mid bk |> Option.value_exn in
  let spr = Orderbook.spread bk |> Option.value_exn in
  let sw = Orderbook.sweep bk ~side:Ask ~size:15.0 ~require_full:true |> Option.value_exn in
  let miss = Orderbook.sweep bk ~side:Ask ~size:100.0 ~require_full:true in
  printf
    "mid=%.3f spr=%.3f vwap=%.4f used=%d miss=%b\n"
    mid
    spr
    sw.avg_px
    sw.levels_used
    (Option.is_none miss);
  [%expect {| mid=0.495 spr=0.010 vwap=0.5067 used=2 miss=true |}]
;;

let%expect_test "Fair_value TWAP integral variance & jump-diffusion tail" =
  let m = Fair_value.default_crypto_twap in
  (* 1. Pre-TWAP (tte=120s): jump-diffusion + basis floor curbs false certainty *)
  let leg_pre =
    Fair_value.legacy_gaussian_up ~spot_px:47_550.0 ~strike:47_400.0 ~sigma_1s:0.00018 ~tte_s:120.0
  in
  let new_pre =
    Fair_value.price_up
      m
      { spot_px = 47_550.0
      ; strike = 47_400.0
      ; sigma_1s = 0.00018
      ; tte_s = 120.0
      ; twap_so_far = None
      ; book_micro_px = None
      }
  in
  (* 2. Inside 60s TWAP (tte=45s): exact remaining target + 1/3 integral variance *)
  let new_in =
    Fair_value.price_up
      m
      { spot_px = 47_500.0
      ; strike = 47_400.0
      ; sigma_1s = 0.00018
      ; tte_s = 45.0
      ; twap_so_far = Some 47_420.0
      ; book_micro_px = None
      }
  in
  let mp =
    Fair_value.microprice ~bid_px:0.86 ~bid_sz:80.0 ~ask_px:0.88 ~ask_sz:20.0
    |> Option.value_exn
  in
  printf
    "pre: legacy=%.4f new=%.4f | in_twap: eff_target=%.1f z=%.2f fv=%.4f | mp=%.3f\n"
    leg_pre
    new_pre.fv_up
    new_in.eff_target
    new_in.z_score
    new_in.fv_up
    mp;
  [%expect {| pre: legacy=0.9455 new=0.9551 | in_twap: eff_target=47393.3 z=3.88 fv=0.9921 | mp=0.876 |}]
;;

let%expect_test "hf_maker: quote, thru1c, shield cancel, cap, settle" =
  let p = Hf_maker.default_params ~margin:0.05 ~tte_hi_s:285.0 in
  let s0 = Hf_maker.empty_state in
  let q = Hf_maker.quote_bid p ~state:s0 ~side:Shield.Up ~fv_up:0.604 ~tte_s:180.0 in
  (* Touch at 0.55 misses strict thru1c *)
  let ev_miss, s1 =
    Hf_maker.evaluate_trade
      p ~state:s0 ~side:Shield.Up ~bid_px:0.55 ~trade_px:0.55 ~fv_up_lat:0.60 ~require_thru_1c:true
  in
  (* Toxic move: delayed FV drops to 0.555 -> shield cancels (edge 0.5c < 1c) *)
  let ev_cxl, s2 =
    Hf_maker.evaluate_trade
      p ~state:s1 ~side:Shield.Up ~bid_px:0.55 ~trade_px:0.54 ~fv_up_lat:0.555 ~require_thru_1c:true
  in
  (* Safe thru1c fill at 0.54 while delayed FV holds at 0.59 -> fills & increments cap *)
  let ev_fill, s3 =
    Hf_maker.evaluate_trade
      p ~state:s2 ~side:Shield.Up ~bid_px:0.55 ~trade_px:0.54 ~fv_up_lat:0.59 ~require_thru_1c:true
  in
  (* Second quote on same side is blocked by max_fills_per_side=1 *)
  let q2 = Hf_maker.quote_bid p ~state:s3 ~side:Shield.Up ~fv_up:0.62 ~tte_s:160.0 in
  let pnl_w = Hf_maker.settle_pnl ~shares:5.0 ~side:Shield.Up ~bid_px:0.55 ~winner:Shield.Up in
  let pnl_l = Hf_maker.settle_pnl ~shares:5.0 ~side:Shield.Up ~bid_px:0.55 ~winner:Shield.Down in
  print_s [%sexp (q : Hf_maker.action)];
  print_s [%sexp (ev_miss : Hf_maker.fill_event)];
  print_s [%sexp (ev_cxl : Hf_maker.fill_event)];
  print_s [%sexp (ev_fill : Hf_maker.fill_event)];
  print_s [%sexp (q2 : Hf_maker.action)];
  printf "win=%.2f loss=%.2f up_fills=%d\n" pnl_w pnl_l s3.up_fills;
  [%expect {|
    (Quote_bid (side Up) (px 0.55) (fv 0.604) (shares 5))
    No_hit
    (Shield_cancel (side Up) (bid_px 0.55) (fv_lat 0.555)
     (edge_lat 0.0050000000000000044))
    (Filled (side Up) (bid_px 0.55) (trade_px 0.54) (fv_lat 0.59) (shares 5))
    No_quote
    win=2.25 loss=-2.75 up_fills=1
    |}]
;;
