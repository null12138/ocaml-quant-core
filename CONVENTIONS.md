# Engineering Conventions (`ocaml-quant-core`)

Every module added to this repository follows these rules to keep builds sub-second, code readable, and production paths safe.

## 1. Architecture Boundary
- **OCaml owns the brain**: pricing, TWAP, orderbook math, signal filtering, multi-leg planning, and risk/circuit-breaker state machines.
- **Thin C/Rust shell owns I/O & crypto**: signing (EIP-712 / `secp256k1` / `keccak256`), TLS, WebSockets, HTTP retries, and chain calls sit behind stdlib `external` C-ABI stubs (`lib/ffi.{mli,ml}`, `lib/ffi_stubs.c`).
- Never mix live exchange keys, wallet addresses, RPC URLs, or host-specific paths into this repository.

## 2. Dependency Policy
- **Jane Street OCaml libraries only** in the core package: `base`, `core`, `ppx_jane` (`dune >= 3.16`, `ocaml >= 5.1`).
- No third-party FFI (`ctypes`) or competing stdlib/async ecosystems in core. If a strategy needs `async`, place it in a separate subpackage so `ocaml_quant_core` stays minimal and fast to compile.

## 3. Coding Style
- Format with `.ocamlformat` (`profile = janestreet`).
- Strict compiler gate on every `dune` stanza:
  ```dune
  (flags (:standard -w +a-4-40-41-42-44-45-48-70 -warn-error +A))
  ```
- **Docs live in `.mli`**, using `(** ... *)` doc comments on the module, key types/fields, and every public function. Keep `.ml` clean and self-documenting.
- **Pure external API, practical internals**: public functions take/return immutable values (`t -> ... -> t`). Inside a single function, local `ref`s and loops are encouraged whenever they are clearer or allocate less than deep tuple `fold`s.
- **Explicit types & labels**:
  - Always use typed numeric comparisons (`Float.(>=)`, `Float.compare`, `Int.(>)`), never polymorphic `>=` / `=`.
  - Use labelled arguments (`~px`, `~size`, `~ts_ms`, `~bid_px`) whenever a function takes two or more numeric values that could be swapped accidentally.
  - Return `Option.t` or typed `(ok, err) Result.t` for missing data / invalid inputs; never return silent magic defaults like `0.0` or `-1.0`.
- Derive `[@@deriving sexp_of]` (and `compare` / `equal` when useful) on public data types for clean expect-test snapshots.

## 4. Adding a New Infra Module
1. Create `lib/<name>.mli` (contract + doc comments) and `lib/<name>.ml` (implementation).
2. Add at least one `let%expect_test` in `test/test_core.ml` covering the happy path and an edge/rejection case.
3. Update `README.md` with a one-line description.
4. Run `make build && make test` and confirm zero warnings/errors.
5. Verify no secrets, wallet addresses, IPs, or local absolute paths exist before committing.
