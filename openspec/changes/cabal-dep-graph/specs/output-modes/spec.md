# Output Modes

> Three output formats (terminal, JSON, HTML), color control, and CI lint mode with configurable thresholds.

## ADDED Requirements

### Requirement: Colorful terminal output by default
**OUTPUT_MODES-FR-001** · The system SHALL produce beautiful, colorful ANSI terminal output by default, using Unicode box-drawing characters, sparklines, and color-coded severity indicators.

#### Scenario: Default output is colorful
**OUTPUT_MODES-SC-001**
WHEN the user runs `ripple-report` without output flags and stdout is a TTY with color support
THEN output uses ANSI colors, Unicode box-drawing, and visual indicators

---

### Requirement: No-color flag and automatic fallback
**OUTPUT_MODES-FR-002** · The system SHALL support `--no-color` to disable ANSI output. The system SHALL automatically fall back to graceful plain-text output (no ANSI escapes, ASCII-only box-drawing) when stdout is a pipe, when the `NO_COLOR` env var is set, or when `TERM=dumb`.

#### Scenario: Explicit no-color flag
**OUTPUT_MODES-SC-002**
WHEN the user runs `ripple-report --no-color`
THEN output contains no ANSI escape sequences

#### Scenario: Piped output auto-degrades
**OUTPUT_MODES-SC-003**
WHEN the user runs `ripple-report | head`
THEN output automatically contains no ANSI escape sequences

#### Scenario: NO_COLOR env var respected
**OUTPUT_MODES-SC-004**
WHEN `NO_COLOR` is set in the environment
THEN output contains no ANSI escape sequences

#### Scenario: TERM=dumb respected
**OUTPUT_MODES-SC-005**
WHEN `TERM=dumb` is set in the environment
THEN output contains no ANSI escape sequences

---

### Requirement: JSON output mode
**OUTPUT_MODES-FR-003** · The system SHALL support `--json` to produce machine-readable JSON output. The JSON schema SHALL be stable and documented. The JSON SHALL include all data available in the terminal output.

#### Scenario: JSON output produced
**OUTPUT_MODES-SC-006**
WHEN the user runs `ripple-report --json`
THEN output is valid JSON containing all report data

#### Scenario: JSON is pipe-friendly
**OUTPUT_MODES-SC-007**
WHEN the user runs `blast-radius core-types --json | jq .count`
THEN the JSON is parseable and `.count` extracts the blast-radius count

---

### Requirement: HTML report output mode
**OUTPUT_MODES-FR-004** · The system SHALL support `--html` to produce a self-contained single-file HTML report with all CSS and JS inlined (no external dependencies). The report SHALL be visually stunning, suitable for publishing as a Jenkins build artifact.

#### Scenario: Self-contained HTML produced
**OUTPUT_MODES-SC-008**
WHEN the user runs `ripple-report --html > report.html`
THEN the output is a valid HTML file with all CSS/JS inlined

#### Scenario: HTML has no external dependencies
**OUTPUT_MODES-SC-009**
WHEN the HTML report is opened in a browser without network access
THEN it renders fully — no broken styles, no missing scripts

---

### Requirement: HTML interactivity
**OUTPUT_MODES-FR-005** · HTML reports SHALL include interactive features where appropriate: collapsible tree nodes for why-depends, sortable table columns for ripple-report, and hover tooltips for details.

#### Scenario: Why-depends tree is collapsible in HTML
**OUTPUT_MODES-SC-010**
WHEN `why-depends app core-types --html` is opened in a browser
THEN tree nodes can be expanded and collapsed

#### Scenario: Ripple-report table is sortable in HTML
**OUTPUT_MODES-SC-011**
WHEN `ripple-report --html` is opened in a browser
THEN clicking column headers sorts the table

---

### Requirement: Lint mode with thresholds
**OUTPUT_MODES-FR-006** · The system SHALL support a `--lint` flag that enables threshold checking. When a metric exceeds a configured threshold, the system SHALL exit with a non-zero exit code. Thresholds SHALL be configurable via CLI flags.

#### Scenario: Lint passes when under threshold
**OUTPUT_MODES-SC-012**
WHEN `ripple-report --lint --max-ripple-score=500` and all packages score below 500
THEN exit code is 0

#### Scenario: Lint fails when over threshold
**OUTPUT_MODES-SC-013**
WHEN `ripple-report --lint --max-ripple-score=500` and `core-types` scores 600
THEN exit code is non-zero and output identifies the violating package

---

