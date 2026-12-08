# pubgrub.mbt

**Pure-MoonBit PubGrub CDCL Version Solver** — generic interval-set Boolean algebra, SemVer 2.0 requirement compiler, conflict-driven clause learning, human-readable derivation-tree error reporting, Mermaid diagram export, and brute-force differential verification.

**纯 MoonBit 实现的 PubGrub CDCL 版本依赖求解器** —— 通用版本区间布尔代数、SemVer 2.0 约束编译器、冲突驱动子句学习（CDCL）、人类可读冲突推导报告、Mermaid 依赖/冲突图导出与独立暴力求解差分验证。

[![License: Apache-2.0](https://img.shields.io/badge/License-Apache--2.0-blue.svg)](LICENSE)
[![Targets: wasm | wasm-gc | js](https://img.shields.io/badge/Targets-wasm%20%7C%20wasm--gc%20%7C%20js-purple.svg)](#verification--testing)
[![Zero Dependencies](https://img.shields.io/badge/Dependencies-0%20external-green.svg)](moon.mod)

---

## Why `pubgrub.mbt`? / 项目定位

Modern package managers (**Python `uv`**, **Dart `pub`**, **Poetry**, **SwiftPM**, **`pubgrub-rs`**) rely on Natalie Weizenbaum's **PubGrub** algorithm because naive backtracking fails exponentially on diamond conflicts and produces cryptic error messages.

`pubgrub.mbt` brings a **zero-dependency, cross-target (`wasm` / `wasm-gc` / `js`)** PubGrub engine to the MoonBit ecosystem:

- **Generic Core (`ranges` + `solver`)**: Works over any package type `P : Hash + Eq + Compare` and any totally ordered version type `V : Compare + Eq`.
- **Exact Interval Boolean Algebra (`ranges`)**: Canonical sorted disjoint intervals supporting `union`, `intersection`, `complement`, `difference`, `is_subset`, and `is_disjoint`, verified against full Boolean algebra laws (De Morgan, involution, absorption, identity, complementation).
- **SemVer 2.0 & Constraint Compiler (`semver`)**: Strict SemVer 2.0.0 §11 precedence parser (including numeric/alphanumeric pre-releases and build metadata) + Cargo/npm/MoonBit constraint syntax (`^`, `~`, `*`, `1.2.*`, `>=`, `<=`, `>`, `<`, `=`, `!=`, comma/space conjunction, `||` disjunction).
- **PubGrub CDCL Engine (`solver`)**:
  - Unit propagation over indexed incompatibilities
  - Conflict-avoiding decision making with fail-fast priority heuristic
  - Conflict resolution with non-chronological backjumping and derived incompatibility learning
  - Configurable selection policy: **`Highest`** (Cargo / uv / pub) and **`Lowest`** (Minimal Version Selection)
  - Independent `verify_solution` oracle checking completeness, constraints, and reachability
- **Explainable Conflict Reports & Mermaid Diagrams (`solver/report.mbt`)**:
  - Materializes the CDCL conflict derivation DAG into Weizenbaum-style natural English explanations with numbered line references for branching and shared proofs
  - Exports both resolved dependency graphs (`flowchart LR`) and conflict proof DAGs (`flowchart TD`) as Mermaid diagrams
- **Differential Fuzzing Verified (`solver/differential_test.mbt`)**:
  - Cross-checked against an independent brute-force backtracking oracle across **200 randomized acyclic & cyclic graphs** (with multi-interval unions, punctured exclusions, yanked versions, and both `Highest`/`Lowest` policies) — **200/200 exact agreement**.

---

## Architecture / 系统架构

```mermaid
flowchart TB
  CLI["cmd/demo (5 Runnable Scenarios)"] --> Facade["pubgrub (SemverRegistry + Lockfile Facade)"]
  Facade --> SemVer["semver (SemVer 2.0 Parser & Req Compiler)"]
  Facade --> Solver["solver (CDCL Engine + Reporter + Verifier)"]
  SemVer --> Ranges["ranges (Generic Range[V] Boolean Algebra)"]
  Solver --> Ranges
```

| Package | Path | Responsibility |
| --- | --- | --- |
| `ranges` | [`ranges/range.mbt`](ranges/range.mbt) | Canonical disjoint-interval set `Range[V]` and Boolean algebra operations |
| `semver` | [`semver/semver.mbt`](semver/semver.mbt), [`semver/req.mbt`](semver/req.mbt) | Strict SemVer 2.0.0 version parser/comparator and constraint-to-`Range` compiler |
| `solver` | [`solver/term.mbt`](solver/term.mbt), [`solver/incompatibility.mbt`](solver/incompatibility.mbt), [`solver/partial_solution.mbt`](solver/partial_solution.mbt), [`solver/provider.mbt`](solver/provider.mbt), [`solver/solver.mbt`](solver/solver.mbt), [`solver/report.mbt`](solver/report.mbt) | Generic PubGrub CDCL core, `OfflineProvider`, independent solution verifier, prose conflict reporter, and Mermaid exporter |
| root facade | [`pubgrub.mbt`](pubgrub.mbt) | Ergonomic `SemverRegistry`, `format_lockfile`, `format_conflict_report`, and Mermaid helpers |
| `cmd/demo` | [`cmd/demo/main.mbt`](cmd/demo/main.mbt) | Interactive showcase executing 5 real-world resolution & conflict scenarios |

---

## Quick Start / 快速上手

### 1. Prerequisites / 环境要求

Install the [MoonBit toolchain](https://www.moonbitlang.com/download) (`moon` CLI). Tested with `moon 0.1.20261207` / `moonc v1.0.0-rc2`.

### 2. Run Tests & Check / 运行测试与检查

```bash
# Strict static check (zero warnings allowed)
moon check --deny-warn

# Run full unit + algebraic-law + 200-graph differential fuzzing test suite
moon test

# Test across multiple MoonBit compilation targets
moon test --target wasm
moon test --target wasm-gc
moon test --target js
```

### 3. Run the 5-Scenario CLI Demo / 运行演示程序

```bash
moon run cmd/demo
```

The demo runs five self-contained scenarios:
1. **MoonBit Web Service Resolution** — SemVer caret/tilde constraints + automatic skipping of a yanked CVE version + verified lockfile & Mermaid dependency graph.
2. **CDCL Conflict Learning & Backtracking** — Highest major candidate triggers transitive conflict; solver learns incompatibilities, backtracks, and resolves cleanly.
3. **Highest vs Minimal Version Selection (MVS)** — Side-by-side lockfile comparison on the same registry.
4. **Unsolvable Diamond Conflict** — Human-readable PubGrub prose explanation + Mermaid `flowchart TD` derivation DAG.
5. **Satisfiable Circular Dependency Graph** — Breaks inconsistent cycle branch and settles on consistent mutual cycle.

---

## Library Usage Example / 代码示例

```moonbit
fn example() -> Unit raise @semver.SemverError {
  let reg = @pubgrub.SemverRegistry::new()
  reg.add("my-app", "0.1.0", [
    ("http-core", "^1.2.0"),
    ("router", "^2.0.0"),
  ])
  reg.add("http-core", "1.4.2", [("tls-kit", "^1.2.0")])
  reg.add("router", "2.1.3", [("http-core", ">=1.3.0, <2.0.0")])
  reg.add("tls-kit", "1.2.4", [])
  reg.yank("tls-kit", "1.2.5", "CVE-2026-0001")

  match reg.resolve("my-app", "0.1.0") {
    Solved(solution, stats) => {
      println(@pubgrub.format_lockfile(solution))
      println("conflicts=" + stats.conflicts.to_string())
    }
    NoSolution(failure) => {
      println(@pubgrub.format_conflict_report(failure))
    }
  }
}
```

### Sample Diamond Conflict Report Output / 冲突报告输出示例

```text
Because no versions of auth-plugin match >=1.0.0, <1.2.0 || >1.2.0, <2.0.0-0 and auth-plugin 1.2.0 depends on crypto-core >=1.0.0, <2.0.0-0, auth-plugin >=1.0.0, <2.0.0-0 requires crypto-core >=1.0.0, <2.0.0-0.
And because metrics-plugin 2.1.0 depends on crypto-core >=2.0.0, <3.0.0-0, auth-plugin >=1.0.0, <2.0.0-0 is incompatible with metrics-plugin 2.1.0.
And because no versions of metrics-plugin match >=2.0.0, <2.1.0 || >2.1.0, <3.0.0-0, auth-plugin >=1.0.0, <2.0.0-0 is incompatible with metrics-plugin >=2.0.0, <3.0.0-0.
And because edge-gateway 1.0.0 depends on auth-plugin >=1.0.0, <2.0.0-0, metrics-plugin >=2.0.0, <3.0.0-0 is incompatible with edge-gateway 1.0.0.
And because edge-gateway 1.0.0 depends on metrics-plugin >=2.0.0, <3.0.0-0, version solving failed.
```

---

## Verification & Testing / 测试与验证

| Test Suite | File | What It Verifies |
| --- | --- | --- |
| Interval Boolean Algebra | [`ranges/range_test.mbt`](ranges/range_test.mbt) | Adjacency merging, punctured holes, De Morgan, involution, absorption, commutativity, subset/disjointness |
| SemVer 2.0 & Req Compiler | [`semver/semver_test.mbt`](semver/semver_test.mbt) | Official SemVer 2.0.0 §11.4.4 precedence chain, ASCII lexical pre-release order, caret/tilde/wildcard/union/exclusion |
| Solver Core Invariants | [`solver/core_test.mbt`](solver/core_test.mbt) | Term De Morgan laws, incompatibility relations, trail backtracking |
| PubGrub Spec Scenarios | [`solver/solver_test.mbt`](solver/solver_test.mbt) | Official PubGrub spec examples (no-conflict, conflict avoidance, backtracking, diamond UNSAT, cycles, MVS, yanked versions) |
| Conflict Reports & Mermaid | [`solver/report_test.mbt`](solver/report_test.mbt) | Linear/diamond prose formatting and Mermaid `flowchart TD` / `flowchart LR` generation |
| Differential Oracle Fuzzer | [`solver/differential_test.mbt`](solver/differential_test.mbt) | **200 randomized acyclic & cyclic graphs** verified against an independent brute-force backtracking SAT oracle (100% soundness & completeness) |
| End-to-End Integration | [`pubgrub_test.mbt`](pubgrub_test.mbt) | Full `SemverRegistry` workflow from string specs to lockfile & reports |

---

## References & License / 参考与开源协议

- Algorithm design based on Natalie Weizenbaum's [PubGrub: Next-Generation Version Solving](https://github.com/dart-lang/pub/blob/master/doc/solver.md) specification.
- Original clean-room implementation in MoonBit.
- Licensed under the **Apache License 2.0** — see [LICENSE](LICENSE).
