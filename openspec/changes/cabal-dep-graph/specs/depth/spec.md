# Depth

> Computing the longest dependency chain (critical path) in the graph.

## ADDED Requirements

### Requirement: Compute graph depth (critical path length)
**DEPTH-FR-001** · The system SHALL compute the depth of the dependency graph as the length of the longest directed path (number of edges). The critical path itself (sequence of package names) SHALL be reported.

#### Scenario: Linear chain depth
**DEPTH-SC-001**
WHEN the longest chain is `app → api → middleware → core`
THEN `depth` reports depth 3 and displays the path

#### Scenario: Multiple paths, longest wins
**DEPTH-SC-002**
WHEN the longest path is `a → b → c → d` (depth 3) and another is `a → d` (depth 1)
THEN `depth` reports depth 3

---

### Requirement: Compute per-package depth
**DEPTH-FR-002** · When given a package name, the system SHALL compute the depth of that package's dependency sub-graph (longest path from that package to any leaf).

#### Scenario: Per-package depth
**DEPTH-SC-003**
WHEN `api-server` has longest chain `api-server → middleware → core` (depth 2)
THEN `depth api-server` reports depth 2

---

## Edge Cases

### Requirement: Single-package graph
**DEPTH-EDGE-001** · The system SHALL report depth 0 for a graph with a single package or for a package with no dependencies.

#### Scenario: Single node has depth zero
**DEPTH-SC-004**
WHEN the graph contains only one package
THEN `depth` reports depth 0

### Requirement: Multiple critical paths of equal length
**DEPTH-EDGE-002** · When multiple paths share the maximum length, the system SHALL report one of them (deterministic, e.g., lexicographic first).

#### Scenario: Tie-breaking among equal paths
**DEPTH-SC-005**
WHEN `a → b → c` and `a → d → e` are both depth 2 and no longer path exists
THEN `depth` reports depth 2 and shows one path deterministically

---

## Code Index

| Code | Name | Type |
|------|------|------|
| DEPTH-FR-001 | Compute graph depth (critical path length) | Functional |
| DEPTH-FR-002 | Compute per-package depth | Functional |
| DEPTH-SC-001 | Linear chain depth | Scenario |
| DEPTH-SC-002 | Multiple paths, longest wins | Scenario |
| DEPTH-SC-003 | Per-package depth | Scenario |
| DEPTH-SC-004 | Single node has depth zero | Scenario |
| DEPTH-SC-005 | Tie-breaking among equal paths | Scenario |
| DEPTH-EDGE-001 | Single-package graph | Edge Case |
| DEPTH-EDGE-002 | Multiple critical paths of equal length | Edge Case |
