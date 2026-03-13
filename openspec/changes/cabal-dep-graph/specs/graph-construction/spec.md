# Graph Construction

> Discovering, parsing, and building the internal package dependency graph from cabal files via git.

## ADDED Requirements

### Requirement: Discover cabal files via git
**GRAPH_CONSTRUCTION-FR-001** · The system SHALL discover all `.cabal` files by running `git ls-tree -r --name-only <rev>` and filtering results for paths ending in `.cabal` in Haskell. The system SHALL NOT access the filesystem for file discovery.

#### Scenario: Discover cabal files at HEAD
**GRAPH_CONSTRUCTION-SC-001**
WHEN the user runs any command without specifying a rev
THEN the system discovers `.cabal` files at `HEAD` via `git ls-tree`

#### Scenario: Discover cabal files at a specific rev
**GRAPH_CONSTRUCTION-SC-002**
WHEN the user specifies a rev (tag, branch, SHA)
THEN the system discovers `.cabal` files at that rev via `git ls-tree`

#### Scenario: Non-cabal files are excluded
**GRAPH_CONSTRUCTION-SC-003**
WHEN `git ls-tree` returns files including `.cabal`, `.hs`, `.nix`, and other extensions
THEN only paths ending in `.cabal` are retained

---

### Requirement: Read cabal file contents via git show
**GRAPH_CONSTRUCTION-FR-002** · The system SHALL read each discovered `.cabal` file's contents by running `git show <rev>:<path>` and SHALL NOT read from the filesystem. All git interaction SHALL use `shelly` with `proc` (never `shell` or `System.Process`).

#### Scenario: Read cabal file at HEAD
**GRAPH_CONSTRUCTION-SC-004**
WHEN a `.cabal` file is discovered at HEAD
THEN its contents are retrieved via `git show HEAD:<path>` as raw bytes

#### Scenario: Read cabal file at arbitrary rev
**GRAPH_CONSTRUCTION-SC-005**
WHEN a `.cabal` file is discovered at rev `abc123`
THEN its contents are retrieved via `git show abc123:<path>`

---

### Requirement: Parse cabal files into package descriptions
**GRAPH_CONSTRUCTION-FR-003** · The system SHALL parse each `.cabal` file's ByteString contents using `parseGenericPackageDescription` from `Cabal-syntax`. Parse failures SHALL be reported with the file path and error details, not silently ignored.

#### Scenario: Valid cabal file parsed successfully
**GRAPH_CONSTRUCTION-SC-006**
WHEN a well-formed `.cabal` file is read
THEN it is parsed into a `GenericPackageDescription`

#### Scenario: Malformed cabal file produces error
**GRAPH_CONSTRUCTION-SC-007**
WHEN a `.cabal` file contains syntax errors
THEN the system reports the file path and parse error and continues processing remaining files

---

### Requirement: Extract per-component dependencies
**GRAPH_CONSTRUCTION-FR-004** · The system SHALL extract dependency declarations from all component types: library, sub-libraries, executables, test-suites, and benchmarks. Conditional dependencies (under `if` flags) SHALL be included conservatively using `ignoreConditions` (all possible deps regardless of flag settings).

#### Scenario: Library dependencies extracted
**GRAPH_CONSTRUCTION-SC-008**
WHEN a package has a library with `build-depends: base, text, aeson`
THEN `base`, `text`, and `aeson` appear as dependencies of that package

#### Scenario: Conditional dependencies included
**GRAPH_CONSTRUCTION-SC-009**
WHEN a package has `if flag(dev)` guarding a dependency on `pretty-show`
THEN `pretty-show` is included as a dependency (conservative flattening)

#### Scenario: Test-suite dependencies extracted
**GRAPH_CONSTRUCTION-SC-010**
WHEN a package has a test-suite with `build-depends: hspec, QuickCheck`
THEN `hspec` and `QuickCheck` appear as dependencies of that package

---

### Requirement: Build dependency graph from extracted edges
**GRAPH_CONSTRUCTION-FR-005** · The system SHALL build a directed acyclic graph where nodes are mono-repo packages and edges represent "A depends on B". Only dependencies on packages found within the mono-repo SHALL be included as edges; external dependencies (from Hackage) SHALL be excluded from the graph.

