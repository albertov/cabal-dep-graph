## Contracts

### blast-radius command (BLAST_RADIUS-FR-001, BLAST_RADIUS-FR-002)

- **Boundary**: CLI — `cabal-dep-graph blast-radius <package>`
- **Direction**: inbound (user → tool)
- **Input**: `PackageName` (positional arg), optional `--delta[=<rev-range>]`, optional `--json | --html`, optional `--no-color`
- **Output**: Blast-radius count + list of affected package names. With `--delta`: annotated as NEW/REMOVED/UNCHANGED.
- **Errors**: Unknown package name → exit 1, stderr message with suggestion. Invalid rev → exit 1, stderr message.
- **Preconditions**: Current directory is inside a git repository.
- **Postconditions**: Exit 0 on success. Output is deterministic for a given rev.

#### Example
```
Input:  cabal-dep-graph blast-radius core-types
Output:
  Blast radius: 5 packages

  api-server
  worker
  integration-tests
  admin-tool
  monitoring

Input:  cabal-dep-graph blast-radius core-types --json
Output: {"package":"core-types","count":5,"packages":["admin-tool","api-server","integration-tests","monitoring","worker"]}

Input:  cabal-dep-graph blast-radius core-types --delta
Output:
  Blast radius: 5 packages (+1 since merge-base)

  + admin-tool        (NEW)
    api-server
    integration-tests
    monitoring
    worker
```

---

### why-depends command (WHY_DEPENDS-FR-001, WHY_DEPENDS-FR-002, WHY_DEPENDS-FR-003)

- **Boundary**: CLI — `cabal-dep-graph why-depends <source> <target>`
- **Direction**: inbound
- **Input**: Two `PackageName` positional args (source, target), optional `--delta[=<rev-range>]`, optional `--json | --html`, optional `--no-color`
- **Output**: Collapsible tree of all dependency paths from source to target. With `--delta`: paths annotated as NEW/REMOVED/UNCHANGED.
- **Errors**: Unknown package → exit 1. No dependency relationship → exit 0 with "no dependency" message. Path limit exceeded → truncation notice.
- **Preconditions**: Current directory is inside a git repository.
- **Postconditions**: Exit 0 on success (including "no dependency" case). Paths limited to 100 max.

#### Example
```
Input:  cabal-dep-graph why-depends app core-types
Output:
  app
  ├── api-server
  │   ├── middleware → core-types
  │   └── auth → core-types
  └── worker → core-types

  3 paths found

Input:  cabal-dep-graph why-depends app core-types --json
Output: {"source":"app","target":"core-types","pathCount":3,"paths":[["app","api-server","middleware","core-types"],["app","api-server","auth","core-types"],["app","worker","core-types"]]}
```

---

### dep-weight command (DEP_WEIGHT-FR-001, DEP_WEIGHT-FR-002)

- **Boundary**: CLI — `cabal-dep-graph dep-weight <package>`
- **Direction**: inbound
- **Input**: `PackageName` (positional arg), optional `--delta[=<rev-range>]`, optional `--json | --html`, optional `--no-color`
- **Output**: Total dep-weight (sum of module counts in transitive closure) + dependency count.
- **Errors**: Unknown package → exit 1.
- **Preconditions**: Current directory is inside a git repository.
- **Postconditions**: Exit 0 on success.

#### Example
```
Input:  cabal-dep-graph dep-weight api-server
Output:
  Dep weight: 150 modules across 12 packages

  core-types        20
  middleware        15
  auth              12
  ...

Input:  cabal-dep-graph dep-weight api-server --json
Output: {"package":"api-server","totalWeight":150,"dependencyCount":12,"breakdown":[{"package":"core-types","modules":20},{"package":"middleware","modules":15},...]}
```

---

### depth command (DEPTH-FR-001, DEPTH-FR-002)

- **Boundary**: CLI — `cabal-dep-graph depth [package]`
- **Direction**: inbound
- **Input**: Optional `PackageName` (if omitted, computes global graph depth), optional `--delta[=<rev-range>]`, optional `--json | --html`, optional `--no-color`
- **Output**: Depth value (longest chain edge count) + the critical path.
- **Errors**: Unknown package → exit 1.
- **Preconditions**: Current directory is inside a git repository.
- **Postconditions**: Exit 0 on success.

#### Example
```
Input:  cabal-dep-graph depth
Output:
  Graph depth: 6

  app → api-server → middleware → auth → core-types → base-types

Input:  cabal-dep-graph depth api-server --json
Output: {"depth":4,"criticalPath":["api-server","middleware","auth","core-types","base-types"]}
```

