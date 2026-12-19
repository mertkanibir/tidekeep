SHELL := /bin/bash
export PATH := $(HOME)/.cargo/bin:$(PATH)

.PHONY: all app run test engine check
all: app
engine:
	Scripts/engine.sh
app: engine
	Scripts/bundle.sh
run: app
	open dist/Tidekeep.app
test: engine
	/usr/bin/env cargo test --locked --manifest-path Engine/Cargo.toml
	Scripts/swift.sh test
check: test
	Verification/check.sh
	/usr/bin/env cargo clippy --locked --manifest-path Engine/Cargo.toml --all-targets -- -D warnings
	/usr/bin/env cargo fmt --check --manifest-path Engine/Cargo.toml
