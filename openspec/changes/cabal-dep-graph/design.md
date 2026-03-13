## Context

We are building `cabal-dep-graph`, a CLI tool for analyzing dependency coupling in Haskell mono-repos. It ingests `.cabal` files entirely through git (zero filesystem access for ingest), builds an internal dependency graph, and supports seven query commands plus cross-cutting `--delta` and output format flags. The tool serves both as a developer-facing diagnostic and a CI lint gate.

Research resolved all technical unknowns:
- `Cabal-syntax` parses from ByteString (U-1)
- `Data.Graph` from `containers` covers all needed graph operations (U-5)
- `git ls-tree` + `git show` via `shelly` `proc` provides hermetic ingest (U-3, U-7)
- `hspec-golden` provides good snapshot testing DX (U-6)
- `@{date}` syntax is reflog-based and unreliable; accept raw revspecs only (U-4)

## Goals

- Pure, composable library core with a thin CLI shell — all query logic testable without IO
- Strict evaluation throughout to prevent space leaks on large repos (500+ packages)
- Beautiful terminal output with graceful degradation, plus JSON and HTML backends
- Delta mode as a cross-cutting concern, not per-command duplication
- TDD with acceptance tests for every FR/SC, snapshot tests for output, criterion benchmarks for performance

## Non-Goals

- Component-level graph granularity (GRAPH_CONSTRUCTION-QA-002: package-level only)
- Config file for lint thresholds (DELTA_MODE-QA-002: CLI flags only)
- Custom date syntax for `--delta` (U-4: accept git revspecs, users compose with git)
- Support for non-git repos or remote repos
- Visualization / graphviz output (potential follow-up)
- Cabal flag resolution (GRAPH_CONSTRUCTION-FR-004: conservative `ignoreConditions`)

## Decisions

### D-1: Module architecture — deep library, thin CLI shell
All graph construction, querying, scoring, and rendering logic lives in a library. The executable is a thin `optparse-applicative` CLI that parses args, calls library functions, and prints output. This makes all core logic unit-testable without IO.

- **Rationale**: Testability is the primary driver. Property tests and snapshot tests need pure functions. Addresses GRAPH_CONSTRUCTION-FR-*, BLAST_RADIUS-FR-*, etc. — every query is a pure function on a graph.
- **Alternatives considered**: Single executable with tests shelling out → slow, brittle snapshot tests. Monolithic module → poor separation.
- **Trade-off**: Slightly more boilerplate for the library/exe split.

Module layout:
```
src/
  CabalDepGraph/
    Git.hs              -- shelly git interface (IO boundary)
    Cabal/
      Parse.hs          -- ByteString → PackageInfo (parse-don't-validate boundary)
    Graph/
      Build.hs          -- [PackageInfo] → DepGraph
      Query.hs          -- blast-radius, dep-weight, depth, hub-score, ripple-score
      Paths.hs          -- why-depends (all-paths with path accumulation)
      Delta.hs          -- graph diffing for --delta mode
    Report/
      RippleReport.hs   -- ranked table construction
    Score/
      Types.hs          -- RippleScore, HubScore, DepWeight newtypes
    Output/
      Types.hs          -- Renderable typeclass + OutputFormat ADT
      Terminal.hs       -- ANSI colorful output
      Json.hs           -- aeson-based JSON output
      Html.hs           -- neat-interpolation HTML templates
    Lint.hs             -- threshold checking, exit codes
    Types.hs            -- core domain types (PackageName, DepGraph, etc.)
app/
  Main.hs               -- optparse-applicative CLI, thin shell
```

### D-2: Core domain types — newtypes and strict records
All domain concepts get newtypes: `PackageName`, `ModuleCount`, `RippleScore`, `HubScore`, `DepWeight`, `BlastRadius`. No raw `Text`, `Int`, or `[a]` in public APIs. All record fields strict (`!`) with `StrictData` extension.

- **Rationale**: Makes illegal states unrepresentable (typed-domain-modeling). A `RippleScore` can't accidentally be used as a `DepWeight`. Strict fields prevent thunk accumulation (GRAPH_CONSTRUCTION-NFR-003). Addresses all `-FR-001` requirements by giving each concept a distinct type.
- **Alternatives considered**: Type aliases → no safety. Unboxed types → premature optimization.
- **Trade-off**: More wrapping/unwrapping, but newtypes are zero-cost at runtime.

### D-3: Graph representation — `Data.Graph` with newtype wrapper
Wrap `Data.Graph` in a `DepGraph` newtype that hides the raw graph and exposes only typed query operations. The internal representation uses `graphFromEdges` for the forward graph and `transposeG` for the reverse graph (pre-computed at construction time).

