# Why Depends

> Finding and displaying all dependency paths between two packages as a tree structure.

## ADDED Requirements

### Requirement: Find all dependency paths between two packages
**WHY_DEPENDS-FR-001** · The system SHALL find all distinct paths in the dependency graph from package A to package B, where A depends (transitively) on B. If A does not depend on B, the system SHALL report that no dependency relationship exists.

#### Scenario: Single direct dependency path
**WHY_DEPENDS-SC-001**
WHEN `api-server` directly depends on `core-types`
THEN `why-depends api-server core-types` shows the single path: `api-server → core-types`

#### Scenario: Multiple transitive paths
**WHY_DEPENDS-SC-002**
WHEN `app` → `api-server` → `core-types` AND `app` → `worker` → `core-types`
THEN `why-depends app core-types` shows both paths

#### Scenario: No dependency relationship
**WHY_DEPENDS-SC-003**
WHEN `foo` does not transitively depend on `bar`
THEN `why-depends foo bar` reports no dependency relationship exists

---

### Requirement: Display paths as a collapsible tree
**WHY_DEPENDS-FR-002** · The system SHALL display dependency paths as a tree structure that collapses common prefixes, so that shared sub-paths are shown once with branches diverging at the point of difference.

#### Scenario: Common prefix collapsed
**WHY_DEPENDS-SC-004**
WHEN paths are `app → api → middleware → core` and `app → api → auth → core`
THEN the tree shows `app → api` once, branching to `middleware → core` and `auth → core`

---

### Requirement: Delta mode highlights new paths
**WHY_DEPENDS-FR-003** · When `--delta` is active, the system SHALL annotate each path as NEW (not present in the base rev), REMOVED (present in base but not in head), or UNCHANGED.

#### Scenario: New dependency path highlighted
**WHY_DEPENDS-SC-005**
WHEN a new edge `api-server → logging` is added between base and head revs
THEN `why-depends app logging --delta` marks the path through `api-server → logging` as NEW

---

## Edge Cases

### Requirement: Self-dependency query
**WHY_DEPENDS-EDGE-001** · The system SHALL report a trivial result when A and B are the same package.

#### Scenario: Package queried against itself
**WHY_DEPENDS-SC-006**
WHEN the user runs `why-depends foo foo`
THEN the system reports the trivial identity (no intermediate path)

### Requirement: Unknown package in query
**WHY_DEPENDS-EDGE-002** · The system SHALL report an error if either package A or B does not exist in the graph.

#### Scenario: Source package unknown
**WHY_DEPENDS-SC-007**
WHEN the user runs `why-depends nonexistent core-types`
THEN the system exits with an error naming the unknown package

### Requirement: Path explosion guard
**WHY_DEPENDS-EDGE-003** · The system SHALL limit path enumeration to prevent combinatorial explosion on dense graphs, reporting the count of truncated paths when the limit is reached.

#### Scenario: Too many paths truncated with notice
**WHY_DEPENDS-SC-008**
WHEN there are more than 100 distinct paths between A and B
THEN the system displays the first 100 paths and reports "N additional paths truncated"

---

## Code Index

| Code | Name | Type |
|------|------|------|
| WHY_DEPENDS-FR-001 | Find all dependency paths between two packages | Functional |
| WHY_DEPENDS-FR-002 | Display paths as a collapsible tree | Functional |
| WHY_DEPENDS-FR-003 | Delta mode highlights new paths | Functional |
| WHY_DEPENDS-SC-001 | Single direct dependency path | Scenario |
| WHY_DEPENDS-SC-002 | Multiple transitive paths | Scenario |
| WHY_DEPENDS-SC-003 | No dependency relationship | Scenario |
| WHY_DEPENDS-SC-004 | Common prefix collapsed | Scenario |
| WHY_DEPENDS-SC-005 | New dependency path highlighted | Scenario |
| WHY_DEPENDS-SC-006 | Package queried against itself | Scenario |
| WHY_DEPENDS-SC-007 | Source package unknown | Scenario |
| WHY_DEPENDS-SC-008 | Too many paths truncated with notice | Scenario |
| WHY_DEPENDS-EDGE-001 | Self-dependency query | Edge Case |
| WHY_DEPENDS-EDGE-002 | Unknown package in query | Edge Case |
| WHY_DEPENDS-EDGE-003 | Path explosion guard | Edge Case |
