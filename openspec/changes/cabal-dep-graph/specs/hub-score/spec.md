# Hub Score

> Scoring packages by combined fan-in × fan-out to identify coupling bottlenecks worth refactoring.

## ADDED Requirements

### Requirement: Compute hub score for a package
**HUB_SCORE-FR-001** · The system SHALL compute the hub score of a package as `fan_in × fan_out`, where fan-in is the number of packages that directly depend on it and fan-out is the number of packages it directly depends on.

#### Scenario: Hub score computed
**HUB_SCORE-SC-001**
WHEN `middleware` has 8 direct dependents (fan-in) and 4 direct dependencies (fan-out)
THEN `hub-score middleware` reports score 32

#### Scenario: Pure leaf has hub score zero
**HUB_SCORE-SC-002**
WHEN `end-to-end-tests` has 0 direct dependents and 5 direct dependencies
THEN `hub-score end-to-end-tests` reports score 0 (0 × 5)

#### Scenario: Pure root has hub score zero
**HUB_SCORE-SC-003**
WHEN `base-types` has 15 direct dependents and 0 direct dependencies
THEN `hub-score base-types` reports score 0 (15 × 0)

---

### Requirement: Display hub score with fan-in and fan-out breakdown
**HUB_SCORE-FR-002** · The system SHALL display the hub score alongside the individual fan-in and fan-out values.

#### Scenario: Breakdown displayed
**HUB_SCORE-SC-004**
WHEN `middleware` has fan-in 8, fan-out 4, score 32
THEN output shows all three values

---

### Requirement: List all packages ranked by hub score
**HUB_SCORE-FR-003** · When invoked without a package name, the system SHALL display all packages ranked by hub score descending, highlighting the top coupling bottlenecks.

#### Scenario: All packages ranked
**HUB_SCORE-SC-005**
WHEN the repo has 20 packages with varying hub scores
THEN output lists all 20 sorted by hub score descending

---

## Edge Cases

### Requirement: All packages have hub score zero
**HUB_SCORE-EDGE-001** · The system SHALL handle the case where all packages have hub score zero (e.g., a flat dependency structure with no package being both a dependent and a dependency).

#### Scenario: All zeros reported
**HUB_SCORE-SC-006**
WHEN every package is either a pure leaf or pure root
THEN all hub scores are 0 and the report reflects this

---

## Code Index

| Code | Name | Type |
|------|------|------|
| HUB_SCORE-FR-001 | Compute hub score for a package | Functional |
| HUB_SCORE-FR-002 | Display hub score with fan-in and fan-out breakdown | Functional |
| HUB_SCORE-FR-003 | List all packages ranked by hub score | Functional |
| HUB_SCORE-SC-001 | Hub score computed | Scenario |
| HUB_SCORE-SC-002 | Pure leaf has hub score zero | Scenario |
| HUB_SCORE-SC-003 | Pure root has hub score zero | Scenario |
| HUB_SCORE-SC-004 | Breakdown displayed | Scenario |
| HUB_SCORE-SC-005 | All packages ranked | Scenario |
| HUB_SCORE-SC-006 | All zeros reported | Scenario |
| HUB_SCORE-EDGE-001 | All packages have hub score zero | Edge Case |