#### Scenario: Internal dependency creates edge
**GRAPH_CONSTRUCTION-SC-011**
WHEN package `foo` depends on package `bar` and both are in the mono-repo
THEN the graph contains an edge from `foo` to `bar`

#### Scenario: External dependency excluded
**GRAPH_CONSTRUCTION-SC-012**
WHEN package `foo` depends on `aeson` which is not in the mono-repo
THEN no edge is created for `aeson`

---

### Requirement: Compute package weight as module count
**GRAPH_CONSTRUCTION-FR-006** · The system SHALL compute the weight of each package as the total count of modules declared across all its components (`exposedModules` + `otherModules` from `buildInfo`).

#### Scenario: Package weight equals total modules
**GRAPH_CONSTRUCTION-SC-013**
WHEN a package has a library with 10 exposed modules and 5 other modules, and a test-suite with 3 other modules
THEN the package weight is 18

#### Scenario: Package with no modules has weight zero
**GRAPH_CONSTRUCTION-SC-014**
WHEN a package declares no modules (e.g., an executable-only package with no `other-modules`)
THEN the package weight is 0

---

## Non-Functional Requirements

### Requirement: Git interaction performance
**GRAPH_CONSTRUCTION-NFR-001** · The system SHALL invoke `git ls-tree` once per rev to discover files, then batch `git show` calls. The system SHALL NOT invoke a separate git process per file for discovery.

#### Scenario: Single ls-tree call for discovery
**GRAPH_CONSTRUCTION-SC-015**
WHEN the system builds a graph for a rev with 200 packages
THEN exactly one `git ls-tree` invocation occurs for discovery

### Requirement: Criterion benchmarks for performance regression detection
**GRAPH_CONSTRUCTION-NFR-002** · The system SHALL include criterion benchmarks for graph construction and all query algorithms. Benchmarks SHALL be run against synthetic fixture repos of varying sizes (10, 50, 200, 500 packages) to detect space leaks, quadratic behavior, and performance regressions by observation of runtime scaling.

#### Scenario: Graph construction scales linearly
**GRAPH_CONSTRUCTION-SC-019**
WHEN benchmarking graph construction on repos of 50, 200, and 500 packages
THEN runtime growth is approximately linear (no quadratic blowup observable in criterion output)

#### Scenario: Benchmark detects space leak
**GRAPH_CONSTRUCTION-SC-020**
WHEN a criterion benchmark runs on a 500-package fixture
THEN memory allocation reported by criterion does not grow disproportionately to input size

### Requirement: Strict evaluation to prevent space leaks
**GRAPH_CONSTRUCTION-NFR-003** · All core data structures (graph, package metadata, scores) SHALL use strict fields. Lazy accumulation patterns that could cause space leaks (e.g., lazy foldl, lazy Map insertions) SHALL be avoided. `BangPatterns` and strict `Data.Map.Strict` SHALL be preferred throughout.

#### Scenario: No thunks in graph construction
**GRAPH_CONSTRUCTION-SC-021**
WHEN building a graph from 500 packages
THEN the graph and all metadata are fully evaluated (no deferred thunks accumulating in memory)

---

## Edge Cases

### Requirement: Empty repository
**GRAPH_CONSTRUCTION-EDGE-001** · The system SHALL handle a repository with no `.cabal` files by producing an empty graph and reporting that no packages were found.

#### Scenario: No cabal files found
**GRAPH_CONSTRUCTION-SC-016**
WHEN `git ls-tree` returns no files ending in `.cabal`
THEN the graph is empty and a diagnostic message is emitted

### Requirement: Package with no internal dependencies
**GRAPH_CONSTRUCTION-EDGE-002** · The system SHALL include packages that have no internal dependencies as isolated nodes in the graph.

#### Scenario: Leaf package included
**GRAPH_CONSTRUCTION-SC-017**
WHEN package `base-types` depends only on external packages
THEN `base-types` appears as a node with no outgoing edges

### Requirement: Duplicate package names
**GRAPH_CONSTRUCTION-EDGE-003** · The system SHALL report an error if two `.cabal` files declare the same package name.

#### Scenario: Duplicate package name detected
**GRAPH_CONSTRUCTION-SC-018**
WHEN `lib/foo/foo.cabal` and `legacy/foo/foo.cabal` both declare package name `foo`
THEN the system reports an error identifying both paths

