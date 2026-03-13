# Research: cabal-dep-graph

## Unknowns

### U-1: Can Cabal-syntax parse from ByteString (no filesystem)?
- **Why it matters**: We ingest via `git show`, so we get raw bytes, not file paths
- **Investigation**: Check `Cabal-syntax` Hackage docs for parsing API

### U-2: How to extract per-component dependencies and module counts?
- **Why it matters**: Core data model — we need deps for the graph and module counts for weight
- **Investigation**: Explore `GenericPackageDescription` type and its component accessors

### U-3: Git plumbing for listing/reading files at arbitrary revisions
- **Why it matters**: Zero-FS ingest requires git-only file discovery and reading
- **Investigation**: Test `git ls-tree` and `git show` behavior

### U-4: Git date-based revision syntax
- **Why it matters**: `--delta` flag needs to resolve date expressions to commits
- **Investigation**: Test `@{date}` syntax vs `git rev-list --since`

### U-5: Graph library choice
- **Why it matters**: Need transitive closure, reverse graph, all-paths, longest path, fan-in/fan-out
- **Investigation**: Compare `Data.Graph` (containers) vs `algebraic-graphs`

### U-6: Snapshot testing library for hspec
- **Why it matters**: Good DX for snapshot tests is a hard requirement
- **Investigation**: Evaluate `hspec-golden` and alternatives

### U-7: Git interface library
- **Why it matters**: Need safe, non-shell process invocation for all git commands
- **Investigation**: Confirm `shelly` `proc` suitability

## Findings

### U-1: Cabal-syntax parses from ByteString ✅
- **Answer**: `parseGenericPackageDescription :: ByteString -> ParseResult GenericPackageDescription` in `Distribution.PackageDescription.Parsec`
- **Evidence**: Hackage docs for `Cabal-syntax-3.16.1.0`. Also `parseGenericPackageDescriptionMaybe` returns `Maybe` for simpler error handling.
- **Implication**: Direct pipeline from `git show` output → ByteString → parsed description. No temp files needed.

### U-2: Per-component deps and module counts ✅
- **Answer**: `GenericPackageDescription` provides conditional trees per component type:
  - `condLibrary :: Maybe (CondTree ConfVar [Dependency] Library)`
  - `condSubLibraries`, `condExecutables`, `condTestSuites`, `condBenchmarks` — same pattern
  - Dependencies: `condTreeConstraints` gives unconditional deps; `ignoreConditions` flattens all branches
  - Modules: `exposedModules` on `Library`, `otherModules` via `buildInfo` on all component types
  - `explicitLibModules :: Library -> [ModuleName]` is a convenience for exposed + other
- **Evidence**: Hackage docs for `Distribution.Types.GenericPackageDescription`, `Distribution.Types.CondTree`, `Distribution.Types.Library`, `Distribution.Types.BuildInfo`
- **Implication**: We can extract everything we need from the parsed `GenericPackageDescription`. For weight, sum `exposedModules` + `otherModules` across all components. Decision: use `ignoreConditions` to flatten conditional deps (conservative — includes all possible deps regardless of flags).

### U-3: Git plumbing for arbitrary revisions ✅
- **Answer**:
  - **Discovery**: `git ls-tree -r --name-only <rev>` lists all files at a rev. Glob patterns don't work in pathspec — filter for `.cabal` suffix in Haskell after receiving the full list.
  - **Reading**: `git show <rev>:<path>` outputs raw file bytes to stdout. Exit code 0 on success, fatal error if path doesn't exist.
  - **Fork point**: `git merge-base main HEAD` returns the common ancestor SHA.
- **Evidence**: Tested against live git repo. `git ls-tree` confirmed to list recursively with `-r`. `git show` confirmed to output raw bytes with no metadata.
- **Implication**: Ingest pipeline is: `proc "git" ["ls-tree", "-r", "--name-only", rev]` → filter `.cabal` in Haskell → for each, `proc "git" ["show", rev <> ":" <> path]` → parse ByteString. Clean and simple.

