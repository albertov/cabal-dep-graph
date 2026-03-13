# Ripple Score

> Scoring a package by the aggregate weight of its blast-radius closure — the total rebuild cost it imposes on the repo when it changes.

## ADDED Requirements

### Requirement: Compute ripple score for a package
**RIPPLE_SCORE-FR-001** · The system SHALL compute the ripple score of a package as the sum of the weights (module counts) of all packages in its blast radius. The package's own weight SHALL NOT be included (it measures impact on *others*).

#### Scenario: Ripple score sums blast-radius weights
**RIPPLE_SCORE-SC-001**
WHEN `core-types` has blast radius `{api-server(5), worker(8), tests(3)}`
THEN `ripple-score core-types` is 16

#### Scenario: Leaf package has ripple score zero
**RIPPLE_SCORE-SC-002**
WHEN `end-to-end-tests` has empty blast radius
THEN `ripple-score end-to-end-tests` is 0

---

### Requirement: Display ripple score with breakdown
**RIPPLE_SCORE-FR-002** · The system SHALL display the ripple score alongside the blast-radius count and the top contributing packages.

#### Scenario: Score displayed with context
**RIPPLE_SCORE-SC-003**
WHEN `core-types` has ripple score 250 across 15 packages
THEN output shows total score (250), package count (15), and top contributors by weight

---

## Edge Cases

### Requirement: Unknown package name
**RIPPLE_SCORE-EDGE-001** · The system SHALL report an error when the queried package does not exist in the graph.

#### Scenario: Non-existent package produces error
**RIPPLE_SCORE-SC-004**
WHEN the user runs `ripple-score nonexistent-pkg`
THEN the system exits with an error naming the unknown package

---

## Code Index

| Code | Name | Type |
|------|------|------|
| RIPPLE_SCORE-FR-001 | Compute ripple score for a package | Functional |
| RIPPLE_SCORE-FR-002 | Display ripple score with breakdown | Functional |
| RIPPLE_SCORE-SC-001 | Ripple score sums blast-radius weights | Scenario |
| RIPPLE_SCORE-SC-002 | Leaf package has ripple score zero | Scenario |
| RIPPLE_SCORE-SC-003 | Score displayed with context | Scenario |
| RIPPLE_SCORE-SC-004 | Non-existent package produces error | Scenario |
| RIPPLE_SCORE-EDGE-001 | Unknown package name | Edge Case |
