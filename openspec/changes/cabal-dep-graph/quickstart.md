## Overview

`cabal-dep-graph` analyzes dependency coupling in Haskell mono-repos. Point it at any git repo containing `.cabal` files and it builds a dependency graph entirely from git (no filesystem access for ingest, no checkout alteration). Query the graph for blast radius, dependency weight, coupling hotspots, and more. Use it as a developer diagnostic, a CI lint gate, or a metrics dashboard.

## Prerequisites

- **Nix** with flakes enabled (recommended), OR
- **GHC 9.12** + **cabal-install** if building without nix
- **Git** — the tool reads all data through git commands
- The target repository must be a local git clone (bare clones work too)

## Setup

### With Nix (recommended)
```
$ git clone <repo-url> && cd cabal-dep-graph
$ nix develop          # enters dev shell with GHC, cabal, hlint, fourmolu, ghcid
$ cabal build
```

### Without Nix
```
$ git clone <repo-url> && cd cabal-dep-graph
$ cabal build
```

### Install
```
$ cabal install        # installs to ~/.cabal/bin/cabal-dep-graph
```

## Usage Examples

### See the full coupling report
```
$ cd /path/to/your/mono-repo
$ cabal-dep-graph ripple-report

  Ripple Report — 20 packages, 45 edges, depth 6, total ripple: 1250

  Package          Ripple  Blast  Modules  Fan-in  Fan-out
  ─────────────────────────────────────────────────────────
  core-types         500     18       20      18        2
  middleware         200     12       15       8        4
  auth               150     10       12       6        3
  ...
```

### What rebuilds when core-types changes?
```
$ cabal-dep-graph blast-radius core-types

  Blast radius: 5 packages

  api-server
  worker
  integration-tests
  admin-tool
  monitoring
```

### Why does app depend on core-types?
```
$ cabal-dep-graph why-depends app core-types

  app
  ├── api-server
  │   ├── middleware → core-types
  │   └── auth → core-types
  └── worker → core-types

  3 paths found
```

### How heavy is api-server to depend on?
```
$ cabal-dep-graph dep-weight api-server

  Dep weight: 150 modules across 12 packages

  core-types        20
  middleware        15
  auth              12
  ...
```

### What's the critical path?
```
$ cabal-dep-graph depth

  Graph depth: 6

  app → api-server → middleware → auth → core-types → base-types
```

### Find coupling bottlenecks
```
$ cabal-dep-graph hub-score

  Package          Score  Fan-in  Fan-out
  ──────────────────────────────────────
  middleware          32       8        4
  auth                18       6        3
  ...
```

### What changed in this PR?
```
$ cabal-dep-graph ripple-report --delta

  Ripple Report (delta: merge-base(main)..HEAD)

  Package          Ripple   Δ    Blast  Modules  Fan-in  Fan-out
  ──────────────────────────────────────────────────────────────
  core-types         500  +25      18       20      18        2
+ new-service         30  NEW       2        8       2        3
  middleware         200    0      12       15       8        4
```

### Compare two releases
```
$ cabal-dep-graph ripple-report --delta=v1.0..v2.0
```

### How did coupling evolve over time?
```
$ cabal-dep-graph ripple-report --evolution=v1.0..v2.0

  Ripple evolution — 15 commits (200 total, 15 touching .cabal), v1.0..v2.0

  Package        v1.0   ···    v2.0   Change
  ─────────────────────────────────────────────
  core-types      420   ▁▂▃▅▇   500   +80  ↑
  middleware      200   ▂▂▂▂▂   195    -5  ↓
  auth            150   ▁▁▃▃▃   180   +30  ↑
```

### Get JSON for scripting
```
$ cabal-dep-graph ripple-report --json | jq '.packages[0]'
{
  "name": "core-types",
  "rippleScore": 500,
  "blastRadius": 18,
  "modules": 20,
  "fanIn": 18,
  "fanOut": 2
}
```

### Generate HTML report for Jenkins
```
$ cabal-dep-graph ripple-report --html > report.html
$ cabal-dep-graph ripple-report --evolution=v1.0..v2.0 --html > evolution.html
```

### CI lint gate — fail if coupling regresses
```
$ cabal-dep-graph ripple-report --delta --lint --max-increase=10

  LINT FAIL: 1 violation

  core-types: ripple-score increased by 25 (475 → 500), max allowed: 10

  (exit code 1)
```

### CI lint gate — absolute thresholds
```
$ cabal-dep-graph ripple-report --lint --max-ripple-score=500 --max-depth=8
```

### Pipe-friendly (auto no-color)
```
$ cabal-dep-graph blast-radius core-types | wc -l
5
$ NO_COLOR=1 cabal-dep-graph ripple-report    # explicit no-color
$ cabal-dep-graph ripple-report --no-color     # also works
```

## Verification

- [ ] `cabal-dep-graph ripple-report` runs and shows a table — confirms graph construction and all scoring works
- [ ] `cabal-dep-graph blast-radius <some-package>` returns a list — confirms reverse-transitive closure works
- [ ] `cabal-dep-graph why-depends <A> <B>` shows a tree — confirms path enumeration works
- [ ] `cabal-dep-graph ripple-report --json | jq .` parses — confirms JSON output is valid
- [ ] `cabal-dep-graph ripple-report --delta` shows delta annotations — confirms two-graph comparison works
- [ ] `cabal-dep-graph ripple-report --html > test.html && open test.html` renders — confirms HTML generation works
- [ ] `cabal-dep-graph ripple-report --lint --max-ripple-score=0` exits non-zero — confirms lint gating works