### Requirement: Lint mode composes with delta
**OUTPUT_MODES-FR-007** · Lint mode SHALL compose with `--delta` to gate on metric *changes* rather than absolute values (e.g., `--max-increase=10` fails if any package's ripple-score increased by more than 10).

#### Scenario: Delta lint passes when increase is small
**OUTPUT_MODES-SC-014**
WHEN `ripple-report --delta --lint --max-increase=10` and maximum increase is 5
THEN exit code is 0

#### Scenario: Delta lint fails when increase exceeds threshold
**OUTPUT_MODES-SC-015**
WHEN `ripple-report --delta --lint --max-increase=10` and `core-types` increased by 25
THEN exit code is non-zero and output identifies the violating package and delta

---

### Requirement: Output format flags are mutually exclusive
**OUTPUT_MODES-FR-008** · The `--json` and `--html` flags SHALL be mutually exclusive. Specifying both SHALL produce a clear error.

#### Scenario: Both json and html rejected
**OUTPUT_MODES-SC-016**
WHEN the user runs `ripple-report --json --html`
THEN the system exits with an error explaining the flags are mutually exclusive

---

## Non-Functional Requirements

### Requirement: Snapshot-testable output
**OUTPUT_MODES-NFR-001** · Terminal (no-color) and JSON output SHALL be deterministic and free of non-reproducible content (timestamps, absolute paths) to enable reliable snapshot testing.

#### Scenario: Deterministic output across runs
**OUTPUT_MODES-SC-017**
WHEN the same command is run twice against the same rev
THEN terminal (no-color) and JSON output are byte-identical

---

## Edge Cases

### Requirement: No-color with HTML is a no-op
**OUTPUT_MODES-EDGE-001** · The system SHALL ignore `--no-color` when `--html` is specified (HTML uses CSS, not ANSI).

#### Scenario: No-color ignored with html
**OUTPUT_MODES-SC-018**
WHEN the user runs `ripple-report --html --no-color`
THEN HTML output is produced normally, `--no-color` has no effect

### Requirement: Lint without thresholds
**OUTPUT_MODES-EDGE-002** · The system SHALL report an error if `--lint` is specified without any threshold flags.

#### Scenario: Lint without thresholds rejected
**OUTPUT_MODES-SC-019**
WHEN the user runs `ripple-report --lint` without any `--max-*` flag
THEN the system exits with an error listing available threshold options

---

## Code Index

| Code | Name | Type |
|------|------|------|
| OUTPUT_MODES-FR-001 | Colorful terminal output by default | Functional |
| OUTPUT_MODES-FR-002 | No-color flag and automatic fallback | Functional |
| OUTPUT_MODES-FR-003 | JSON output mode | Functional |
| OUTPUT_MODES-FR-004 | HTML report output mode | Functional |
| OUTPUT_MODES-FR-005 | HTML interactivity | Functional |
| OUTPUT_MODES-FR-006 | Lint mode with thresholds | Functional |
| OUTPUT_MODES-FR-007 | Lint mode composes with delta | Functional |
| OUTPUT_MODES-FR-008 | Output format flags are mutually exclusive | Functional |
| OUTPUT_MODES-SC-001 | Default output is colorful | Scenario |
| OUTPUT_MODES-SC-002 | Explicit no-color flag | Scenario |
| OUTPUT_MODES-SC-003 | Piped output auto-degrades | Scenario |
| OUTPUT_MODES-SC-004 | NO_COLOR env var respected | Scenario |
| OUTPUT_MODES-SC-005 | TERM=dumb respected | Scenario |
| OUTPUT_MODES-SC-006 | JSON output produced | Scenario |
| OUTPUT_MODES-SC-007 | JSON is pipe-friendly | Scenario |
| OUTPUT_MODES-SC-008 | Self-contained HTML produced | Scenario |
| OUTPUT_MODES-SC-009 | HTML has no external dependencies | Scenario |
| OUTPUT_MODES-SC-010 | Why-depends tree is collapsible in HTML | Scenario |
| OUTPUT_MODES-SC-011 | Ripple-report table is sortable in HTML | Scenario |
| OUTPUT_MODES-SC-012 | Lint passes when under threshold | Scenario |
| OUTPUT_MODES-SC-013 | Lint fails when over threshold | Scenario |
| OUTPUT_MODES-SC-014 | Delta lint passes when increase is small | Scenario |
| OUTPUT_MODES-SC-015 | Delta lint fails when increase exceeds threshold | Scenario |
| OUTPUT_MODES-SC-016 | Both json and html rejected | Scenario |
| OUTPUT_MODES-SC-017 | Deterministic output across runs | Scenario |
| OUTPUT_MODES-SC-018 | No-color ignored with html | Scenario |
| OUTPUT_MODES-SC-019 | Lint without thresholds rejected | Scenario |
| OUTPUT_MODES-NFR-001 | Snapshot-testable output | Non-Functional |
| OUTPUT_MODES-EDGE-001 | No-color with HTML is a no-op | Edge Case |
| OUTPUT_MODES-EDGE-002 | Lint without thresholds | Edge Case |
