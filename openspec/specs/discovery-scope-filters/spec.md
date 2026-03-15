# Discovery Scope Filters

> User-configurable include/exclude controls for `.cabal` discovery.

## ADDED Requirements

### Requirement: Support discovery include and exclude filters
**DISCOVERY_SCOPE-FR-001** · The system SHALL accept path-scope filters that determine which tracked `.cabal` files participate in graph construction.

#### Scenario: No filters keeps current behavior
**DISCOVERY_SCOPE-SC-001**
WHEN the user provides no scope filters
THEN all tracked `.cabal` files are eligible for graph construction

#### Scenario: Include filter narrows discovery set
**DISCOVERY_SCOPE-SC-002**
WHEN the user provides one or more include patterns
THEN only `.cabal` files matching at least one include pattern are eligible

#### Scenario: Exclude filter removes paths from scope
**DISCOVERY_SCOPE-SC-003**
WHEN the user provides one or more exclude patterns
THEN matching `.cabal` files are removed from the eligible set

---

### Requirement: Define deterministic include/exclude precedence
**DISCOVERY_SCOPE-FR-002** · The system SHALL evaluate include/exclude filters deterministically and document precedence so the same inputs always yield the same eligible file set.

#### Scenario: Include then exclude precedence
**DISCOVERY_SCOPE-SC-004**
WHEN a `.cabal` file matches both include and exclude patterns
THEN the documented precedence rule is applied consistently

---

### Requirement: Apply scope semantics consistently across command modes
**DISCOVERY_SCOPE-FR-003** · The system SHALL apply identical discovery scope logic in normal, delta, and evolution modes.

#### Scenario: Delta mode filters both revisions
**DISCOVERY_SCOPE-SC-005**
WHEN the user runs a command with `--delta` and scope filters
THEN the same filter rules are applied to both delta endpoints before graph construction

#### Scenario: Evolution mode filters every sampled revision
**DISCOVERY_SCOPE-SC-006**
WHEN the user runs a command with `--evolution` and scope filters
THEN the same filter rules are applied at every sampled revision

---

## Edge Cases

### Requirement: Empty eligible set is reported clearly
**DISCOVERY_SCOPE-EDGE-001** · If filters eliminate all tracked `.cabal` files, the system SHALL return a clear error describing that no eligible cabal files remain in scope.

#### Scenario: Scope excludes all files
**DISCOVERY_SCOPE-SC-007**
WHEN all tracked `.cabal` files are excluded by filters
THEN command execution fails with an explicit no-eligible-cabal-files error

---

## Code Index

| Code | Name | Type |
|------|------|------|
| DISCOVERY_SCOPE-FR-001 | Support discovery include and exclude filters | Functional |
| DISCOVERY_SCOPE-FR-002 | Define deterministic include/exclude precedence | Functional |
| DISCOVERY_SCOPE-FR-003 | Apply scope semantics consistently across command modes | Functional |
| DISCOVERY_SCOPE-SC-001 | No filters keeps current behavior | Scenario |
| DISCOVERY_SCOPE-SC-002 | Include filter narrows discovery set | Scenario |
| DISCOVERY_SCOPE-SC-003 | Exclude filter removes paths from scope | Scenario |
| DISCOVERY_SCOPE-SC-004 | Include then exclude precedence | Scenario |
| DISCOVERY_SCOPE-SC-005 | Delta mode filters both revisions | Scenario |
| DISCOVERY_SCOPE-SC-006 | Evolution mode filters every sampled revision | Scenario |
| DISCOVERY_SCOPE-SC-007 | Scope excludes all files | Scenario |
| DISCOVERY_SCOPE-EDGE-001 | Empty eligible set is reported clearly | Edge Case |
