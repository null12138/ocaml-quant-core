# ocaml-quant-core

Minimal, fast-compiling **Jane Street OCaml** core library for crypto and quantitative trading systems.

Designed for the **OCaml brain + thin C/Rust execution shell** architecture:
- Iterate on pricing, signals, TWAP, multi-leg arbitrage, and risk rules in OCaml (`<1s` incremental `dune build`).
- Keep signing, TLS, WebSockets, and exchange-specific plumbing behind a tiny stdlib `external` C-ABI boundary (`lib/ffi.ml`, `lib/ffi_stubs.c`).
- **Jane Street dependencies only**: `base`, `core`, `ppx_jane` (no third-party OCaml FFI/async dependencies).

## Modules
- `lib/twap.{mli,ml}` — Piecewise-constant sliding-window TWAP (`Fqueue`, O(1) amortized updates, no external mutation).
- `lib/fair_value.{mli,ml}` — Research-backed TWAP + jump-diffusion + basis-uncertainty binary fair value and bounded L1 microprice.
- `lib/orderbook.{mli,ml}` — Pure L2 orderbook (`Float.Map`) with BBO, mid, spread, and VWAP sweep cost estimator.
- `lib/shield.{mli,ml}` — Binary/prediction-market fair-value pricing and latency-aware maker cancel-shield decisions.
- `lib/risk.{mli,ml}` — Zero-leverage single-market exposure caps, consecutive-loss and session-loss circuit breakers.
- `lib/negrisk.{mli,ml}` — Multi-outcome bundle arbitrage evaluator with per-leg fee curves, completeness guards, thinnest-leg-first execution ordering, and partial-fill unwind estimation.
- `lib/ffi.{mli,ml}` + `lib/ffi_stubs.c` — Portable stdlib C-ABI boundary (swap in a Rust `cdylib` or `libsecp256k1` in production).
- `bin/replay.ml` — Zero-dependency JSONL replay CLI reusing the exact same library modules.

See [`CONVENTIONS.md`](CONVENTIONS.md) for architecture boundaries, style rules, and how to add new modules.

## Quick start
```bash
opam install dune base core ppx_jane
make build
make test
```

Use it as a dependency in your own projects via opam:
```bash
opam pin add ocaml_quant_core git+https://github.com/null12138/ocaml-quant-core.git
```

## License
MIT
