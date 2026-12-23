open! Core

type sample =
  { ts_ms : int
  ; px : float
  }
[@@deriving sexp_of, compare]

(* Kept in descending timestamp order? No: oldest-first array/list?
   Use a Jane Street Fqueue (amortized O(1) push/pop) for pure functional updates. *)
type t =
  { window_ms : int
  ; samples : sample Fqueue.t
  ; last_sample : sample option
  }
[@@deriving sexp_of]

let create ~window_ms =
  if window_ms <= 0 then raise_s [%message "window_ms must be positive" (window_ms : int)];
  { window_ms; samples = Fqueue.empty; last_sample = None }
;;

let rec prune_before q ~cutoff_ms =
  match Fqueue.peek q with
  | None -> q
  | Some _ ->
    let tail = Fqueue.drop_exn q in
    (match Fqueue.peek tail with
     | None -> q (* Keep the single oldest sample as anchor for piecewise-constant integration. *)
     | Some s2 -> if s2.ts_ms <= cutoff_ms then prune_before tail ~cutoff_ms else q)
;;

let push t ~ts_ms ~px =
  if (not (Float.is_finite px)) || Float.( <= ) px 0.0
  then t
  else (
    match t.last_sample with
    | Some prev when ts_ms < prev.ts_ms -> t
    | _ ->
      let s = { ts_ms; px } in
      let samples = Fqueue.enqueue t.samples s in
      let cutoff_ms = ts_ms - t.window_ms in
      let samples = prune_before samples ~cutoff_ms in
      { t with samples; last_sample = Some s })
;;

let value_at t ~now_ms =
  match t.last_sample with
  | None -> None
  | Some last ->
    let start_ms = now_ms - t.window_ms in
    let wsum = ref 0.0 in
    let total = ref 0 in
    let prev = ref None in
    let add_seg lo hi px =
      let seg_lo = Int.max lo start_ms in
      let seg_hi = Int.min hi now_ms in
      if seg_hi > seg_lo
      then (
        let dt = seg_hi - seg_lo in
        wsum := !wsum +. (px *. Float.of_int dt);
        total := !total + dt)
    in
    Fqueue.iter t.samples ~f:(fun s ->
      if s.ts_ms <= now_ms
      then (
        Option.iter !prev ~f:(fun (pts, ppx) -> add_seg pts s.ts_ms ppx);
        prev := Some (s.ts_ms, s.px)));
    Option.iter !prev ~f:(fun (pts, ppx) -> add_seg pts now_ms ppx);
    if !total <= 0 then Some last.px else Some (!wsum /. Float.of_int !total)
;;

let last t = t.last_sample
let length t = Fqueue.length t.samples
