# Review: cabal-dep-graph

Phase 1 pre-population complete: bead hierarchy is initialized, dependency links are recorded, and traceability rows are seeded from spec codes.

## Bead Hierarchy

| Epic ID | Phase | Phase ID | Task Count | Status |
|---|---|---|---:|---|
| cabal-graph-9mb | 1. Project Scaffolding | cabal-graph-9mb.1 | 2 | open |
| cabal-graph-9mb | 2. Domain Types | cabal-graph-9mb.8 | 4 | open |
| cabal-graph-9mb | 3. Git Interface | cabal-graph-9mb.12 | 2 | open |
| cabal-graph-9mb | 4. Cabal Parsing | cabal-graph-9mb.6 | 1 | open |
| cabal-graph-9mb | 5. Graph Construction | cabal-graph-9mb.13 | 2 | open |
| cabal-graph-9mb | 6. Graph Queries | cabal-graph-9mb.2 | 7 | open |
| cabal-graph-9mb | 7. Delta Mode | cabal-graph-9mb.5 | 2 | open |
| cabal-graph-9mb | 8. Evolution Mode | cabal-graph-9mb.15 | 2 | open |
| cabal-graph-9mb | 9. Output - Terminal | cabal-graph-9mb.9 | 2 | open |
| cabal-graph-9mb | 10. Output - JSON | cabal-graph-9mb.10 | 1 | open |
| cabal-graph-9mb | 11. Output - HTML | cabal-graph-9mb.7 | 1 | open |
| cabal-graph-9mb | 12. Lint Mode | cabal-graph-9mb.3 | 1 | open |
| cabal-graph-9mb | 13. CLI | cabal-graph-9mb.4 | 2 | open |
| cabal-graph-9mb | 14. Property Tests | cabal-graph-9mb.14 | 1 | open |
| cabal-graph-9mb | 15. Benchmarks | cabal-graph-9mb.11 | 1 | open |

## Traceability Matrix