---

### hub-score command (HUB_SCORE-FR-001, HUB_SCORE-FR-002, HUB_SCORE-FR-003)

- **Boundary**: CLI — `cabal-dep-graph hub-score [package]`
- **Direction**: inbound
- **Input**: Optional `PackageName` (if omitted, lists all packages ranked by hub-score), optional `--delta[=<rev-range>]`, optional `--json | --html`, optional `--no-color`
- **Output**: Hub score (fan-in × fan-out) with breakdown. Without package: ranked table of all packages.
- **Errors**: Unknown package → exit 1.
- **Preconditions**: Current directory is inside a git repository.
- **Postconditions**: Exit 0 on success.

#### Example
```
Input:  cabal-dep-graph hub-score middleware
Output:
  Hub score: 32  (fan-in: 8, fan-out: 4)

Input:  cabal-dep-graph hub-score --json
Output: {"packages":[{"package":"middleware","hubScore":32,"fanIn":8,"fanOut":4},{"package":"auth","hubScore":18,"fanIn":6,"fanOut":3},...]}
```

---

### ripple-score command (RIPPLE_SCORE-FR-001, RIPPLE_SCORE-FR-002)

- **Boundary**: CLI — `cabal-dep-graph ripple-score <package>`
- **Direction**: inbound
- **Input**: `PackageName` (positional arg), optional `--delta[=<rev-range>]`, optional `--json | --html`, optional `--no-color`
- **Output**: Ripple score (sum of blast-radius weights) + blast-radius count + top contributors.
- **Errors**: Unknown package → exit 1.
- **Preconditions**: Current directory is inside a git repository.
- **Postconditions**: Exit 0 on success.

#### Example
```
Input:  cabal-dep-graph ripple-score core-types
Output:
  Ripple score: 250  (15 packages in blast radius)

  Top contributors:
    api-server        45 modules
    worker            38 modules
    admin-tool        32 modules
    ...

Input:  cabal-dep-graph ripple-score core-types --json
Output: {"package":"core-types","rippleScore":250,"blastRadiusCount":15,"topContributors":[{"package":"api-server","modules":45},{"package":"worker","modules":38},...]}
```

---

### ripple-report command (RIPPLE_REPORT-FR-001, RIPPLE_REPORT-FR-002)

- **Boundary**: CLI — `cabal-dep-graph ripple-report`
- **Direction**: inbound
- **Input**: No positional args. Optional `--delta[=<rev-range>]`, optional `--json | --html`, optional `--no-color`, optional `--lint` with `--max-ripple-score=N`, `--max-increase=N` (with --delta), `--max-depth=N`, `--max-dep-weight=N`
- **Output**: Ranked table of all packages (descending by ripple-score) with columns: name, ripple-score, blast-radius count, modules, fan-in, fan-out. Summary statistics header.
- **Errors**: `--lint` without `--max-*` → exit 1. `--max-increase` without `--delta` → exit 1.
- **Preconditions**: Current directory is inside a git repository.
- **Postconditions**: Exit 0 on success (or lint pass). Exit non-zero on lint violation.

#### Example
```
Input:  cabal-dep-graph ripple-report
Output:
  Ripple Report — 20 packages, 45 edges, depth 6, total ripple: 1250

  Package          Ripple  Blast  Modules  Fan-in  Fan-out
  ─────────────────────────────────────────────────────────
  core-types         500     18       20      18        2
  middleware         200     12       15       8        4
  auth               150     10       12       6        3
  ...

Input:  cabal-dep-graph ripple-report --delta --lint --max-increase=10
Output:
  LINT FAIL: 1 violation

  core-types: ripple-score increased by 25 (475 → 500), max allowed: 10

  (exit code 1)

Input:  cabal-dep-graph ripple-report --json
Output: {"summary":{"packages":20,"edges":45,"depth":6,"totalRipple":1250},"packages":[{"name":"core-types","rippleScore":500,"blastRadius":18,"modules":20,"fanIn":18,"fanOut":2},...]}
```

---

### Cross-cutting: --delta flag (DELTA_MODE-FR-001 through FR-005)

- **Boundary**: CLI flag available on all commands
- **Direction**: inbound
- **Input**: `--delta` (bare), `--delta=<rev>`, or `--delta=<rev1>..<rev2>`
- **Output**: Modifies any command's output to show differences between two revisions
- **Errors**: Invalid rev → exit 1 with git error. Neither `main` nor `master` exists for bare `--delta` → exit 1 with suggestion.
- **Preconditions**: Git repo with the specified revisions available locally.
- **Postconditions**: Two graphs constructed (base, head). Output annotated with NEW/REMOVED/CHANGED/UNCHANGED.

