# whycantiusemyname/pubgrub

Pure-MoonBit **PubGrub CDCL version solver** with generic `Range[V]` interval Boolean algebra, SemVer 2.0.0 requirement compiler, conflict-driven clause learning, human-readable derivation-tree conflict reports, and Mermaid diagram export.

## Packages

- `whycantiusemyname/pubgrub` — High-level `SemverRegistry`, lockfile formatting, conflict reports, and Mermaid export.
- `whycantiusemyname/pubgrub/ranges` — Generic disjoint-interval `Range[V]` Boolean algebra.
- `whycantiusemyname/pubgrub/semver` — SemVer 2.0.0 parser/comparator and Cargo/npm-style constraint compiler (`^`, `~`, `*`, `>=`, `<`, `!=`, `||`).
- `whycantiusemyname/pubgrub/solver` — Generic PubGrub CDCL engine (`resolve`), `OfflineProvider`, independent `verify_solution`, derivation tree reporter, and Mermaid exporters.
- `whycantiusemyname/pubgrub/cmd/demo` — Runnable 5-scenario CLI showcase (`moon run cmd/demo`).

## Quick Start

```bash
moon check --deny-warn
moon test
moon run cmd/demo
```

See [README.md](README.md) for full bilingual documentation, architecture diagram, and examples.
