## Why

Large Haskell mono-repos suffer from invisible coupling: a change to one package can trigger rebuilds across dozens of others, but there's no tooling to quantify this or catch regressions. Teams need visibility into dependency structure to make informed decisions about package boundaries, and CI needs guardrails to prevent coupling from silently growing.

## What Changes

- New CLI tool that ingests `.cabal` files entirely through git (`git ls-files` to discover, `git show` to read contents) — **zero filesystem access for ingest**, no risk of traversing build artifacts, no checkout alteration, works against any rev. Parses them to build an internal dependency graph of all mono-repo packages and their components
- Query: **blast-radius** — given a package, compute the transitive closure of all packages that would rebuild if it changes (all reverse-transitive dependents)
- Query: **why-depends** — given packages A and B, show all dependency paths from A to B as a collapsible tree, explaining why A rebuilds when B changes
- Query: **dep-weight** — given a package, compute the total weight of its transitive dependency closure (everything it pulls in), measuring how "heavy" a package is to depend on
- Query: **depth** — compute the longest dependency chain in the graph (critical path), indicating build serialization pressure
- Query: **hub-score** — score a package by combined fan-in × fan-out, identifying coupling bottlenecks that are both heavily depended-on and heavy dependers — the best refactoring targets
- Query: **ripple-score** — score a package by the total weight of its blast-radius closure, where weight is the sum of each affected package's size (e.g., module count), measuring the total rebuild cost when that package changes
- Query: **ripple-report** — produce a sorted (descending by ripple-score) table of all packages, serving as the top-level health dashboard
- Cross-cutting flag: **`--delta`** — available on all commands, compares the dependency graph between two revisions and shows what changed. Defaults to `merge-base(main, HEAD)..HEAD` (the PR diff). Accepts `--delta=<rev>` for explicit base or `--delta=<rev1>..<rev2>` for arbitrary range. Effect varies by command:
  - `blast-radius --delta`: which packages are newly in / removed from the blast radius
  - `why-depends --delta`: highlight new dependency paths (why does A *now* depend on B?)
  - `dep-weight --delta`: weight change (+/- modules pulled in)
  - `depth --delta`: critical path length change
  - `hub-score --delta`: fan-in/fan-out changes
  - `ripple-score --delta`: score change with before/after
  - `ripple-report --delta`: full table diff — new/removed packages, score changes
- Three output formats, available on all commands:
  - **Default (terminal)**: beautiful, colorful CLI output — ANSI colors, Unicode box-drawing, sparklines, color-coded severity. A joy to read in a terminal. Supports `--no-color` flag, and automatically falls back to graceful plain-text output when stdout is a pipe or the terminal lacks color support (respects `NO_COLOR` env var / `TERM=dumb`).
  - **`--json`**: machine-readable JSON for scripting, metrics pipelines, and programmatic consumption
  - **`--html`**: self-contained single-file HTML report (all CSS/JS inlined, no external dependencies) — visually stunning, suitable for publishing as Jenkins build artifacts. Interactive where appropriate (collapsible trees for why-depends, sortable tables for ripple-report, hover details).
- Cross-cutting flag: **`--evolution=<rev>..<rev>`** — available on metric commands (ripple-report, ripple-score, dep-weight, depth, hub-score, blast-radius), builds the graph at every commit between two revisions and produces a time-series table with trend sparklines. Intelligently filters to only commits that touch `.cabal` files (skipping no-ops). Evaluates all matching commits (no sampling). In JSON: full time-series array. In HTML: interactive charts.
- **Lint mode**: configurable thresholds that exit non-zero when a metric exceeds a limit or increases beyond a delta, suitable for CI gating (composes with `--delta` for regression detection)

## Capabilities

### New Capabilities

- `graph-construction`: Discovering `.cabal` files via `git ls-files` and reading their contents via `git show` — never touches the working tree (no checkout alteration needed, works on any rev). Parses cabal files, extracts per-component dependency declarations, and builds the internal package dependency graph
- `blast-radius`: Computing the transitive closure of reverse dependencies (all packages that rebuild when a given package changes)
- `why-depends`: Finding and displaying all dependency paths between two packages as a tree structure, with delta support to highlight new paths
- `dep-weight`: Computing the total weight (e.g., module count) of a package's transitive dependency closure — how heavy it is to depend on
- `depth`: Computing the longest dependency chain (critical path) in the graph
- `hub-score`: Scoring packages by combined fan-in × fan-out to identify coupling bottlenecks worth refactoring
- `ripple-score`: Scoring a package by the aggregate weight of its blast-radius closure — the total rebuild cost it imposes on the repo when it changes
- `ripple-report`: Generating a ranked report of all packages by ripple-score, serving as the top-level coupling health dashboard
- `delta-mode`: Cross-cutting `--delta[=<rev-range>]` flag that compares graph state across git revisions, defaulting to `merge-base(main, HEAD)..HEAD`
- `evolution-mode`: Cross-cutting `--evolution=<rev>..<rev>` flag that builds graphs at every cabal-touching commit in a range and produces time-series output with trends
- `output-modes`: Three output formats — colorful ANSI terminal (default), `--json` for machine consumption, `--html` for self-contained stunning single-file reports (viewable in Jenkins). Plus CI lint mode with configurable thresholds and non-zero exit codes

### Modified Capabilities

(none — greenfield project)

## Testing Strategy

- **TDD workflow**: strict red-green-refactor — no implementation without a failing test first
- **Acceptance tests**: every functional requirement and edge case has a corresponding test against fixture cabal projects (small synthetic mono-repos checked into the test suite)
- **Snapshot tests**: for CLI (plain-text, no-color) and JSON output of every command. Good DX:
  - Easy to update: single command to accept new snapshots (e.g., `--accept` flag or env var)
  - Easy to review: diffs are readable and meaningful (deterministic output, no timestamps/paths that churn)
  - Easy to add: adding a new snapshot test is a one-liner, not boilerplate-heavy
  - HTML output is NOT snapshot-tested (too brittle, tested manually / visually)
- **Property tests**: algebraic laws on the graph via hspec's built-in QuickCheck integration (e.g., blast-radius of a leaf is empty, blast-radius of root is everything, dep-weight is monotonic with added edges)

## Build & Dev Environment

- **Hermetic Nix flake** following the `openapi-codegen` pattern:
  - `haskell.nix` with `cabalProject` for hermetic Haskell builds (GHC 9.12)
  - `shellFor` devshell with `cabal`, `hlint`, `fourmolu`, `ghcid`
  - `treefmt-nix` for formatting (nixfmt, fourmolu, deadnix)
  - Nix checks: formatting, hlint, test suite
  - IOG binary cache for fast CI builds
- **Git interface**: `shelly` with `proc` (never `shell`/`System.Process`) for all git commands

## Impact

- **New binary/library**: standalone Haskell tool, no changes to existing code
- **Dependencies**: `Cabal-syntax` for `.cabal` file parsing, `containers` (`Data.Graph`) for graph operations, `shelly` for git interface, `neat-interpolation` for quasiquoted HTML/text templating
- **Test dependencies**: `hspec` (with built-in QuickCheck for property tests), `hspec-golden` for snapshot testing, `criterion` for benchmarks, test fixtures (synthetic `.cabal` projects of varying sizes)
- **CI integration**: designed to be invoked as a CI step; lint mode returns non-zero exit codes on threshold violations; `--delta` defaults to PR diff for zero-config CI usage
- **No breaking changes**: entirely additive
