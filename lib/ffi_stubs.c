#include <math.h>
#include <stdint.h>
#include <caml/alloc.h>
#include <caml/mlvalues.h>

/* Portable default C-ABI implementation of the execution-shell boundary.
 * Replace or link these symbols against your own Rust cdylib (e.g., signing,
 * EIP-712, HTTP/WS execution) without changing the OCaml core library. */

CAMLprim value pm_ocaml_abi_version(value unit) {
  (void)unit;
  return Val_int(1);
}

CAMLprim value pm_ocaml_taker_fee_usd(value v_sh, value v_px, value v_base) {
  double filled_sh = Double_val(v_sh);
  double exec_px = Double_val(v_px);
  double fee_base = Double_val(v_base);
  if (!isfinite(filled_sh) || filled_sh <= 0.0 || !isfinite(fee_base) || fee_base <= 0.0) {
    return caml_copy_double(0.0);
  }
  double px = exec_px < 0.01 ? 0.01 : (exec_px > 0.99 ? 0.99 : exec_px);
  double fee = fee_base * px * (1.0 - px) * filled_sh;
  return caml_copy_double(fee > 0.0 ? fee : 0.0);
}

CAMLprim value pm_ocaml_worst_case_reserve_usd(value v_maker, value v_base) {
  double maker_usd = Double_val(v_maker);
  double fee_base = Double_val(v_base);
  if (!isfinite(maker_usd) || maker_usd <= 0.0) {
    return caml_copy_double(0.0);
  }
  double fb = (isfinite(fee_base) && fee_base > 0.0) ? fee_base : 0.0;
  return caml_copy_double(maker_usd * (1.0 + fb));
}
