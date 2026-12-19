#!/usr/bin/env python3
"""Emit deterministic notices from the host's locked, cached Cargo dependencies."""

import json
import os
from pathlib import Path
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
REGISTRY = "registry+https://github.com/rust-lang/crates.io-index"
# Fail closed on new license expressions. Only reviewed alternatives belong here.
MIT_OPTIONS = {"MIT", "MIT OR Apache-2.0", "MIT/Apache-2.0", "Unlicense OR MIT"}
UNICODE = "(MIT OR Apache-2.0) AND Unicode-3.0"


def dependencies():
    """Follow normal and build edges, treating procedural macros as build tools."""
    os.environ["PATH"] = str(Path.home() / ".cargo/bin") + os.pathsep + os.environ["PATH"]
    version = subprocess.check_output(["rustc", "-vV"], cwd=ROOT, text=True)
    host = next(line.split()[1] for line in version.splitlines() if line.startswith("host: "))
    metadata = json.loads(subprocess.check_output([
        "cargo", "metadata", "--offline", "--locked", "--format-version=1",
        "--manifest-path", "Engine/Cargo.toml", "--filter-platform", host,
    ], cwd=ROOT))
    packages = {p["id"]: p for p in metadata["packages"]}
    graph = {node["id"]: node["deps"] for node in metadata["resolve"]["nodes"]}
    root = metadata["resolve"]["root"]

    def reachable(include_build):
        seen, pending = {root}, [root]
        while pending:
            for dependency in graph[pending.pop()]:
                key = dependency["pkg"]
                if key in seen:
                    continue
                kinds = {edge["kind"] for edge in dependency["dep_kinds"]}
                if None not in kinds and not (include_build and "build" in kinds):
                    continue
                if not include_build and any("proc-macro" in t["kind"] for t in packages[key]["targets"]):
                    continue
                seen.add(key)
                pending.append(key)
        return seen - {root}

    runtime = reachable(False)
    all_deps = reachable(True)
    if not runtime:
        raise SystemExit("No Tidekeep engine dependencies found. Check the Cargo manifest.")
    for key in sorted(all_deps, key=lambda k: (packages[k]["name"], packages[k]["version"])):
        yield packages[key], key in runtime


def license_texts(package):
    name, expression = package["name"], package["license"]
    if package["source"] != REGISTRY or expression not in MIT_OPTIONS | {UNICODE}:
        raise SystemExit(f"Review the dependency source and license for {name} before packaging.")
    folder = Path(package["manifest_path"]).parent
    mit = folder / "LICENSE-MIT"
    if expression == "MIT" and not mit.exists():
        mit = folder / "LICENSE"
    files = [(mit, "Permission is hereby granted")]
    if expression == UNICODE:
        files.append((folder / "LICENSE-UNICODE", "UNICODE LICENSE V3"))
    for path, marker in files:
        if path.is_symlink() or not path.is_file():
            raise SystemExit(f"Missing {path.name} for {name}. Check the Cargo cache.")
        text = path.read_text(encoding="utf-8")
        if marker not in text:
            raise SystemExit(f"Review the unexpected contents of {path.name} for {name}.")
        yield path.name, text


def report():
    lines = ["Tidekeep third-party notices", "",
             "Rust dependencies of the Tidekeep engine, including build tools.",
             "Each license below applies to the named dependency.", ""]
    for package, runtime in dependencies():
        name, version = package["name"], package["version"]
        category = "engine dependency" if runtime else "build dependency"
        lines.extend(["-" * 72, f"{name} {version} ({category})",
                      f"https://crates.io/crates/{name}/{version}",
                      f"Declared license: {package['license']}", ""])
        for filename, text in license_texts(package):
            lines.extend([filename, "", text, ""])
    return "\n".join(lines).encode("utf-8")


if __name__ == "__main__":
    sys.stdout.buffer.write(report())