- **Rationale**: `Data.Graph` is in `containers` (zero extra deps), provides `reachable`, `transposeG`, `topSort` — covers BLAST_RADIUS-FR-001, DEP_WEIGHT-FR-001, DEPTH-FR-001. Missing operations (all-paths, longest-path) are small DAG algorithms. Hidden constructor prevents consumers from breaking invariants.
- **Alternatives considered**: `algebraic-graphs` → more expressive but adds dependency, API is more complex than needed. Raw adjacency map → lose `reachable`/`topSort` from `Data.Graph`.
- **Trade-off**: Must implement all-paths and longest-path ourselves (estimated ~30 LOC each on a DAG).

### D-4: Git interface — `shelly` `proc` behind an abstract record
All git interaction goes through a `GitOps` service record:
```haskell
data GitOps m = GitOps
  { listFiles :: !Rev -> m [FilePath]
  , readFile  :: !Rev -> !FilePath -> m ByteString
  , mergeBase :: !Rev -> !Rev -> m Rev
  }
```
Production implementation uses `shelly` `proc`. Tests inject a pure mock. This satisfies GRAPH_CONSTRUCTION-FR-001, FR-002, and makes the entire graph construction testable without a git repo.

- **Rationale**: Service record DI (state-machine-ui-modeling pattern) gives us testability without typeclasses or monad transformers. `shelly` `proc` avoids shell injection and provides predictable argument handling (research U-7).
- **Alternatives considered**: `Has` typeclass → more complex, less explicit. Direct `shelly` calls everywhere → untestable. `typed-process` → viable but `shelly` was specified.
- **Trade-off**: Extra indirection through the record, but the testing benefit is worth it.

### D-5: Parse-don't-validate boundary at cabal ingestion
`Cabal.Parse` is the validation boundary. Raw `ByteString` from git goes in; `PackageInfo` (a validated, strict record) comes out. Parse failures are collected as `NonEmpty ParseError`, not thrown. The rest of the system works only with `PackageInfo` — never raw cabal data.

```haskell
data PackageInfo = PackageInfo
  { piName         :: !PackageName
  , piPath         :: !FilePath
  , piDependencies :: !(Set PackageName)  -- internal deps only, filtered
  , piModuleCount  :: !ModuleCount
  }
```

- **Rationale**: Parse-don't-validate (typed-domain-modeling). Once past this boundary, everything is valid by construction. Uses `ignoreConditions` for conservative dep flattening (GRAPH_CONSTRUCTION-FR-004). Counts ALL component modules (GRAPH_CONSTRUCTION-QA-001).
- **Alternatives considered**: Pass `GenericPackageDescription` through the system → leaks cabal internals, forces downstream code to handle parse edge cases.
- **Trade-off**: Lossy — we discard per-component breakdown. Acceptable since graph is package-level (GRAPH_CONSTRUCTION-QA-002).

### D-6: Output architecture — `Renderable` typeclass + `OutputFormat` sum type
Each query returns a typed result (e.g., `BlastRadiusResult`, `RippleReportResult`). A `Renderable` typeclass dispatches to the appropriate renderer based on an `OutputFormat` sum type:

```haskell
data OutputFormat = Terminal ColorMode | Json | Html
data ColorMode = Color | NoColor | Auto
```

`Auto` checks `isatty`, `NO_COLOR`, and `TERM=dumb` (OUTPUT_MODES-FR-002). Terminal, JSON, and HTML renderers are separate modules. The `--json` and `--html` flags select the format; mutually exclusive (OUTPUT_MODES-FR-008).

- **Rationale**: Separates data from presentation. Each renderer is independently testable. The `ColorMode` ADT makes the three states explicit — no boolean blindness. Addresses all OUTPUT_MODES-FR-* requirements.
- **Alternatives considered**: Printf-style rendering inline → untestable, duplicated. Single monolithic renderer → can't snapshot-test JSON separately.
- **Trade-off**: Three renderer implementations per query type — more code, but each is simple and independently testable.

### D-7: Delta mode — graph diffing as a cross-cutting combinator
Delta is NOT per-command logic. Instead, delta is a combinator that takes a query function and produces a delta-query:

```haskell
withDelta :: GitOps IO -> DeltaRange -> (DepGraph -> a) -> IO (Delta a)
data Delta a = Delta { deltaBase :: !a, deltaHead :: !a }
```

