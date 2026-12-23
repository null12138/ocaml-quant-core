.PHONY: build test fmt clean

build:
	dune build

test:
	dune runtest

fmt:
	dune build @fmt --auto-promote

clean:
	dune clean
