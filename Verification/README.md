# Review gate

**Status** · The native Rust predicate and the Rust-compatible projection of the Rattle model agree on every 16-bit input. The actual Rattle build, AnTT obligations and Linux executable comparison still require a supported builder. No formal verification claim applies to the macOS app.

## One decision for one item

The Rust scanner includes [policy.rs](policy.rs) and exposes the function as `tide_review_gate_v1`. The Mac caller supplies one word of positive evidence for one immutable selection. A missing or unknown fact clears its bit. A blocked item stays out of the move operation.

| Bit | Required evidence | Missing code |
|---:|---|---:|
| 0 | Live grant and unchanged root | 1 |
| 1 | Strict descendant, ancestors and volume checked | 2 |
| 2 | Supported local cache layout | 3 |
| 3 | Complete inventory | 4 |
| 4 | Outside protected paths | 5 |
| 5 | Quiet under the age policy | 6 |
| 6 | Explicit approval for this item | 7 |
| 7 | Unique, disjoint selection | 8 |
| 8 | Current plan, session and policy | 9 |
| 9 | Same object and metadata | 10 |
| 10 | Unchanged child inventory | 11 |
| 11 | Execution prerequisites including durable intent | 12 |
| 12–15 | Reserved, all must be zero | 13 if any are set |

Reserved bits take precedence. Otherwise the lowest missing bit determines the reason. Only `0x0fff` returns zero. This means the native caller may proceed to its final checks. It grants no filesystem authority. For instance, changing a pin clears bit 4. An otherwise complete word becomes `0x0fef` and must return 5.

## Reproduce the host check

Run this from the repository root with a modern Rust compiler on the path.

```sh
./Verification/check.sh
```

The command runs locally on synthetic integers. It uses a temporary build directory, no network and no user project files.

1. [oracle.rs](oracle.rs) counts trailing ones to derive the expected reason. It checks the production early-return predicate for all 65,536 inputs, including 61,440 reserved words, and verifies the histogram.
2. [review/src/lib.rt](review/src/lib.rt) computes priority in reverse order and separately checks eligibility. Its arithmetic and control flow are ordinary Rust as well. The host script strips exactly the totality and postcondition lines, compiles the remaining body with rustc, and compares all four columns emitted by [vectors.rs](vectors.rs) against the oracle.
3. An intentionally incorrect temporary model omits the pin check. The script requires evidence of that failure at word 4079. No production source is modified.

The projection skips the AnTT specifications and proof obligations. It cannot detect an invalid Rattle contract, an AnTT elaboration failure or a compiler difference. The negative control checks that a wrong policy outcome reaches the comparison data.

## Check the real research model

Use only a trusted checkout and an isolated **x86-64 Linux machine with AVX2**. Anthropic describes Rattle as an unmaintained research preview. No Linux runner, compiler download or customer input is part of the app.

The source is written against [Anthropic Rattle at 3237c14](https://github.com/anthropics/rattle/tree/3237c1496bb7566637d2bacf51c67d8c984d4e56). Follow its [bootstrap instructions](https://github.com/anthropics/rattle/blob/3237c1496bb7566637d2bacf51c67d8c984d4e56/rattle/README.md#building-from-source) in a separate trusted checkout at that exact revision. Upstream estimates 32 GiB and four to six hours on twelve cores. Install Bazelisk as `bazel` and provide rustc. From Tidekeep’s root, pass the root of the bootstrapped Git checkout.

```sh
./Verification/check-rattle.sh /path/to/anthropics-rattle
```

The script rejects unsupported hosts, mismatched commits and tracked upstream changes. It stages a fresh local Bazel module, selects the compiler from the checkout and runs the checked build. Bazel may need network access to fetch build dependencies. The revision check identifies the source. It cannot authenticate an existing local compiler binary. Use a builder you trust.

- [review/specs/Lib.antt](review/specs/Lib.antt) defines independent readiness and priority on natural numbers, restricted by the caller’s u16 type.
- [review/proofs/Lib.antt](review/proofs/Lib.antt) supplies a direct proof tactic for readiness and the library’s default tactic for the remaining obligations. It also requests two independent checks. A finite lemma relates readiness to a zero diagnostic on all 4,096 version-one words using [native.Bool.eq_of_all_below](https://github.com/anthropics/rattle/blob/3237c1496bb7566637d2bacf51c67d8c984d4e56/antt/lib/native/src/Bool.antt). A separate arithmetic lemma requests code 13 for every higher input. [The guide](https://github.com/anthropics/rattle/blob/3237c1496bb7566637d2bacf51c67d8c984d4e56/rattle/docs/GUIDE.md#proofs) explains how generated goals and answers fit together.
- The [library target](review/BUILD.bazel) asks Rattle to check the total functions against those specifications. The [driver](BUILD.bazel) compiles the same production policy file in [Rattle’s Rust dialect](https://github.com/anthropics/rattle/blob/3237c1496bb7566637d2bacf51c67d8c984d4e56/rattle/tests/dialect/README.md), then emits both results alongside readiness for every input. The host oracle compares all columns.
- Preserve the revision, toolchain versions, build output and any assumptions when reporting results. Treat a skipped toolchain, an unresolved goal or a vector mismatch as a blocker for model verification. Never use an unproved build as evidence.

Even a passing checked build would cover the reference functions under [upstream’s trust assumptions](https://github.com/anthropics/rattle/blob/3237c1496bb7566637d2bacf51c67d8c984d4e56/rattle/docs/THREAT_MODEL.md). Agreement with the production Rust function is an exhaustive finite comparison. It does not establish that the app collected truthful evidence, that all bits refer to the same object, that paths cannot race with changes on disk, or that a Trash operation will succeed.