Each renderer knows how to render `Delta a` when it knows how to render `a`. Base branch auto-detection tries `main` then `master` (DELTA_MODE-QA-001, DELTA_MODE-FR-002).

- **Rationale**: Avoids duplicating every command for delta mode. The `Delta` wrapper is a functor — renderers can diff generically. Two graph constructions happen (one per rev), which composes naturally with the git-only ingest (DELTA_MODE-FR-001). Addresses DELTA_MODE-FR-001 through FR-005.
- **Alternatives considered**: Per-command delta implementations → massive duplication. Single "diff two reports" post-processor → loses semantic information about NEW/REMOVED/CHANGED.
- **Trade-off**: Some queries need custom diff logic (e.g., why-depends path annotations), so the combinator provides the raw data but renderers do semantic diffing.

### D-8: Lint mode — threshold predicates composed with output
Lint is orthogonal to output format. A `LintConfig` captures thresholds:

```haskell
data LintConfig = LintConfig
  { maxRippleScore :: !(Maybe RippleScore)
  , maxDepWeight   :: !(Maybe DepWeight)
  , maxDepth       :: !(Maybe Int)
  , maxIncrease    :: !(Maybe RippleScore)  -- only with --delta
  }
```

After a query runs, lint checks are evaluated. Violations are collected and reported in the chosen output format. Exit code is non-zero if any violation exists (OUTPUT_MODES-FR-006, FR-007). `--lint` without any `--max-*` is rejected (OUTPUT_MODES-EDGE-002).

- **Rationale**: Lint as a post-processing step keeps query logic pure. `Maybe` thresholds mean "not checked" — only specified thresholds are enforced.
- **Alternatives considered**: Lint as a separate command → loses composition with `--delta`. Lint config file → explicitly out of scope (DELTA_MODE-QA-002).
- **Trade-off**: CLI gets verbose with many `--max-*` flags, but CI scripts only set them once.

### D-9: Strictness strategy
- `StrictData` language extension project-wide
- `BangPatterns` on all function arguments that accumulate
- `Data.Map.Strict` and `Data.Set` (already strict) everywhere
- `foldl'` never `foldl`
- Criterion benchmarks on 10/50/200/500-package synthetic fixtures to validate (GRAPH_CONSTRUCTION-NFR-002)

- **Rationale**: Space leaks are the #1 production issue in Haskell graph code. Being strict by default and lazy by exception prevents them. Benchmarks prove it empirically.
- **Alternatives considered**: Lazy by default with strategic strictness → too easy to miss a thunk accumulation point.
- **Trade-off**: Some unnecessary evaluation in cold paths, but graph analysis is batch (not streaming), so this is negligible.

### D-10: Testing architecture
- **Unit tests**: hspec, pure functions on small hand-built graphs
- **Acceptance tests**: hspec, against synthetic fixture cabal projects in `test/fixtures/`
- **Snapshot tests**: hspec-golden for CLI (no-color) and JSON output. `UPDATE_GOLDEN=1 cabal test` to accept. No HTML snapshots (OUTPUT_MODES: too brittle).
- **Property tests**: hspec + QuickCheck. Laws: blast-radius of leaf is empty, blast-radius of root is all others, dep-weight is monotonic, ripple-score ≥ 0, hub-score symmetry.
- **Benchmarks**: criterion, separate benchmark suite, synthetic fixtures of 10/50/200/500 packages.

Fixture repos are generated by a helper that creates valid `.cabal` files with controlled dependency structures (chain, star, diamond, random DAG).

- **Rationale**: Full TDD workflow. Every SC becomes a test. Snapshot tests give confidence in output formatting without brittleness. Criterion proves no regressions.
- **Alternatives considered**: Integration tests via subprocess → slow. Only unit tests → miss rendering bugs.
- **Trade-off**: Large test surface, but the specs define exactly what to test (95 scenarios).

### D-12: Evolution mode — time-series combinator with blob-level caching
Evolution is a cross-cutting combinator analogous to delta, but produces N data points instead of 2:

```haskell
data EvolutionRange = EvolutionRange !Rev !Rev

data EvolutionPoint a = EvolutionPoint
  { epCommit :: !CommitSHA
  , epDate   :: !UTCTime
  , epValue  :: !a
  }

withEvolution :: GitOps IO -> EvolutionRange -> (DepGraph -> a) -> IO [EvolutionPoint a]
```

