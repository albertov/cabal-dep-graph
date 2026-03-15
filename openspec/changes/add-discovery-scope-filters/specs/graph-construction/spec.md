# Graph Construction

> Building a dependency graph from tracked cabal manifests.

## MODIFIED Requirements

### Requirement: Discover cabal files via git
**GRAPH_CONSTRUCTION-FR-001** · The system SHALL discover tracked `.cabal` files at a revision using `git ls-tree -r --name-only <rev>`, then apply Haskell-side `.cabal` extension filtering and optional user-provided discovery scope filters before parsing and graph construction.

#### Scenario: HEAD discovery with default scope
**GRAPH_CONSTRUCTION-SC-001**
WHEN no revision flag and no scope filters are provided
THEN discovery uses `HEAD` and includes all tracked `.cabal` files

#### Scenario: Scope filter is applied after extension filtering
**GRAPH_CONSTRUCTION-SC-003**
WHEN discovery returns tracked files containing both `.cabal` and non-cabal paths
THEN non-cabal paths are excluded first and scope filters are applied only to the remaining `.cabal` paths

#### Scenario: Discovery remains single ls-tree call per revision
**GRAPH_CONSTRUCTION-SC-015**
WHEN discovering files for a revision with or without scope filters
THEN discovery uses one `ls-tree` invocation and does filtering in-process

---

### Requirement: Detect duplicate package names in-scope
**GRAPH_CONSTRUCTION-EDGE-003** · The system SHALL report an error if two in-scope `.cabal` files declare the same package name, including both file paths in the error.

#### Scenario: Duplicate package names in-scope are rejected
**GRAPH_CONSTRUCTION-SC-018**
WHEN two in-scope `.cabal` files declare package `foo`
THEN graph construction fails with a duplicate-package error naming both files

#### Scenario: Out-of-scope duplicates do not block construction
**GRAPH_CONSTRUCTION-SC-019**
WHEN one duplicate package file is excluded by discovery scope filters
THEN graph construction proceeds using only the remaining in-scope package definition

---

## Code Index

| Code | Name | Type |
|------|------|------|
| GRAPH_CONSTRUCTION-FR-001 | Discover cabal files via git | Functional |
| GRAPH_CONSTRUCTION-SC-001 | HEAD discovery with default scope | Scenario |
| GRAPH_CONSTRUCTION-SC-003 | Scope filter is applied after extension filtering | Scenario |
| GRAPH_CONSTRUCTION-SC-015 | Discovery remains single ls-tree call per revision | Scenario |
| GRAPH_CONSTRUCTION-EDGE-003 | Detect duplicate package names in-scope | Edge Case |
| GRAPH_CONSTRUCTION-SC-018 | Duplicate package names in-scope are rejected | Scenario |
| GRAPH_CONSTRUCTION-SC-019 | Out-of-scope duplicates do not block construction | Scenario |
