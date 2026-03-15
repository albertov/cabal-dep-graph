## Why

Repositories often contain duplicate package names in example or fixture directories. Today, graph construction always scans every tracked `.cabal` file and fails hard on any duplicate package name, which blocks normal analysis commands in real monorepos. We need a first-class way to scope discovery without weakening duplicate detection within the selected scope.

## What Changes

- Add CLI discovery-scope controls so users can include or exclude `.cabal` paths before graph construction.
- Define deterministic include/exclude evaluation rules and apply them consistently across normal, delta, and evolution modes.
- Preserve current duplicate-package failure behavior after filtering (duplicates still error if both files remain in scope).
- Centralize discovery filtering logic to avoid drift between App, Build, and Runner pipelines.
- Update command help and JSON/HTML/terminal behavior expectations where scoped discovery changes visible outputs.

## Capabilities

### New Capabilities
- `discovery-scope-filters`: User-configurable path scoping for `.cabal` discovery using include/exclude filters with consistent semantics across command modes.

### Modified Capabilities
- `graph-construction`: Discovery requirements change from unconditional all-files scan to all matching files within optional user-defined scope, while retaining duplicate detection guarantees in-scope.

## Impact

- Affected code: `src/CabalDepGraph/Cli.hs`, `src/CabalDepGraph/Git.hs`, `src/CabalDepGraph/App.hs`, `src/CabalDepGraph/Build.hs`, `src/CabalDepGraph/Runner.hs`, and graph-construction related tests.
- User-facing API: new CLI flags and help text for discovery scoping.
- Behavior contract: duplicate package names remain an error, but scope now determines which files participate.
- OpenSpec: new capability spec and updated graph-construction requirements.
