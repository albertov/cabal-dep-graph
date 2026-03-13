# Ripple Report

> Generating a ranked report of all packages by ripple-score, serving as the top-level coupling health dashboard.

## ADDED Requirements

### Requirement: Generate ranked ripple report
**RIPPLE_REPORT-FR-001** · The system SHALL produce a table of all packages sorted by ripple-score descending, including for each package: name, ripple-score, blast-radius count, module count (weight), fan-in, and fan-out.

#### Scenario: Full report generated
**RIPPLE_REPORT-SC-001**
WHEN the repo has 20 packages with varying ripple scores
THEN the report lists all 20 packages sorted by ripple-score descending with all columns populated

#### Scenario: Highest-impact packages appear first
**RIPPLE_REPORT-SC-002**
WHEN `core-types` has ripple-score 500 and `utils` has ripple-score 200
THEN `core-types` appears above `utils` in the report

---

### Requirement: Summary statistics
**RIPPLE_REPORT-FR-002** · The system SHALL include summary statistics at the top or bottom of the report: total packages, total edges, graph depth, and aggregate ripple-score sum.

#### Scenario: Summary displayed
**RIPPLE_REPORT-SC-003**
WHEN the report is generated for a 20-package repo with 45 edges and depth 6
THEN summary shows: 20 packages, 45 edges, depth 6, and total ripple-score sum

---

## Edge Cases

### Requirement: Empty graph report
**RIPPLE_REPORT-EDGE-001** · The system SHALL produce an empty report with zero-value summary statistics when the graph has no packages.

#### Scenario: Empty graph produces empty report
**RIPPLE_REPORT-SC-004**
WHEN the repo contains no `.cabal` files
THEN the report shows 0 packages, 0 edges, depth 0

### Requirement: All packages tied at zero
**RIPPLE_REPORT-EDGE-002** · The system SHALL handle the case where all packages have ripple-score zero, sorting by name as a secondary key.

#### Scenario: Zero scores sorted by name
**RIPPLE_REPORT-SC-005**
WHEN all packages have ripple-score 0
THEN packages are listed in alphabetical order

---

## Code Index

| Code | Name | Type |
|------|------|------|
| RIPPLE_REPORT-FR-001 | Generate ranked ripple report | Functional |
| RIPPLE_REPORT-FR-002 | Summary statistics | Functional |
| RIPPLE_REPORT-SC-001 | Full report generated | Scenario |
| RIPPLE_REPORT-SC-002 | Highest-impact packages appear first | Scenario |
| RIPPLE_REPORT-SC-003 | Summary displayed | Scenario |
| RIPPLE_REPORT-SC-004 | Empty graph produces empty report | Scenario |
| RIPPLE_REPORT-SC-005 | Zero scores sorted by name | Scenario |
| RIPPLE_REPORT-EDGE-001 | Empty graph report | Edge Case |
| RIPPLE_REPORT-EDGE-002 | All packages tied at zero | Edge Case |
