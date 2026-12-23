(** Native C-ABI boundary linked directly to the Rust [libpm_executor] cdylib.
    Uses OCaml stdlib [external] stubs only (zero third-party FFI packages). *)

(** ABI version reported by [libpm_executor]. *)
val abi_version : unit -> int

(** Exact Polymarket Exchange V3 cash taker fee in USD charged on top of makingAmount. *)
val taker_fee_usd : filled_sh:float -> exec_px:float -> fee_base:float -> float

(** Conservative worst-case USDC reservation bound across any FAK price improvement. *)
val worst_case_reserve_usd : maker_usd:float -> fee_base:float -> float