### U-4: Git date-based revision syntax ⚠️
- **Answer**: `@{date}` syntax uses **reflog**, not commit history — only works for recent dates within the reflog window (typically weeks). **Not suitable for historical queries.**
  - For reliable date resolution: `git rev-list --max-count=1 --before="<date>" <ref>` finds the last commit before a date.
  - `--since` is inclusive, `--until`/`--before` is exclusive.
- **Evidence**: Testing showed `warning: log for 'HEAD' only goes back to ...` when using dates outside reflog range.
- **Implication**: If we support date syntax in `--delta`, we must resolve dates to SHAs ourselves via `git rev-list`, not rely on `@{date}`. Design decision: accept raw git revspecs and let git resolve them; for date convenience, document `git rev-list` usage or add a `--since` helper flag. Simplest: just accept revs, don't invent date syntax — users can compose with git themselves.

### U-5: Graph library — `Data.Graph` from containers ✅
- **Answer**: `Data.Graph` (from `containers`, already a dependency of virtually everything) provides:
  - `graphFromEdges` — build from edge list
  - `transposeG` — reverse graph (needed for blast-radius: reverse edges then reachable)
  - `reachable` — transitive closure from a node (gives blast-radius and dep-weight)
  - `topSort` — topological ordering
  - `scc` / `stronglyConnComp` — cycle detection (not needed since cabal enforces DAG, but useful for validation)
  - Missing: no built-in all-paths or longest-path, but these are straightforward DFS/BFS on an adjacency list
- **Evidence**: `containers` Hackage docs, `Data.Graph` module. Well-tested, zero extra dependencies.
- **Implication**: `Data.Graph` from `containers` is sufficient. No need for `algebraic-graphs` — it's more expressive than we need and adds a dependency. We'll implement all-paths (DFS with path accumulation) and longest-path (DAG critical path via topological sort + DP) ourselves — both are small, well-understood algorithms on a DAG.

### U-6: Snapshot testing — hspec-golden ✅
- **Answer**: `hspec-golden` provides:
  - `defaultGolden :: String -> Text -> Golden Text` — one-liner to create a golden test
  - Golden files stored in `test/golden/` by default (configurable)
  - First run: creates the golden file automatically
  - Subsequent runs: compares output to golden file, fails with diff on mismatch
  - Update accepted snapshots: `UPDATE_GOLDEN=1 cabal test` (env var) or delete the golden file and re-run
- **Evidence**: Hackage docs for `hspec-golden`
- **Implication**: Good DX — adding a snapshot test is literally `it "blast-radius output" $ defaultGolden "blast-radius-basic" actualOutput`. Update via env var. We'll use `--no-color` output for CLI snapshots to avoid ANSI escape codes in golden files. JSON snapshots are naturally deterministic.

### U-7: Shelly with proc ✅
- **Answer**: `shelly` provides `proc` which runs commands directly (no shell interpretation) — safe from injection, predictable argument handling. `run` is the main function: `run "git" ["ls-tree", "-r", "--name-only", rev]` returns `Text`. `run_` for discarding output. `errExit False` to handle non-zero exits manually.
- **Evidence**: Hackage docs for `Shelly`
- **Implication**: All git interaction goes through `shelly` `proc`/`run`. No `System.Process`, no `shell`. Fits naturally — we get `Text` back, convert to `ByteString` for Cabal-syntax parsing.

## Summary

| Unknown | Status | Implication |
|---------|--------|-------------|
| U-1: Cabal-syntax ByteString parsing | Resolved | `parseGenericPackageDescription` takes ByteString directly |
| U-2: Per-component deps & modules | Resolved | `CondTree` accessors + `ignoreConditions` for conservative dep flattening |
| U-3: Git plumbing for rev-based access | Resolved | `git ls-tree` + `git show`, filter in Haskell |
| U-4: Git date syntax | Resolved | `@{date}` unreliable; accept raw revspecs, let users compose with git |
| U-5: Graph library | Resolved | `Data.Graph` from `containers` — sufficient, zero extra deps |
| U-6: Snapshot testing | Resolved | `hspec-golden` — good DX, env var to update, one-liner per test |
| U-7: Git interface | Resolved | `shelly` with `proc`/`run` — safe, no shell, returns Text |
