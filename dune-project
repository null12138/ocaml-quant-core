(lang dune 3.16)
(name ocaml_quant_core)

(generate_opam_files true)

(license MIT)
(authors "null12138")
(source (github null12138/ocaml-quant-core))

(package
 (name ocaml_quant_core)
 (synopsis "Minimal Jane Street OCaml core library for crypto & quantitative trading systems")
 (depends
  (ocaml (>= 5.1))
  (dune (>= 3.16))
  base
  core
  ppx_jane))