#### Rev resolution
```
--delta              → merge-base(auto-detect-base, HEAD)..HEAD
--delta=v1.0         → v1.0..HEAD
--delta=v1.0..v2.0   → v1.0..v2.0
--delta=main~30..main → main~30..main

Auto-detect base: try "main", then "master", then error.
```

---

### Cross-cutting: --evolution flag (EVOLUTION_MODE-FR-001 through FR-008)

- **Boundary**: CLI flag available on metric commands (not why-depends)
- **Direction**: inbound
- **Input**: `--evolution=<rev>..<rev>` (both revs required)
- **Output**: Time-series of metric values at every cabal-touching commit in the range. Terminal: table with sparklines. JSON: full time-series array. HTML: interactive line charts.
- **Errors**: Invalid rev → exit 1. Used with `--delta` → exit 1 (mutually exclusive). Used on `why-depends` → exit 1.
- **Preconditions**: Git repo with the specified revisions available locally.
- **Postconditions**: One graph constructed per cabal-touching commit. Progress on stderr for ranges > 10 commits. Blob-level caching avoids redundant parsing.

#### Example
```
Input:  cabal-dep-graph ripple-report --evolution=v1.0..v2.0
Output:
  Ripple evolution — 15 commits (200 total, 15 touching .cabal), v1.0..v2.0

  Package        v1.0   ···    v2.0   Change
  ─────────────────────────────────────────────
  core-types      420   ▁▂▃▅▇   500   +80  ↑
  middleware      200   ▂▂▂▂▂   195    -5  ↓
  auth            150   ▁▁▃▃▃   180   +30  ↑

Input:  cabal-dep-graph ripple-report --evolution=v1.0..v2.0 --json
Output: {"range":{"from":"v1.0","to":"v2.0"},"commitsTotal":200,"commitsEvaluated":15,"timeSeries":[{"commit":"abc123","date":"2025-06-15T10:30:00Z","packages":[{"name":"core-types","rippleScore":420},...]},...]
```

---

### Cross-cutting: output format flags (OUTPUT_MODES-FR-001 through FR-008)

- **Boundary**: CLI flags available on all commands
- **Direction**: inbound
- **Input**: `--json`, `--html`, `--no-color` (mutually exclusive: `--json` and `--html`)
- **Output**: Controls output format. Default: colorful ANSI terminal. `--json`: machine-readable JSON. `--html`: self-contained single-file HTML.
- **Errors**: `--json --html` together → exit 1.
- **Preconditions**: None beyond the command's own preconditions.
- **Postconditions**: Terminal output is deterministic (no timestamps). JSON is valid JSON. HTML is self-contained (no external deps).

#### Color detection
```
Color ON when:  stdout is TTY AND TERM != dumb AND NO_COLOR not set AND --no-color not passed
Color OFF when: any of the above conditions fail
```

---

## Contract Index

| Contract | Boundary | Direction | Traces To |
|----------|----------|-----------|-----------|
| blast-radius | CLI command | inbound | BLAST_RADIUS-FR-001, BLAST_RADIUS-FR-002 |
| why-depends | CLI command | inbound | WHY_DEPENDS-FR-001, WHY_DEPENDS-FR-002, WHY_DEPENDS-FR-003 |
| dep-weight | CLI command | inbound | DEP_WEIGHT-FR-001, DEP_WEIGHT-FR-002 |
| depth | CLI command | inbound | DEPTH-FR-001, DEPTH-FR-002 |
| hub-score | CLI command | inbound | HUB_SCORE-FR-001, HUB_SCORE-FR-002, HUB_SCORE-FR-003 |
| ripple-score | CLI command | inbound | RIPPLE_SCORE-FR-001, RIPPLE_SCORE-FR-002 |
| ripple-report | CLI command | inbound | RIPPLE_REPORT-FR-001, RIPPLE_REPORT-FR-002 |
| --delta flag | CLI cross-cutting | inbound | DELTA_MODE-FR-001 through FR-005 |
| --evolution flag | CLI cross-cutting | inbound | EVOLUTION_MODE-FR-001 through FR-008 |
| output format flags | CLI cross-cutting | inbound | OUTPUT_MODES-FR-001 through FR-008 |
