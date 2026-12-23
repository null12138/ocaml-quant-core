external abi_version_raw : unit -> int = "pm_ocaml_abi_version"
external taker_fee_usd_raw : float -> float -> float -> float = "pm_ocaml_taker_fee_usd"
external worst_case_reserve_usd_raw : float -> float -> float = "pm_ocaml_worst_case_reserve_usd"

let abi_version = abi_version_raw
let taker_fee_usd ~filled_sh ~exec_px ~fee_base = taker_fee_usd_raw filled_sh exec_px fee_base
let worst_case_reserve_usd ~maker_usd ~fee_base = worst_case_reserve_usd_raw maker_usd fee_base
