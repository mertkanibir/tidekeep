SHELL := /bin/bash
export PATH := $(HOME)/.cargo/bin:$(PATH)

.PHONY: all app run test engine check
all: app
engine:
	cargo build --release --locked --manifest-path Engine/Cargo.toml
app: engine
	Scripts/bundle.sh
run: app
	open dist/Tidekeep.app
test: engine
	cargo test --locked --manifest-path Engine/Cargo.toml
	Scripts/swift.sh test
check: test
	cargo clippy --locked --manifest-path Engine/Cargo.toml --all-targets -- -D warnings
	cargo fmt --check --manifest-path Engine/Cargo.toml