---

## Clarifications

### Requirement: Weight includes all component modules
**GRAPH_CONSTRUCTION-QA-001** · Package weight counts modules from ALL component types (library, sub-libraries, executables, test-suites, benchmarks), not just library modules. Rationale: provides a fuller picture of package size even though non-library modules don't directly affect downstream rebuild cost.

### Requirement: Graph operates at package level
**GRAPH_CONSTRUCTION-QA-002** · The dependency graph tracks edges at package level, not component level. If any component of A depends on any component of B, edge A→B exists. Rationale: matches cabal's build behavior (whole package rebuilds) and keeps the model simple.

---

## Code Index

| Code | Name | Type |
|------|------|------|
| GRAPH_CONSTRUCTION-FR-001 | Discover cabal files via git | Functional |
| GRAPH_CONSTRUCTION-FR-002 | Read cabal file contents via git show | Functional |
| GRAPH_CONSTRUCTION-FR-003 | Parse cabal files into package descriptions | Functional |
| GRAPH_CONSTRUCTION-FR-004 | Extract per-component dependencies | Functional |
| GRAPH_CONSTRUCTION-FR-005 | Build dependency graph from extracted edges | Functional |
| GRAPH_CONSTRUCTION-FR-006 | Compute package weight as module count | Functional |
| GRAPH_CONSTRUCTION-SC-001 | Discover cabal files at HEAD | Scenario |
| GRAPH_CONSTRUCTION-SC-002 | Discover cabal files at a specific rev | Scenario |
| GRAPH_CONSTRUCTION-SC-003 | Non-cabal files are excluded | Scenario |
| GRAPH_CONSTRUCTION-SC-004 | Read cabal file at HEAD | Scenario |
| GRAPH_CONSTRUCTION-SC-005 | Read cabal file at arbitrary rev | Scenario |
| GRAPH_CONSTRUCTION-SC-006 | Valid cabal file parsed successfully | Scenario |
| GRAPH_CONSTRUCTION-SC-007 | Malformed cabal file produces error | Scenario |
| GRAPH_CONSTRUCTION-SC-008 | Library dependencies extracted | Scenario |
| GRAPH_CONSTRUCTION-SC-009 | Conditional dependencies included | Scenario |
| GRAPH_CONSTRUCTION-SC-010 | Test-suite dependencies extracted | Scenario |
| GRAPH_CONSTRUCTION-SC-011 | Internal dependency creates edge | Scenario |
| GRAPH_CONSTRUCTION-SC-012 | External dependency excluded | Scenario |
| GRAPH_CONSTRUCTION-SC-013 | Package weight equals total modules | Scenario |
| GRAPH_CONSTRUCTION-SC-014 | Package with no modules has weight zero | Scenario |
| GRAPH_CONSTRUCTION-SC-015 | Single ls-tree call for discovery | Scenario |
| GRAPH_CONSTRUCTION-SC-016 | No cabal files found | Scenario |
| GRAPH_CONSTRUCTION-SC-017 | Leaf package included | Scenario |
| GRAPH_CONSTRUCTION-SC-018 | Duplicate package name detected | Scenario |
| GRAPH_CONSTRUCTION-NFR-001 | Git interaction performance | Non-Functional |
| GRAPH_CONSTRUCTION-NFR-002 | Criterion benchmarks for performance regression detection | Non-Functional |
| GRAPH_CONSTRUCTION-NFR-003 | Strict evaluation to prevent space leaks | Non-Functional |
| GRAPH_CONSTRUCTION-SC-019 | Graph construction scales linearly | Scenario |
| GRAPH_CONSTRUCTION-SC-020 | Benchmark detects space leak | Scenario |
| GRAPH_CONSTRUCTION-SC-021 | No thunks in graph construction | Scenario |
| GRAPH_CONSTRUCTION-EDGE-001 | Empty repository | Edge Case |
| GRAPH_CONSTRUCTION-EDGE-002 | Package with no internal dependencies | Edge Case |
| GRAPH_CONSTRUCTION-EDGE-003 | Duplicate package names | Edge Case |
| GRAPH_CONSTRUCTION-QA-001 | Weight includes all component modules | Clarification |
| GRAPH_CONSTRUCTION-QA-002 | Graph operates at package level | Clarification |