| Code | Requirement | Bead ID | Test(s) | Status |
|---|---|---|---|---|
| BLAST_RADIUS-FR-001 | Compute blast radius for a package | cabal-graph-9mb.8.4, cabal-graph-9mb.2.1 | Planned in task RED/GREEN gates | Planned |
| BLAST_RADIUS-FR-002 | Display blast radius with package count and list | cabal-graph-9mb.8.4, cabal-graph-9mb.2.1 | Planned in task RED/GREEN gates | Planned |
| BLAST_RADIUS-SC-001 | Direct dependents included | cabal-graph-9mb.2.1 | Planned in task RED/GREEN gates | Planned |
| BLAST_RADIUS-SC-002 | Transitive dependents included | cabal-graph-9mb.2.1 | Planned in task RED/GREEN gates | Planned |
| BLAST_RADIUS-SC-003 | Queried package not in own blast radius | cabal-graph-9mb.2.1 | Planned in task RED/GREEN gates | Planned |
| BLAST_RADIUS-SC-004 | Blast radius displayed with count | cabal-graph-9mb.2.1 | Planned in task RED/GREEN gates | Planned |
| BLAST_RADIUS-SC-005 | Leaf package has empty blast radius | cabal-graph-9mb.2.1 | Planned in task RED/GREEN gates | Planned |
| BLAST_RADIUS-SC-006 | Root package blast radius is everything | cabal-graph-9mb.2.1 | Planned in task RED/GREEN gates | Planned |
| BLAST_RADIUS-SC-007 | Non-existent package produces error | cabal-graph-9mb.2.1 | Planned in task RED/GREEN gates | Planned |
| BLAST_RADIUS-EDGE-001 | Blast radius of a leaf package | cabal-graph-9mb.2.1 | Planned in task RED/GREEN gates | Planned |
| BLAST_RADIUS-EDGE-002 | Blast radius of a root package | cabal-graph-9mb.2.1 | Planned in task RED/GREEN gates | Planned |
| BLAST_RADIUS-EDGE-003 | Unknown package name | cabal-graph-9mb.2.1, cabal-graph-9mb.4.2 | Planned in task RED/GREEN gates | Planned |
| DELTA_MODE-FR-001 | Delta flag available on all commands | cabal-graph-9mb.8.2, cabal-graph-9mb.5.2, cabal-graph-9mb.4.1 | Planned in task RED/GREEN gates | Planned |
| DELTA_MODE-FR-002 | Default delta range is PR diff | cabal-graph-9mb.8.2, cabal-graph-9mb.5.2, cabal-graph-9mb.4.1 | Planned in task RED/GREEN gates | Planned |
| DELTA_MODE-FR-003 | Explicit base rev | cabal-graph-9mb.8.2, cabal-graph-9mb.5.2, cabal-graph-9mb.4.1 | Planned in task RED/GREEN gates | Planned |
| DELTA_MODE-FR-004 | Explicit rev range | cabal-graph-9mb.8.2, cabal-graph-9mb.5.2, cabal-graph-9mb.4.1 | Planned in task RED/GREEN gates | Planned |
| DELTA_MODE-FR-005 | Delta output annotations | cabal-graph-9mb.8.2, cabal-graph-9mb.5.2, cabal-graph-9mb.5.1, cabal-graph-9mb.9.1 | Planned in task RED/GREEN gates | Planned |
| DELTA_MODE-SC-001 | Delta flag accepted on blast-radius | cabal-graph-9mb.5.2 | Planned in task RED/GREEN gates | Planned |
| DELTA_MODE-SC-002 | Delta flag accepted on ripple-report | cabal-graph-9mb.5.2 | Planned in task RED/GREEN gates | Planned |
| DELTA_MODE-SC-003 | Default delta uses merge-base | cabal-graph-9mb.5.2 | Planned in task RED/GREEN gates | Planned |
| DELTA_MODE-SC-004 | Explicit base with HEAD | cabal-graph-9mb.5.2 | Planned in task RED/GREEN gates | Planned |
| DELTA_MODE-SC-005 | Full range specified | cabal-graph-9mb.5.2 | Planned in task RED/GREEN gates | Planned |
| DELTA_MODE-SC-006 | Date-resolved revs via git syntax | cabal-graph-9mb.5.2 | Planned in task RED/GREEN gates | Planned |
| DELTA_MODE-SC-007 | New package annotated | cabal-graph-9mb.5.1 | Planned in task RED/GREEN gates | Planned |
| DELTA_MODE-SC-008 | Removed package annotated | cabal-graph-9mb.5.1 | Planned in task RED/GREEN gates | Planned |
| DELTA_MODE-SC-009 | Changed score annotated | cabal-graph-9mb.5.1 | Planned in task RED/GREEN gates | Planned |
| DELTA_MODE-SC-010 | Bad rev error | cabal-graph-9mb.5.2 | Planned in task RED/GREEN gates | Planned |
| DELTA_MODE-SC-011 | Same rev shows no changes | cabal-graph-9mb.5.2 | Planned in task RED/GREEN gates | Planned |
| DELTA_MODE-SC-012 | Delta on main branch | cabal-graph-9mb.5.2 | Planned in task RED/GREEN gates | Planned |
| DELTA_MODE-EDGE-001 | Invalid rev produces clear error | cabal-graph-9mb.5.2 | Planned in task RED/GREEN gates | Planned |
| DELTA_MODE-EDGE-002 | Identical revs produce no-change report | cabal-graph-9mb.5.2 | Planned in task RED/GREEN gates | Planned |
| DELTA_MODE-SC-013 | Fallback to master when main doesn't exist | cabal-graph-9mb.5.2 | Planned in task RED/GREEN gates | Planned |
| DELTA_MODE-SC-014 | Error when neither main nor master exists | cabal-graph-9mb.5.2 | Planned in task RED/GREEN gates | Planned |
| DELTA_MODE-EDGE-003 | Merge-base resolution when on main | cabal-graph-9mb.5.2 | Planned in task RED/GREEN gates | Planned |
| DELTA_MODE-QA-001 | Auto-detect base branch | cabal-graph-9mb.5.2 | Planned in task RED/GREEN gates | Planned |
| DELTA_MODE-QA-002 | Lint thresholds via CLI only | cabal-graph-9mb.5.2 | Planned in task RED/GREEN gates | Planned |
| DEP_WEIGHT-FR-001 | Compute transitive dependency weight | cabal-graph-9mb.8.4, cabal-graph-9mb.2.2 | Planned in task RED/GREEN gates | Planned |
| DEP_WEIGHT-FR-002 | Display dep-weight with breakdown | cabal-graph-9mb.8.4, cabal-graph-9mb.2.2 | Planned in task RED/GREEN gates | Planned |
| DEP_WEIGHT-SC-001 | Direct dependencies contribute weight | cabal-graph-9mb.2.2 | Planned in task RED/GREEN gates | Planned |
| DEP_WEIGHT-SC-002 | Transitive dependencies contribute weight | cabal-graph-9mb.2.2 | Planned in task RED/GREEN gates | Planned |
| DEP_WEIGHT-SC-003 | Shared transitive dependencies counted once | cabal-graph-9mb.2.2 | Planned in task RED/GREEN gates | Planned |
| DEP_WEIGHT-SC-004 | Weight displayed with dependency count | cabal-graph-9mb.2.2 | Planned in task RED/GREEN gates | Planned |
| DEP_WEIGHT-SC-005 | Isolated package weight is self-weight | cabal-graph-9mb.2.2 | Planned in task RED/GREEN gates | Planned |
| DEP_WEIGHT-SC-006 | Non-existent package produces error | cabal-graph-9mb.2.2 | Planned in task RED/GREEN gates | Planned |
| DEP_WEIGHT-EDGE-001 | Package with no dependencies | cabal-graph-9mb.2.2 | Planned in task RED/GREEN gates | Planned |
| DEP_WEIGHT-EDGE-002 | Unknown package name | cabal-graph-9mb.2.2, cabal-graph-9mb.4.2 | Planned in task RED/GREEN gates | Planned |
| DEPTH-FR-001 | Compute graph depth (critical path length) | cabal-graph-9mb.8.4, cabal-graph-9mb.2.5 | Planned in task RED/GREEN gates | Planned |
| DEPTH-FR-002 | Compute per-package depth | cabal-graph-9mb.8.4, cabal-graph-9mb.2.5 | Planned in task RED/GREEN gates | Planned |
| DEPTH-SC-001 | Linear chain depth | cabal-graph-9mb.2.5 | Planned in task RED/GREEN gates | Planned |
| DEPTH-SC-002 | Multiple paths, longest wins | cabal-graph-9mb.2.5 | Planned in task RED/GREEN gates | Planned |
| DEPTH-SC-003 | Per-package depth | cabal-graph-9mb.2.5 | Planned in task RED/GREEN gates | Planned |
| DEPTH-SC-004 | Single node has depth zero | cabal-graph-9mb.2.5 | Planned in task RED/GREEN gates | Planned |
| DEPTH-SC-005 | Tie-breaking among equal paths | cabal-graph-9mb.2.5 | Planned in task RED/GREEN gates | Planned |
| DEPTH-EDGE-001 | Single-package graph | cabal-graph-9mb.2.5 | Planned in task RED/GREEN gates | Planned |
| DEPTH-EDGE-002 | Multiple critical paths of equal length | cabal-graph-9mb.2.5 | Planned in task RED/GREEN gates | Planned |
| EVOLUTION_MODE-FR-001 | Evolution flag available on metric commands | cabal-graph-9mb.8.2, cabal-graph-9mb.15.1, cabal-graph-9mb.4.1 | Planned in task RED/GREEN gates | Planned |
| EVOLUTION_MODE-FR-002 | Filter to cabal-touching commits only | cabal-graph-9mb.15.1 | Planned in task RED/GREEN gates | Planned |
| EVOLUTION_MODE-FR-003 | Evaluate all matching commits | cabal-graph-9mb.15.1 | Planned in task RED/GREEN gates | Planned |
| EVOLUTION_MODE-FR-004 | Time-series terminal output with sparklines | cabal-graph-9mb.8.2, cabal-graph-9mb.9.1 | Planned in task RED/GREEN gates | Planned |
| EVOLUTION_MODE-FR-005 | Time-series JSON output | cabal-graph-9mb.8.2, cabal-graph-9mb.10.1 | Planned in task RED/GREEN gates | Planned |
| EVOLUTION_MODE-FR-006 | HTML output with interactive charts | cabal-graph-9mb.7.1 | Planned in task RED/GREEN gates | Planned |
| EVOLUTION_MODE-FR-007 | Evolution and delta are mutually exclusive | cabal-graph-9mb.15.1, cabal-graph-9mb.4.1 | Planned in task RED/GREEN gates | Planned |
| EVOLUTION_MODE-FR-008 | Progress indication for long ranges | cabal-graph-9mb.15.1 | Planned in task RED/GREEN gates | Planned |
| EVOLUTION_MODE-SC-001 | Evolution accepted on ripple-report | cabal-graph-9mb.15.1 | Planned in task RED/GREEN gates | Planned |
| EVOLUTION_MODE-SC-002 | Evolution accepted on blast-radius | cabal-graph-9mb.15.1 | Planned in task RED/GREEN gates | Planned |
| EVOLUTION_MODE-SC-003 | Evolution rejected on why-depends | cabal-graph-9mb.15.1 | Planned in task RED/GREEN gates | Planned |
| EVOLUTION_MODE-SC-004 | Non-cabal commits skipped | cabal-graph-9mb.15.1 | Planned in task RED/GREEN gates | Planned |
| EVOLUTION_MODE-SC-005 | All commits touch cabal files | cabal-graph-9mb.15.1 | Planned in task RED/GREEN gates | Planned |
| EVOLUTION_MODE-SC-006 | Full evaluation without sampling | cabal-graph-9mb.15.1 | Planned in task RED/GREEN gates | Planned |
| EVOLUTION_MODE-SC-007 | Evolution table with sparklines | cabal-graph-9mb.9.1 | Planned in task RED/GREEN gates | Planned |
| EVOLUTION_MODE-SC-008 | JSON time-series array | cabal-graph-9mb.10.1 | Planned in task RED/GREEN gates | Planned |
| EVOLUTION_MODE-SC-009 | HTML evolution chart | cabal-graph-9mb.7.1 | Planned in task RED/GREEN gates | Planned |
| EVOLUTION_MODE-SC-010 | Evolution and delta rejected together | cabal-graph-9mb.15.1, cabal-graph-9mb.4.1 | Planned in task RED/GREEN gates | Planned |
| EVOLUTION_MODE-SC-011 | Progress displayed on stderr | cabal-graph-9mb.15.1 | Planned in task RED/GREEN gates | Planned |
| EVOLUTION_MODE-SC-012 | Small ranges skip progress | cabal-graph-9mb.15.1 | Planned in task RED/GREEN gates | Planned |
| EVOLUTION_MODE-SC-013 | Graph memory is constant | cabal-graph-9mb.15.1 | Planned in task RED/GREEN gates | Planned |
| EVOLUTION_MODE-SC-014 | No cabal commits in range | cabal-graph-9mb.15.1 | Planned in task RED/GREEN gates | Planned |
| EVOLUTION_MODE-SC-015 | Single data point | cabal-graph-9mb.15.1 | Planned in task RED/GREEN gates | Planned |
| EVOLUTION_MODE-SC-016 | Package added mid-range | cabal-graph-9mb.15.2 | Planned in task RED/GREEN gates | Planned |
| EVOLUTION_MODE-SC-017 | Package removed mid-range | cabal-graph-9mb.15.2 | Planned in task RED/GREEN gates | Planned |
| EVOLUTION_MODE-SC-018 | Bad rev error | cabal-graph-9mb.15.1 | Planned in task RED/GREEN gates | Planned |
| EVOLUTION_MODE-NFR-001 | Constant graph memory via stateless fold | cabal-graph-9mb.15.1 | Planned in task RED/GREEN gates | Planned |
| EVOLUTION_MODE-EDGE-001 | Empty commit range | cabal-graph-9mb.15.1 | Planned in task RED/GREEN gates | Planned |
| EVOLUTION_MODE-EDGE-002 | Single commit in range | cabal-graph-9mb.15.1 | Planned in task RED/GREEN gates | Planned |
| EVOLUTION_MODE-EDGE-003 | Package appears or disappears mid-range | cabal-graph-9mb.15.2 | Planned in task RED/GREEN gates | Planned |
| EVOLUTION_MODE-EDGE-004 | Invalid rev range | cabal-graph-9mb.15.1 | Planned in task RED/GREEN gates | Planned |
| GRAPH_CONSTRUCTION-FR-001 | Discover cabal files via git | cabal-graph-9mb.8.1, cabal-graph-9mb.12.2, cabal-graph-9mb.12.1, cabal-graph-9mb.13.2 | Planned in task RED/GREEN gates | Planned |
| GRAPH_CONSTRUCTION-FR-002 | Read cabal file contents via git show | cabal-graph-9mb.12.2, cabal-graph-9mb.12.1, cabal-graph-9mb.13.2 | Planned in task RED/GREEN gates | Planned |
| GRAPH_CONSTRUCTION-FR-003 | Parse cabal files into package descriptions | cabal-graph-9mb.8.1, cabal-graph-9mb.8.3, cabal-graph-9mb.6.1, cabal-graph-9mb.13.2 | Planned in task RED/GREEN gates | Planned |
| GRAPH_CONSTRUCTION-FR-004 | Extract per-component dependencies | cabal-graph-9mb.8.3, cabal-graph-9mb.6.1, cabal-graph-9mb.13.2 | Planned in task RED/GREEN gates | Planned |
| GRAPH_CONSTRUCTION-FR-005 | Build dependency graph from extracted edges | cabal-graph-9mb.13.1, cabal-graph-9mb.13.2 | Planned in task RED/GREEN gates | Planned |
| GRAPH_CONSTRUCTION-FR-006 | Compute package weight as module count | cabal-graph-9mb.8.1, cabal-graph-9mb.8.3, cabal-graph-9mb.6.1, cabal-graph-9mb.13.2 | Planned in task RED/GREEN gates | Planned |
| GRAPH_CONSTRUCTION-SC-001 | Discover cabal files at HEAD | cabal-graph-9mb.13.2 | Planned in task RED/GREEN gates | Planned |
| GRAPH_CONSTRUCTION-SC-002 | Discover cabal files at a specific rev | cabal-graph-9mb.13.2 | Planned in task RED/GREEN gates | Planned |
| GRAPH_CONSTRUCTION-SC-003 | Non-cabal files are excluded | cabal-graph-9mb.13.2 | Planned in task RED/GREEN gates | Planned |
| GRAPH_CONSTRUCTION-SC-004 | Read cabal file at HEAD | cabal-graph-9mb.12.2 | Planned in task RED/GREEN gates | Planned |
| GRAPH_CONSTRUCTION-SC-005 | Read cabal file at arbitrary rev | cabal-graph-9mb.12.2 | Planned in task RED/GREEN gates | Planned |
| GRAPH_CONSTRUCTION-SC-006 | Valid cabal file parsed successfully | cabal-graph-9mb.1.2, cabal-graph-9mb.6.1 | Planned in task RED/GREEN gates | Planned |
| GRAPH_CONSTRUCTION-SC-007 | Malformed cabal file produces error | cabal-graph-9mb.1.2, cabal-graph-9mb.6.1 | Planned in task RED/GREEN gates | Planned |
| GRAPH_CONSTRUCTION-SC-008 | Library dependencies extracted | cabal-graph-9mb.1.2, cabal-graph-9mb.6.1 | Planned in task RED/GREEN gates | Planned |
| GRAPH_CONSTRUCTION-SC-009 | Conditional dependencies included | cabal-graph-9mb.1.2, cabal-graph-9mb.6.1 | Planned in task RED/GREEN gates | Planned |
| GRAPH_CONSTRUCTION-SC-010 | Test-suite dependencies extracted | cabal-graph-9mb.1.2, cabal-graph-9mb.6.1 | Planned in task RED/GREEN gates | Planned |
| GRAPH_CONSTRUCTION-SC-011 | Internal dependency creates edge | cabal-graph-9mb.1.2, cabal-graph-9mb.13.1 | Planned in task RED/GREEN gates | Planned |
| GRAPH_CONSTRUCTION-SC-012 | External dependency excluded | cabal-graph-9mb.1.2, cabal-graph-9mb.13.1 | Planned in task RED/GREEN gates | Planned |
| GRAPH_CONSTRUCTION-SC-013 | Package weight equals total modules | cabal-graph-9mb.1.2, cabal-graph-9mb.6.1 | Planned in task RED/GREEN gates | Planned |
| GRAPH_CONSTRUCTION-SC-014 | Package with no modules has weight zero | cabal-graph-9mb.1.2, cabal-graph-9mb.6.1 | Planned in task RED/GREEN gates | Planned |
| GRAPH_CONSTRUCTION-SC-015 | Single ls-tree call for discovery | cabal-graph-9mb.13.2 | Planned in task RED/GREEN gates | Planned |
| GRAPH_CONSTRUCTION-SC-016 | No cabal files found | cabal-graph-9mb.13.2 | Planned in task RED/GREEN gates | Planned |
| GRAPH_CONSTRUCTION-SC-017 | Leaf package included | cabal-graph-9mb.13.1 | Planned in task RED/GREEN gates | Planned |
| GRAPH_CONSTRUCTION-SC-018 | Duplicate package name detected | cabal-graph-9mb.13.1 | Planned in task RED/GREEN gates | Planned |
| GRAPH_CONSTRUCTION-NFR-001 | Git interaction performance | cabal-graph-9mb.12.2, cabal-graph-9mb.13.2 | Planned in task RED/GREEN gates | Planned |
| GRAPH_CONSTRUCTION-NFR-002 | Criterion benchmarks for performance regression detection | cabal-graph-9mb.1.1, cabal-graph-9mb.14.1, cabal-graph-9mb.11.1 | Planned in task RED/GREEN gates | Planned |
| GRAPH_CONSTRUCTION-NFR-003 | Strict evaluation to prevent space leaks | cabal-graph-9mb.14.1, cabal-graph-9mb.11.1 | Planned in task RED/GREEN gates | Planned |
| GRAPH_CONSTRUCTION-SC-019 | Graph construction scales linearly | cabal-graph-9mb.14.1, cabal-graph-9mb.11.1 | Planned in task RED/GREEN gates | Planned |
| GRAPH_CONSTRUCTION-SC-020 | Benchmark detects space leak | cabal-graph-9mb.14.1, cabal-graph-9mb.11.1 | Planned in task RED/GREEN gates | Planned |
| GRAPH_CONSTRUCTION-SC-021 | No thunks in graph construction | cabal-graph-9mb.14.1 | Planned in task RED/GREEN gates | Planned |
| GRAPH_CONSTRUCTION-EDGE-001 | Empty repository | cabal-graph-9mb.13.2 | Planned in task RED/GREEN gates | Planned |
| GRAPH_CONSTRUCTION-EDGE-002 | Package with no internal dependencies | cabal-graph-9mb.13.1 | Planned in task RED/GREEN gates | Planned |
| GRAPH_CONSTRUCTION-EDGE-003 | Duplicate package names | cabal-graph-9mb.13.1 | Planned in task RED/GREEN gates | Planned |
| GRAPH_CONSTRUCTION-QA-001 | Weight includes all component modules | cabal-graph-9mb.8.3, cabal-graph-9mb.6.1 | Planned in task RED/GREEN gates | Planned |
| GRAPH_CONSTRUCTION-QA-002 | Graph operates at package level | cabal-graph-9mb.8.3 | Planned in task RED/GREEN gates | Planned |
| HUB_SCORE-FR-001 | Compute hub score for a package | cabal-graph-9mb.8.4, cabal-graph-9mb.2.3 | Planned in task RED/GREEN gates | Planned |
| HUB_SCORE-FR-002 | Display hub score with fan-in and fan-out breakdown | cabal-graph-9mb.8.4, cabal-graph-9mb.2.3 | Planned in task RED/GREEN gates | Planned |
| HUB_SCORE-FR-003 | List all packages ranked by hub score | cabal-graph-9mb.8.4, cabal-graph-9mb.2.3 | Planned in task RED/GREEN gates | Planned |
| HUB_SCORE-SC-001 | Hub score computed | cabal-graph-9mb.2.3 | Planned in task RED/GREEN gates | Planned |
| HUB_SCORE-SC-002 | Pure leaf has hub score zero | cabal-graph-9mb.2.3 | Planned in task RED/GREEN gates | Planned |
| HUB_SCORE-SC-003 | Pure root has hub score zero | cabal-graph-9mb.2.3 | Planned in task RED/GREEN gates | Planned |
| HUB_SCORE-SC-004 | Breakdown displayed | cabal-graph-9mb.2.3 | Planned in task RED/GREEN gates | Planned |
| HUB_SCORE-SC-005 | All packages ranked | cabal-graph-9mb.2.3 | Planned in task RED/GREEN gates | Planned |
| HUB_SCORE-SC-006 | All zeros reported | cabal-graph-9mb.2.3 | Planned in task RED/GREEN gates | Planned |
| HUB_SCORE-EDGE-001 | All packages have hub score zero | cabal-graph-9mb.2.3 | Planned in task RED/GREEN gates | Planned |
| OUTPUT_MODES-FR-001 | Colorful terminal output by default | cabal-graph-9mb.8.2, cabal-graph-9mb.9.2 | Planned in task RED/GREEN gates | Planned |
| OUTPUT_MODES-FR-002 | No-color flag and automatic fallback | cabal-graph-9mb.8.2, cabal-graph-9mb.9.2 | Planned in task RED/GREEN gates | Planned |
| OUTPUT_MODES-FR-003 | JSON output mode | cabal-graph-9mb.8.2, cabal-graph-9mb.10.1 | Planned in task RED/GREEN gates | Planned |
| OUTPUT_MODES-FR-004 | HTML report output mode | cabal-graph-9mb.8.2, cabal-graph-9mb.7.1 | Planned in task RED/GREEN gates | Planned |
| OUTPUT_MODES-FR-005 | HTML interactivity | cabal-graph-9mb.7.1 | Planned in task RED/GREEN gates | Planned |
| OUTPUT_MODES-FR-006 | Lint mode with thresholds | cabal-graph-9mb.8.2, cabal-graph-9mb.3.1, cabal-graph-9mb.4.2 | Planned in task RED/GREEN gates | Planned |
| OUTPUT_MODES-FR-007 | Lint mode composes with delta | cabal-graph-9mb.3.1 | Planned in task RED/GREEN gates | Planned |
| OUTPUT_MODES-FR-008 | Output format flags are mutually exclusive | cabal-graph-9mb.8.2, cabal-graph-9mb.4.1 | Planned in task RED/GREEN gates | Planned |
| OUTPUT_MODES-SC-001 | Default output is colorful | cabal-graph-9mb.9.2 | Planned in task RED/GREEN gates | Planned |
| OUTPUT_MODES-SC-002 | Explicit no-color flag | cabal-graph-9mb.9.2 | Planned in task RED/GREEN gates | Planned |
| OUTPUT_MODES-SC-003 | Piped output auto-degrades | cabal-graph-9mb.9.2 | Planned in task RED/GREEN gates | Planned |
| OUTPUT_MODES-SC-004 | NO_COLOR env var respected | cabal-graph-9mb.9.2 | Planned in task RED/GREEN gates | Planned |
| OUTPUT_MODES-SC-005 | TERM=dumb respected | cabal-graph-9mb.9.2 | Planned in task RED/GREEN gates | Planned |
| OUTPUT_MODES-SC-006 | JSON output produced | cabal-graph-9mb.10.1 | Planned in task RED/GREEN gates | Planned |
| OUTPUT_MODES-SC-007 | JSON is pipe-friendly | cabal-graph-9mb.10.1 | Planned in task RED/GREEN gates | Planned |
| OUTPUT_MODES-SC-008 | Self-contained HTML produced | cabal-graph-9mb.7.1 | Planned in task RED/GREEN gates | Planned |
| OUTPUT_MODES-SC-009 | HTML has no external dependencies | cabal-graph-9mb.7.1 | Planned in task RED/GREEN gates | Planned |
| OUTPUT_MODES-SC-010 | Why-depends tree is collapsible in HTML | cabal-graph-9mb.7.1 | Planned in task RED/GREEN gates | Planned |
| OUTPUT_MODES-SC-011 | Ripple-report table is sortable in HTML | cabal-graph-9mb.7.1 | Planned in task RED/GREEN gates | Planned |
| OUTPUT_MODES-SC-012 | Lint passes when under threshold | cabal-graph-9mb.3.1 | Planned in task RED/GREEN gates | Planned |
| OUTPUT_MODES-SC-013 | Lint fails when over threshold | cabal-graph-9mb.3.1 | Planned in task RED/GREEN gates | Planned |
| OUTPUT_MODES-SC-014 | Delta lint passes when increase is small | cabal-graph-9mb.3.1 | Planned in task RED/GREEN gates | Planned |
| OUTPUT_MODES-SC-015 | Delta lint fails when increase exceeds threshold | cabal-graph-9mb.3.1 | Planned in task RED/GREEN gates | Planned |
| OUTPUT_MODES-SC-016 | Both json and html rejected | cabal-graph-9mb.4.1 | Planned in task RED/GREEN gates | Planned |
| OUTPUT_MODES-SC-017 | Deterministic output across runs | cabal-graph-9mb.9.2 | Planned in task RED/GREEN gates | Planned |
| OUTPUT_MODES-SC-018 | No-color ignored with html | cabal-graph-9mb.3.1 | Planned in task RED/GREEN gates | Planned |
| OUTPUT_MODES-SC-019 | Lint without thresholds rejected | cabal-graph-9mb.3.1 | Planned in task RED/GREEN gates | Planned |
| OUTPUT_MODES-NFR-001 | Snapshot-testable output | cabal-graph-9mb.9.2 | Planned in task RED/GREEN gates | Planned |
| OUTPUT_MODES-EDGE-001 | No-color with HTML is a no-op | cabal-graph-9mb.7.1 | Planned in task RED/GREEN gates | Planned |
| OUTPUT_MODES-EDGE-002 | Lint without thresholds | cabal-graph-9mb.3.1 | Planned in task RED/GREEN gates | Planned |
| RIPPLE_REPORT-FR-001 | Generate ranked ripple report | cabal-graph-9mb.8.4, cabal-graph-9mb.2.6 | Planned in task RED/GREEN gates | Planned |
| RIPPLE_REPORT-FR-002 | Summary statistics | cabal-graph-9mb.8.4, cabal-graph-9mb.2.6 | Planned in task RED/GREEN gates | Planned |
| RIPPLE_REPORT-SC-001 | Full report generated | cabal-graph-9mb.2.6 | Planned in task RED/GREEN gates | Planned |
| RIPPLE_REPORT-SC-002 | Highest-impact packages appear first | cabal-graph-9mb.2.6 | Planned in task RED/GREEN gates | Planned |
| RIPPLE_REPORT-SC-003 | Summary displayed | cabal-graph-9mb.2.6 | Planned in task RED/GREEN gates | Planned |
| RIPPLE_REPORT-SC-004 | Empty graph produces empty report | cabal-graph-9mb.2.6 | Planned in task RED/GREEN gates | Planned |
| RIPPLE_REPORT-SC-005 | Zero scores sorted by name | cabal-graph-9mb.2.6 | Planned in task RED/GREEN gates | Planned |
| RIPPLE_REPORT-EDGE-001 | Empty graph report | cabal-graph-9mb.2.6 | Planned in task RED/GREEN gates | Planned |
| RIPPLE_REPORT-EDGE-002 | All packages tied at zero | cabal-graph-9mb.2.6 | Planned in task RED/GREEN gates | Planned |
| RIPPLE_SCORE-FR-001 | Compute ripple score for a package | cabal-graph-9mb.8.4, cabal-graph-9mb.2.4 | Planned in task RED/GREEN gates | Planned |
| RIPPLE_SCORE-FR-002 | Display ripple score with breakdown | cabal-graph-9mb.8.4, cabal-graph-9mb.2.4 | Planned in task RED/GREEN gates | Planned |
| RIPPLE_SCORE-SC-001 | Ripple score sums blast-radius weights | cabal-graph-9mb.2.4 | Planned in task RED/GREEN gates | Planned |
| RIPPLE_SCORE-SC-002 | Leaf package has ripple score zero | cabal-graph-9mb.2.4 | Planned in task RED/GREEN gates | Planned |
| RIPPLE_SCORE-SC-003 | Score displayed with context | cabal-graph-9mb.2.4 | Planned in task RED/GREEN gates | Planned |
| RIPPLE_SCORE-SC-004 | Non-existent package produces error | cabal-graph-9mb.2.4 | Planned in task RED/GREEN gates | Planned |
| RIPPLE_SCORE-EDGE-001 | Unknown package name | cabal-graph-9mb.2.4, cabal-graph-9mb.4.2 | Planned in task RED/GREEN gates | Planned |
| WHY_DEPENDS-FR-001 | Find all dependency paths between two packages | cabal-graph-9mb.8.4, cabal-graph-9mb.2.7 | Planned in task RED/GREEN gates | Planned |
| WHY_DEPENDS-FR-002 | Display paths as a collapsible tree | cabal-graph-9mb.8.4, cabal-graph-9mb.2.7 | Planned in task RED/GREEN gates | Planned |
| WHY_DEPENDS-FR-003 | Delta mode highlights new paths | cabal-graph-9mb.2.7 | Planned in task RED/GREEN gates | Planned |
| WHY_DEPENDS-SC-001 | Single direct dependency path | cabal-graph-9mb.2.7 | Planned in task RED/GREEN gates | Planned |
| WHY_DEPENDS-SC-002 | Multiple transitive paths | cabal-graph-9mb.2.7 | Planned in task RED/GREEN gates | Planned |
| WHY_DEPENDS-SC-003 | No dependency relationship | cabal-graph-9mb.2.7 | Planned in task RED/GREEN gates | Planned |
| WHY_DEPENDS-SC-004 | Common prefix collapsed | cabal-graph-9mb.2.7 | Planned in task RED/GREEN gates | Planned |
| WHY_DEPENDS-SC-005 | New dependency path highlighted | cabal-graph-9mb.2.7 | Planned in task RED/GREEN gates | Planned |
| WHY_DEPENDS-SC-006 | Package queried against itself | cabal-graph-9mb.2.7 | Planned in task RED/GREEN gates | Planned |
| WHY_DEPENDS-SC-007 | Source package unknown | cabal-graph-9mb.2.7 | Planned in task RED/GREEN gates | Planned |
| WHY_DEPENDS-SC-008 | Too many paths truncated with notice | cabal-graph-9mb.2.7 | Planned in task RED/GREEN gates | Planned |
| WHY_DEPENDS-EDGE-001 | Self-dependency query | cabal-graph-9mb.2.7 | Planned in task RED/GREEN gates | Planned |
| WHY_DEPENDS-EDGE-002 | Unknown package in query | cabal-graph-9mb.2.7, cabal-graph-9mb.4.2 | Planned in task RED/GREEN gates | Planned |
| WHY_DEPENDS-EDGE-003 | Path explosion guard | cabal-graph-9mb.2.7 | Planned in task RED/GREEN gates | Planned |

