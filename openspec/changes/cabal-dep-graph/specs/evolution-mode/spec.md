# Evolution Mode

> Cross-cutting `--evolution=<rev>..<rev>` flag that builds graphs at every cabal-touching commit in a range and produces time-series output with trends.

## ADDED Requirements

### Requirement: Evolution flag available on metric commands
**EVOLUTION_MODE-FR-001** · The system SHALL accept an `--evolution=<rev>..<rev>` flag on all metric commands (`ripple-report`, `ripple-score`, `dep-weight`, `depth`, `hub-score`, `blast-radius`). The system SHALL NOT accept `--evolution` on `why-depends` (paths are not meaningfully time-series).

#### Scenario: Evolution accepted on ripple-report
**EVOLUTION_MODE-SC-001**
WHEN the user runs `ripple-report --evolution=v1.0..v2.0`
THEN the system produces a time-series report of ripple scores across commits

#### Scenario: Evolution accepted on blast-radius
**EVOLUTION_MODE-SC-002**
WHEN the user runs `blast-radius core-types --evolution=v1.0..v2.0`
THEN the system produces a time-series of core-types blast-radius across commits

#### Scenario: Evolution rejected on why-depends
**EVOLUTION_MODE-SC-003**
WHEN the user runs `why-depends app core-types --evolution=v1.0..v2.0`
THEN the system exits with an error explaining `--evolution` is not supported for why-depends

---

### Requirement: Filter to cabal-touching commits only
**EVOLUTION_MODE-FR-002** · The system SHALL enumerate commits in the range using `git log` and filter to only those that modify at least one `.cabal` file. Commits that don't touch `.cabal` files SHALL be skipped (they produce identical graphs).

#### Scenario: Non-cabal commits skipped
**EVOLUTION_MODE-SC-004**
WHEN the range v1.0..v2.0 contains 200 commits but only 15 touch `.cabal` files
THEN the system builds graphs at 15 commits, not 200

#### Scenario: All commits touch cabal files
**EVOLUTION_MODE-SC-005**
WHEN every commit in the range modifies a `.cabal` file
THEN all commits are evaluated

---

### Requirement: Evaluate all matching commits
**EVOLUTION_MODE-FR-003** · The system SHALL evaluate every cabal-touching commit in the range. There is no sampling — all data points are included.

#### Scenario: Full evaluation without sampling
**EVOLUTION_MODE-SC-006**
WHEN there are 50 cabal-touching commits in the range
THEN the time-series contains exactly 50 data points

---

### Requirement: Time-series terminal output with sparklines
**EVOLUTION_MODE-FR-004** · In terminal output, the system SHALL display a table with one row per package showing: the metric value at the start of the range, a sparkline of the trend, the metric value at the end, and the net change.

#### Scenario: Evolution table with sparklines
**EVOLUTION_MODE-SC-007**
WHEN `ripple-report --evolution=v1.0..v2.0` is run
THEN output shows a table with columns: Package, Start, Trend (sparkline), End, Change

---

### Requirement: Time-series JSON output
**EVOLUTION_MODE-FR-005** · In JSON output, the system SHALL produce a full time-series array with one entry per evaluated commit, containing: commit SHA, commit date, and all metric values at that point.

#### Scenario: JSON time-series array
**EVOLUTION_MODE-SC-008**
WHEN `ripple-report --evolution=v1.0..v2.0 --json` is run
THEN output is a JSON object with a `timeSeries` array, each entry having `commit`, `date`, and metric data

---

### Requirement: HTML output with interactive charts
**EVOLUTION_MODE-FR-006** · In HTML output, the system SHALL produce interactive time-series charts (line charts per package, zoomable, with hover tooltips showing commit SHA and date). Charts SHALL be self-contained (JS inlined).

#### Scenario: HTML evolution chart
**EVOLUTION_MODE-SC-009**
WHEN `ripple-report --evolution=v1.0..v2.0 --html > report.html` is run
THEN the HTML file contains interactive line charts of metric evolution

---

### Requirement: Evolution and delta are mutually exclusive
**EVOLUTION_MODE-FR-007** · The `--evolution` and `--delta` flags SHALL be mutually exclusive. Specifying both SHALL produce a clear error.

#### Scenario: Evolution and delta rejected together
**EVOLUTION_MODE-SC-010**
WHEN the user runs `ripple-report --evolution=v1.0..v2.0 --delta`
THEN the system exits with an error explaining the flags are mutually exclusive

---

### Requirement: Progress indication for long ranges
**EVOLUTION_MODE-FR-008** · When evaluating a range with more than 10 cabal-touching commits, the system SHALL display progress to stderr (e.g., "Evaluating commit 15/47...") to indicate work is happening. Progress output SHALL NOT appear in stdout (to avoid corrupting piped output).

#### Scenario: Progress displayed on stderr
**EVOLUTION_MODE-SC-011**
WHEN evaluating 47 commits
THEN stderr shows progress updates and stdout contains only the final result

#### Scenario: Small ranges skip progress
**EVOLUTION_MODE-SC-012**
WHEN evaluating 5 commits
THEN no progress output is emitted

---

## Non-Functional Requirements

