## Context

Current graph construction assumes all tracked `.cabal` files participate in one global package namespace. In monorepos, example or fixture trees often reuse package names, which currently causes `DuplicatePackage` hard failures even when those paths are irrelevant to day-to-day analysis. The current discovery/build pipeline is duplicated across `Build`, `App`, and `Runner`, and `.cabal` filtering exists in both `Git.listFiles` and caller-side code. This increases the risk of behavior drift when introducing scoped discovery.

The change must preserve existing defaults, preserve in-scope duplicate detection, and keep discovery efficiency guarantees (single `ls-tree` per revision, in-process filtering).

## Goals / Non-Goals

**Goals:**
- Add explicit user-controlled discovery scope filters for `.cabal` files.
- Define deterministic include/exclude evaluation semantics.
- Apply identical scope behavior in normal, delta, and evolution modes.
- Preserve duplicate-package hard errors for in-scope collisions.
- Centralize discovery scope filtering so runtime paths share one policy implementation.

**Non-Goals:**
- Re-architect graph identity from `PackageName` to path-qualified IDs.
- Add automatic repository heuristics (for example, silently skipping `examples/`).
- Change query algorithms or output schemas beyond what discovery scope requires.

## Decisions

### 1) Add explicit CLI flags for scope control
- Decision: introduce repeatable include/exclude flags for path filtering.
- Rationale: explicit CLI control is predictable, scriptable, and minimally invasive to existing workflows.
- Alternatives considered:
  - Implicitly ignore known folders (`examples`, `test`) -> rejected as surprising and repo-dependent.
  - Config-file-only approach -> deferred; useful later but not sufficient as immediate CLI ergonomics baseline.

### 2) Define filtering as a pure policy applied after `.cabal` extension filtering
- Decision: discovery policy takes candidate `.cabal` paths and returns eligible paths via deterministic include/exclude evaluation.
- Rationale: keeps behavior testable and reusable across Build/App/Runner entrypoints.
- Alternatives considered:
  - Embed filtering logic independently in each pipeline -> rejected due duplication/drift risk.
  - Push all filtering into git command invocation -> rejected to keep cross-platform behavior and preserve current single `ls-tree` + in-process design.

### 3) Preserve duplicate detection semantics within selected scope
- Decision: `DuplicatePackage` remains a hard error only when both colliding manifests are in-scope.
- Rationale: keeps correctness guarantees intact while enabling practical monorepo use.
- Alternatives considered:
  - First-wins/last-wins duplicate resolution -> rejected as nondeterministic and correctness-hostile.
  - Path-qualified package identity -> rejected for this change due high blast radius.

### 4) Keep default behavior backward-compatible
- Decision: when no scope flags are provided, behavior remains equivalent to current full discovery.
- Rationale: no migration burden for existing scripts and users.

## Risks / Trade-offs

- [Filter semantics confusion] -> Mitigation: document precedence clearly in help text and spec scenarios, and add explicit tests for overlap cases.
- [Behavior drift across modes] -> Mitigation: centralize filtering in one shared function and test normal/delta/evolution parity.
- [Pipeline duplication still causes regressions] -> Mitigation: route all runtime graph builds through a common discovery+filter helper or shared module boundary.
- [Silent empty-scope failures are hard to diagnose] -> Mitigation: introduce explicit no-eligible-cabal-files error with actionable message.
- [Spec mismatch with previous FR-001 wording] -> Mitigation: update graph-construction delta spec in this change to reflect scoped discovery contract.

## Migration Plan

1. Add CLI option model and parsing for include/exclude scope flags with help text updates.
2. Introduce shared discovery filtering policy and wire it into normal, delta, and evolution build paths.
3. Keep duplicate detection unchanged at graph layer; ensure pre-filtered input set is the only behavioral shift.
4. Add/adjust tests for:
   - default no-filter parity,
   - include/exclude precedence,
   - delta/evolution consistency,
   - in-scope duplicate rejection and out-of-scope duplicate tolerance,
   - empty-scope error behavior.
5. Run full quality gates and update OpenSpec tasks to track implementation order.

## Open Questions

- Exact flag names and forms (`--include-glob` vs `--include-path`, `--exclude-glob` vs `--exclude-path`).
- Pattern engine semantics (glob syntax, path normalization, case sensitivity).
- Include/exclude precedence rule finalization (include-first-then-exclude versus other ordering).
- Whether to add repository config support in a follow-up change after CLI support lands.
