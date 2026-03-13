# Delta Mode

> Cross-cutting `--delta[=<rev-range>]` flag that compares graph state across git revisions.

## ADDED Requirements

### Requirement: Delta flag available on all commands
**DELTA_MODE-FR-001** · The system SHALL accept a `--delta` flag on every command. When present, the system SHALL build two graphs (base and head revisions) and compute the difference.

#### Scenario: Delta flag accepted on blast-radius
**DELTA_MODE-SC-001**
WHEN the user runs `blast-radius core-types --delta`
THEN the system builds graphs at both base and head revs and shows the difference

#### Scenario: Delta flag accepted on ripple-report
**DELTA_MODE-SC-002**
WHEN the user runs `ripple-report --delta`
THEN the system produces a comparative report between base and head revs

---

### Requirement: Default delta range is PR diff with auto-detected base branch
**DELTA_MODE-FR-002** · When `--delta` is specified without a rev range, the system SHALL auto-detect the base branch by trying `main` then `master`, and default to `merge-base(<detected>, HEAD)..HEAD`. If neither `main` nor `master` exists, the system SHALL exit with an error suggesting explicit rev syntax.

#### Scenario: Default delta uses merge-base against main
**DELTA_MODE-SC-003**
WHEN the user runs `ripple-report --delta` on a feature branch and `main` branch exists
THEN base rev is resolved via `git merge-base main HEAD` and head rev is `HEAD`

#### Scenario: Fallback to master when main doesn't exist
**DELTA_MODE-SC-013**
WHEN the user runs `ripple-report --delta` and `main` does not exist but `master` does
THEN base rev is resolved via `git merge-base master HEAD`

#### Scenario: Error when neither main nor master exists
**DELTA_MODE-SC-014**
WHEN the user runs `ripple-report --delta` and neither `main` nor `master` exists
THEN the system exits with an error suggesting `--delta=<base>..<head>` syntax

---

### Requirement: Explicit base rev
**DELTA_MODE-FR-003** · When `--delta=<rev>` is specified with a single rev, the system SHALL use `<rev>` as the base and `HEAD` as the head.

#### Scenario: Explicit base with HEAD
**DELTA_MODE-SC-004**
WHEN the user runs `ripple-report --delta=v1.0`
THEN base is `v1.0` and head is `HEAD`

---

### Requirement: Explicit rev range
**DELTA_MODE-FR-004** · When `--delta=<rev1>..<rev2>` is specified, the system SHALL use `<rev1>` as base and `<rev2>` as head.

#### Scenario: Full range specified
**DELTA_MODE-SC-005**
WHEN the user runs `ripple-report --delta=v1.0..v2.0`
THEN base is `v1.0` and head is `v2.0`

#### Scenario: Date-resolved revs via git syntax
**DELTA_MODE-SC-006**
WHEN the user runs `ripple-report --delta=main~30..main`
THEN the system resolves both revspecs through git and compares those revisions

---

### Requirement: Delta output annotations
**DELTA_MODE-FR-005** · In delta mode, each item in the output SHALL be annotated as NEW (present only in head), REMOVED (present only in base), CHANGED (present in both but values differ), or UNCHANGED.

#### Scenario: New package annotated
**DELTA_MODE-SC-007**
WHEN a package `new-service` exists at head but not at base
THEN it appears annotated as NEW in the delta output

#### Scenario: Removed package annotated
**DELTA_MODE-SC-008**
WHEN a package `deprecated-lib` exists at base but not at head
THEN it appears annotated as REMOVED in the delta output

#### Scenario: Changed score annotated
**DELTA_MODE-SC-009**
WHEN `core-types` has ripple-score 200 at base and 250 at head
THEN it appears annotated as CHANGED with +50 delta

---

## Edge Cases

### Requirement: Invalid rev produces clear error
**DELTA_MODE-EDGE-001** · The system SHALL report a clear error when a rev in the delta range cannot be resolved by git.

#### Scenario: Bad rev error
**DELTA_MODE-SC-010**
WHEN the user runs `ripple-report --delta=nonexistent-tag`
THEN the system reports that `nonexistent-tag` could not be resolved

### Requirement: Identical revs produce no-change report
**DELTA_MODE-EDGE-002** · The system SHALL handle the case where base and head resolve to the same commit by reporting zero changes.

#### Scenario: Same rev shows no changes
**DELTA_MODE-SC-011**
WHEN base and head resolve to the same commit SHA
THEN the delta output shows all items as UNCHANGED

### Requirement: Merge-base resolution when on main
**DELTA_MODE-EDGE-003** · When `--delta` is used on the main branch itself (HEAD is on main), `merge-base(main, HEAD)` equals HEAD. The system SHALL handle this gracefully.

#### Scenario: Delta on main branch
**DELTA_MODE-SC-012**
WHEN `--delta` is invoked and HEAD is on main
THEN the system resolves merge-base as HEAD and reports zero changes

---

## Clarifications

### Requirement: Auto-detect base branch
**DELTA_MODE-QA-001** · The default base branch for `--delta` is auto-detected: try `main`, fall back to `master`, error if neither exists. No `--base-branch` flag needed — covers 95% of repos, and explicit rev syntax handles the rest.

### Requirement: Lint thresholds via CLI only
**DELTA_MODE-QA-002** · Lint thresholds are configured exclusively via CLI flags (e.g., `--max-ripple-score`, `--max-increase`). No config file support. CI scripts store thresholds in their own configuration.

---

## Code Index

| Code | Name | Type |
|------|------|------|
| DELTA_MODE-FR-001 | Delta flag available on all commands | Functional |
| DELTA_MODE-FR-002 | Default delta range is PR diff | Functional |
| DELTA_MODE-FR-003 | Explicit base rev | Functional |
| DELTA_MODE-FR-004 | Explicit rev range | Functional |
| DELTA_MODE-FR-005 | Delta output annotations | Functional |
| DELTA_MODE-SC-001 | Delta flag accepted on blast-radius | Scenario |
| DELTA_MODE-SC-002 | Delta flag accepted on ripple-report | Scenario |
| DELTA_MODE-SC-003 | Default delta uses merge-base | Scenario |
| DELTA_MODE-SC-004 | Explicit base with HEAD | Scenario |
| DELTA_MODE-SC-005 | Full range specified | Scenario |
| DELTA_MODE-SC-006 | Date-resolved revs via git syntax | Scenario |
| DELTA_MODE-SC-007 | New package annotated | Scenario |
| DELTA_MODE-SC-008 | Removed package annotated | Scenario |
| DELTA_MODE-SC-009 | Changed score annotated | Scenario |
| DELTA_MODE-SC-010 | Bad rev error | Scenario |
| DELTA_MODE-SC-011 | Same rev shows no changes | Scenario |
| DELTA_MODE-SC-012 | Delta on main branch | Scenario |
| DELTA_MODE-EDGE-001 | Invalid rev produces clear error | Edge Case |
| DELTA_MODE-EDGE-002 | Identical revs produce no-change report | Edge Case |
| DELTA_MODE-SC-013 | Fallback to master when main doesn't exist | Scenario |
| DELTA_MODE-SC-014 | Error when neither main nor master exists | Scenario |
| DELTA_MODE-EDGE-003 | Merge-base resolution when on main | Edge Case |
| DELTA_MODE-QA-001 | Auto-detect base branch | Clarification |
| DELTA_MODE-QA-002 | Lint thresholds via CLI only | Clarification |