### Requirement: Constant graph memory via stateless fold
**EVOLUTION_MODE-NFR-001** · The system SHALL process each commit independently via a strict fold, discarding the graph after computing metrics. Only the lightweight result points (a few ints per package) SHALL be accumulated. No caching or state SHALL be carried between iterations beyond the result accumulator.

#### Scenario: Graph memory is constant
**EVOLUTION_MODE-SC-013**
WHEN evaluating 100 commits each with 200 packages
THEN peak memory does not grow proportionally to commit count (only one graph exists at a time)

---

## Edge Cases

### Requirement: Empty commit range
**EVOLUTION_MODE-EDGE-001** · The system SHALL report that no cabal-touching commits exist in the range when the filter produces zero results.

#### Scenario: No cabal commits in range
**EVOLUTION_MODE-SC-014**
WHEN the range contains commits but none touch `.cabal` files
THEN the system reports "No commits modifying .cabal files in range" and exits 0

### Requirement: Single commit in range
**EVOLUTION_MODE-EDGE-002** · The system SHALL handle a range that resolves to a single cabal-touching commit by showing that single data point (no trend).

#### Scenario: Single data point
**EVOLUTION_MODE-SC-015**
WHEN only one commit in the range touches `.cabal` files
THEN the output shows a single data point with no sparkline

### Requirement: Package appears or disappears mid-range
**EVOLUTION_MODE-EDGE-003** · The system SHALL handle packages that are added or removed during the range. Missing packages at a given commit SHALL show as absent (not zero) in the time series.

#### Scenario: Package added mid-range
**EVOLUTION_MODE-SC-016**
WHEN `new-service` first appears at commit 25 of 50
THEN the time series for `new-service` starts at commit 25, earlier points are absent

#### Scenario: Package removed mid-range
**EVOLUTION_MODE-SC-017**
WHEN `deprecated-lib` is removed at commit 30 of 50
THEN the time series for `deprecated-lib` ends at commit 30, later points are absent

### Requirement: Invalid rev range
**EVOLUTION_MODE-EDGE-004** · The system SHALL report a clear error when either rev in the range cannot be resolved.

#### Scenario: Bad rev error
**EVOLUTION_MODE-SC-018**
WHEN the user runs `ripple-report --evolution=nonexistent..HEAD`
THEN the system exits with an error that `nonexistent` could not be resolved

---

## Code Index

| Code | Name | Type |
|------|------|------|
| EVOLUTION_MODE-FR-001 | Evolution flag available on metric commands | Functional |
| EVOLUTION_MODE-FR-002 | Filter to cabal-touching commits only | Functional |
| EVOLUTION_MODE-FR-003 | Evaluate all matching commits | Functional |
| EVOLUTION_MODE-FR-004 | Time-series terminal output with sparklines | Functional |
| EVOLUTION_MODE-FR-005 | Time-series JSON output | Functional |
| EVOLUTION_MODE-FR-006 | HTML output with interactive charts | Functional |
| EVOLUTION_MODE-FR-007 | Evolution and delta are mutually exclusive | Functional |
| EVOLUTION_MODE-FR-008 | Progress indication for long ranges | Functional |
| EVOLUTION_MODE-SC-001 | Evolution accepted on ripple-report | Scenario |
| EVOLUTION_MODE-SC-002 | Evolution accepted on blast-radius | Scenario |
| EVOLUTION_MODE-SC-003 | Evolution rejected on why-depends | Scenario |
| EVOLUTION_MODE-SC-004 | Non-cabal commits skipped | Scenario |
| EVOLUTION_MODE-SC-005 | All commits touch cabal files | Scenario |
| EVOLUTION_MODE-SC-006 | Full evaluation without sampling | Scenario |
| EVOLUTION_MODE-SC-007 | Evolution table with sparklines | Scenario |
| EVOLUTION_MODE-SC-008 | JSON time-series array | Scenario |
| EVOLUTION_MODE-SC-009 | HTML evolution chart | Scenario |
| EVOLUTION_MODE-SC-010 | Evolution and delta rejected together | Scenario |
| EVOLUTION_MODE-SC-011 | Progress displayed on stderr | Scenario |
| EVOLUTION_MODE-SC-012 | Small ranges skip progress | Scenario |
| EVOLUTION_MODE-SC-013 | Graph memory is constant | Scenario |
| EVOLUTION_MODE-SC-014 | No cabal commits in range | Scenario |
| EVOLUTION_MODE-SC-015 | Single data point | Scenario |
| EVOLUTION_MODE-SC-016 | Package added mid-range | Scenario |
| EVOLUTION_MODE-SC-017 | Package removed mid-range | Scenario |
| EVOLUTION_MODE-SC-018 | Bad rev error | Scenario |
| EVOLUTION_MODE-NFR-001 | Constant graph memory via stateless fold | Non-Functional |
| EVOLUTION_MODE-EDGE-001 | Empty commit range | Edge Case |
| EVOLUTION_MODE-EDGE-002 | Single commit in range | Edge Case |
| EVOLUTION_MODE-EDGE-003 | Package appears or disappears mid-range | Edge Case |
| EVOLUTION_MODE-EDGE-004 | Invalid rev range | Edge Case |
