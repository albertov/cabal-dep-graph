# Dep Weight

> Computing the total weight of a package's transitive dependency closure — how heavy it is to depend on.

## ADDED Requirements

### Requirement: Compute transitive dependency weight
**DEP_WEIGHT-FR-001** · The system SHALL compute the dep-weight of a package as the sum of the weights (module counts) of all packages in its transitive dependency closure. The package's own weight SHALL be included in the total.

#### Scenario: Direct dependencies contribute weight
**DEP_WEIGHT-SC-001**
WHEN `api-server` (5 modules) depends on `core-types` (20 modules) and `utils` (8 modules), with no further transitive deps
THEN `dep-weight api-server` is 33 (5 + 20 + 8)

#### Scenario: Transitive dependencies contribute weight
**DEP_WEIGHT-SC-002**
WHEN `app` (3 modules) → `api-server` (5 modules) → `core-types` (20 modules)
THEN `dep-weight app` is 28 (3 + 5 + 20)

#### Scenario: Shared transitive dependencies counted once
**DEP_WEIGHT-SC-003**
WHEN `app` → `api-server` → `core-types` AND `app` → `worker` → `core-types`
THEN `core-types` weight is counted once, not twice

---

### Requirement: Display dep-weight with breakdown
**DEP_WEIGHT-FR-002** · The system SHALL display the total dep-weight and the number of transitive dependencies contributing to it.

#### Scenario: Weight displayed with dependency count
**DEP_WEIGHT-SC-004**
WHEN `dep-weight app` has total weight 150 across 12 transitive packages
THEN output shows total weight (150) and package count (12)

---

## Edge Cases

### Requirement: Package with no dependencies
**DEP_WEIGHT-EDGE-001** · The system SHALL return the package's own weight when it has no internal dependencies.

#### Scenario: Isolated package weight is self-weight
**DEP_WEIGHT-SC-005**
WHEN package `standalone` (10 modules) has no internal dependencies
THEN `dep-weight standalone` is 10

### Requirement: Unknown package name
**DEP_WEIGHT-EDGE-002** · The system SHALL report an error when the queried package does not exist in the graph.

#### Scenario: Non-existent package produces error
**DEP_WEIGHT-SC-006**
WHEN the user runs `dep-weight nonexistent-pkg`
THEN the system exits with an error naming the unknown package

---

## Code Index

| Code | Name | Type |
|------|------|------|
| DEP_WEIGHT-FR-001 | Compute transitive dependency weight | Functional |
| DEP_WEIGHT-FR-002 | Display dep-weight with breakdown | Functional |
| DEP_WEIGHT-SC-001 | Direct dependencies contribute weight | Scenario |
| DEP_WEIGHT-SC-002 | Transitive dependencies contribute weight | Scenario |
| DEP_WEIGHT-SC-003 | Shared transitive dependencies counted once | Scenario |
| DEP_WEIGHT-SC-004 | Weight displayed with dependency count | Scenario |
| DEP_WEIGHT-SC-005 | Isolated package weight is self-weight | Scenario |
| DEP_WEIGHT-SC-006 | Non-existent package produces error | Scenario |
| DEP_WEIGHT-EDGE-001 | Package with no dependencies | Edge Case |
| DEP_WEIGHT-EDGE-002 | Unknown package name | Edge Case |