## Spec Adherence

- [ ] All functional requirements mapped to implementation beads
- [ ] All scenario/edge/qa codes mapped to expected tests
- [ ] No orphan requirement codes in matrix

## Type Precision

- [ ] Public APIs use domain newtypes instead of raw primitives
- [ ] Illegal states are unrepresentable in exported types
- [ ] Partial functions and hidden fallback defaults are avoided

## Constitution Adherence

- [ ] TDD flow preserved for each implementation task
- [ ] No implementation started without prior failing test
- [ ] Smart constructors and minimal exports enforced

## Code Quality

- [ ] Module boundaries match design and responsibilities
- [ ] Error messages and failure modes are explicit and actionable
- [ ] Output ordering and serialization are deterministic

## Build/Test/Lint Gates

- [ ] `nix develop -c cabal build all`
- [ ] `nix develop -c cabal test`
- [ ] `nix flake check`
- [ ] Bench budget checks satisfied (`cabal bench`)

## Polish Items

- [ ] Finalize matrix Test(s) column with concrete test identifiers
- [ ] Update matrix statuses from Planned to Pass/Fail/Partial
- [ ] Validate trace coverage with openspec trace validator before archive

## Post-Implementation (Phase 2)

### Bead Execution Summary

- Completed: TBD
- Remaining: TBD
- Blocked: TBD

### Discovered Work

#### Promoted to Spec

- None yet

#### Deferred

- None yet
