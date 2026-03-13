# Blast Radius

> Computing the transitive closure of reverse dependencies — all packages that would rebuild when a given package changes.

## ADDED Requirements

### Requirement: Compute blast radius for a package
**BLAST_RADIUS-FR-001** · The system SHALL compute the blast radius of a given package as the set of all packages that transitively depend on it (reverse-transitive closure). The queried package itself SHALL NOT be included in its own blast radius.

#### Scenario: Direct dependents included
**BLAST_RADIUS-SC-001**
WHEN package `core-types` is depended on by `api-server` and `worker`
THEN `blast-radius core-types` includes `api-server` and `worker`

#### Scenario: Transitive dependents included
**BLAST_RADIUS-SC-002**
WHEN `core-types` → `api-server` → `integration-tests` (dependency chain)
THEN `blast-radius core-types` includes both `api-server` and `integration-tests`

#### Scenario: Queried package not in own blast radius
**BLAST_RADIUS-SC-003**
WHEN computing `blast-radius core-types`
THEN `core-types` does not appear in the result set

---

### Requirement: Display blast radius with package count and list
**BLAST_RADIUS-FR-002** · The system SHALL display the blast radius as a count of affected packages followed by the list of package names.

#### Scenario: Blast radius displayed with count
**BLAST_RADIUS-SC-004**
WHEN `blast-radius core-types` affects 5 packages
THEN the output shows the count (5) and lists all 5 package names

---

## Edge Cases

### Requirement: Blast radius of a leaf package
**BLAST_RADIUS-EDGE-001** · The system SHALL return an empty blast radius for a package that no other package depends on.

#### Scenario: Leaf package has empty blast radius
**BLAST_RADIUS-SC-005**
WHEN package `end-to-end-tests` has no reverse dependents
THEN `blast-radius end-to-end-tests` returns an empty set with count 0

### Requirement: Blast radius of a root package
**BLAST_RADIUS-EDGE-002** · The system SHALL return all other packages when computing the blast radius of a package that everything transitively depends on.

#### Scenario: Root package blast radius is everything
**BLAST_RADIUS-SC-006**
WHEN every package in the repo transitively depends on `base-types`
THEN `blast-radius base-types` includes every other package

### Requirement: Unknown package name
**BLAST_RADIUS-EDGE-003** · The system SHALL report an error when the queried package name does not exist in the graph.

#### Scenario: Non-existent package produces error
**BLAST_RADIUS-SC-007**
WHEN the user runs `blast-radius nonexistent-pkg`
THEN the system exits with an error naming the unknown package and suggesting similar names if any exist

---

## Code Index

| Code | Name | Type |
|------|------|------|
| BLAST_RADIUS-FR-001 | Compute blast radius for a package | Functional |
| BLAST_RADIUS-FR-002 | Display blast radius with package count and list | Functional |
| BLAST_RADIUS-SC-001 | Direct dependents included | Scenario |
| BLAST_RADIUS-SC-002 | Transitive dependents included | Scenario |
| BLAST_RADIUS-SC-003 | Queried package not in own blast radius | Scenario |
| BLAST_RADIUS-SC-004 | Blast radius displayed with count | Scenario |
| BLAST_RADIUS-SC-005 | Leaf package has empty blast radius | Scenario |
| BLAST_RADIUS-SC-006 | Root package blast radius is everything | Scenario |
| BLAST_RADIUS-SC-007 | Non-existent package produces error | Scenario |
| BLAST_RADIUS-EDGE-001 | Blast radius of a leaf package | Edge Case |
| BLAST_RADIUS-EDGE-002 | Blast radius of a root package | Edge Case |
| BLAST_RADIUS-EDGE-003 | Unknown package name | Edge Case |