Key implementation details:
1. **Commit enumeration**: `git log --format="%H %aI" -- "*.cabal" <rev1>..<rev2>` — git does the cabal-file filtering for us via pathspec, returning only commits that touch `.cabal` files.
2. **Stateless strict fold with constant graph memory**: Each commit is processed independently via `foldl'`. For each commit: read cabal files from git → parse → build graph → compute metrics → append `EvolutionPoint` to accumulator → graph and parsed data become garbage. No caching, no state between iterations — just the growing list of lightweight result points. Each iteration is a fresh, independent computation.
3. **Progress**: Emit progress to stderr when > 10 commits. Separate from stdout to avoid corrupting piped output.
4. **Mutual exclusivity**: `--evolution` and `--delta` are mutually exclusive (EVOLUTION_MODE-FR-007). Enforced at CLI parse time via `optparse-applicative` alternatives.
5. **Not applicable to why-depends**: `--evolution` is rejected on `why-depends` (paths aren't a metric, EVOLUTION_MODE-FR-001).

```haskell
-- Pseudocode for the stateless fold
withEvolution gitOps range query = do
  commits <- logCabalCommits gitOps (erFrom range) (erTo range)
  foldlM' (\points (sha, date) -> do
    files <- listFiles gitOps (commitToRev sha)
    pkgs  <- traverse (readAndParse gitOps sha) (filter isCabal files)
    let graph = buildGraph pkgs   -- temporary, GC'd after this iteration
        value = query graph
        point = EvolutionPoint sha date value
    pure $! points `snoc` point
    ) [] commits
```

The `GitOps` service record (D-4) needs one additional operation:
```haskell
data GitOps m = GitOps
  { listFiles       :: !Rev -> m [FilePath]
  , readFile        :: !Rev -> !FilePath -> m ByteString
  , mergeBase       :: !Rev -> !Rev -> m Rev
  , logCabalCommits :: !Rev -> !Rev -> m [(CommitSHA, UTCTime)]  -- filtered log
  }
```

- **Rationale**: Stateless — no caching, no accumulated state beyond the result points. Each commit is a fresh read-parse-query cycle. The strict fold ensures constant graph memory — only one `DepGraph` exists at a time, immediately GC'd after computing the lightweight metrics. Re-parsing unchanged cabal files is negligible cost compared to git subprocess calls. Combinator pattern (matching D-7) keeps evolution orthogonal to individual commands. Addresses EVOLUTION_MODE-FR-001 through FR-008.
- **Alternatives considered**: Blob-level caching → adds state, complexity, marginal benefit. Collecting all graphs then mapping → O(N) graph memory, space leak. Sampling → user said no, evaluate all.
- **Trade-off**: Re-parses unchanged `.cabal` files across commits. Acceptable — parsing is microseconds, git calls dominate.

### D-11: Nix build — hermetic flake following openapi-codegen pattern
- `haskell.nix` with `cabalProject`, GHC 9.12
- `shellFor` devshell: cabal, hlint, fourmolu, ghcid
- `treefmt-nix`: nixfmt, fourmolu, deadnix
- Nix checks: formatting, hlint, test suite
- IOG binary cache for CI speed

- **Rationale**: Reproducible builds, hermetic CI. Pattern proven in `openapi-codegen`.
- **Alternatives considered**: Plain cabal without nix → works but not hermetic, CI divergence risk.
- **Trade-off**: Nix learning curve, longer initial setup, but pays off immediately in CI reliability.

## Risks and Trade-offs

| Risk | Likelihood | Impact | Mitigation |
|------|-----------|--------|------------|
| `git show` per-file is slow on 500+ packages | M | M | Batch: single `git ls-tree`, parallel `git show` calls via `shelly` async |
| `ignoreConditions` over-approximates deps (includes flag-gated deps) | L | L | Documented as conservative; false edges don't break analysis, just inflate scores slightly |
| `Data.Graph` vertex representation requires Int mapping | L | L | Encapsulate in `DepGraph` newtype; mapping is internal detail |
| HTML templates via `neat-interpolation` may be hard to maintain | M | L | Keep HTML simple; CSS-only interactivity where possible; no HTML snapshot tests |
| All-paths enumeration blows up on dense graphs | M | H | Path limit of 100 with truncation notice (WHY_DEPENDS-EDGE-003) |
| `haskell.nix` compilation times for contributors | M | M | IOG binary cache; document `cachix use` in README |
| Criterion benchmarks are slow in CI | L | L | Separate benchmark suite, run only on demand or nightly |
| Evolution mode slow on long commit ranges | M | M | Cabal-only commit filtering, progress indicator; each commit is independent so parallelism is possible later |
| Evolution memory usage on large ranges | L | L | Stateless strict fold (D-12) — constant graph memory, only lightweight result points accumulate |
