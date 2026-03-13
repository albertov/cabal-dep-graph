<!-- Task Decomposition — PLANNING ARTIFACT
     Beads are created from this structure during review Phase 1.
     Each task = exactly 2 commits (RED + GREEN).
     Group tasks into phases. Order by dependency (topological).
     Reference spec codes (<CAP>-FR-xxx, <CAP>-SC-xxx) for traceability.
-->

**PLANNING ARTIFACT.** Beads (source of truth) are created from this structure during review Phase 1, after approval.

## 1. Project Scaffolding

- [ ] 1.1 Initialize cabal project with nix flake (GRAPH_CONSTRUCTION-NFR-002)
  WHERE: `cabal-dep-graph.cabal`, `flake.nix`, `nix/devshell.nix`, `nix/checks.nix`, `cabal.project`
  WHAT: Scaffold cabal project with library + executable + test-suite + benchmark components. Hermetic nix flake with haskell.nix, shellFor devshell, treefmt-nix. Enable `StrictData`, `BangPatterns`, `OverloadedStrings`, `QuasiQuotes`.
  WHY: Foundation for all subsequent work. Matches openapi-codegen pattern.
  RED: `nix develop` enters shell, `cabal build` compiles empty lib/exe/test, `cabal test` runs empty hspec suite
  GREEN: Scaffold files with minimal Main.hs, empty Spec.hs, flake.nix with all nix infra
  GATE: `nix develop -c cabal build all && nix develop -c cabal test && nix flake check`

- [ ] 1.2 Create test fixture repos (GRAPH_CONSTRUCTION-SC-006, GRAPH_CONSTRUCTION-SC-007, GRAPH_CONSTRUCTION-SC-008, GRAPH_CONSTRUCTION-SC-009, GRAPH_CONSTRUCTION-SC-010, GRAPH_CONSTRUCTION-SC-011, GRAPH_CONSTRUCTION-SC-012, GRAPH_CONSTRUCTION-SC-013, GRAPH_CONSTRUCTION-SC-014)
  WHERE: `test/fixtures/`
  WHAT: Synthetic mono-repos with known dependency structures: chain (A→B→C→D), star (A→{B,C,D}), diamond (A→{B,C}→D), isolated nodes, empty repo. Each fixture is a directory of valid `.cabal` files checked into the test suite.
  WHY: All acceptance and snapshot tests need deterministic fixture data
  RED: Test that fixture directories exist and contain expected `.cabal` files
  GREEN: Create fixture `.cabal` files with controlled dependencies and module counts
  GATE: `cabal test`

## 2. Domain Types

- [ ] 2.1 Define core newtypes: Rev, CommitSHA, PackageName, ModuleCount (GRAPH_CONSTRUCTION-FR-001, GRAPH_CONSTRUCTION-FR-003, GRAPH_CONSTRUCTION-FR-006)
  WHERE: `src/CabalDepGraph/Types.hs`
  WHAT: Newtypes for Rev, CommitSHA, PackageName, ModuleCount with smart constructors. Export types but not constructors (except via smart constructors).
  WHY: Typed domain per data-model. Make illegal states unrepresentable.
  RED: Test smart constructor validation: mkCommitSHA rejects non-hex, ModuleCount clamps to 0
  GREEN: Implement newtypes with validation
  GATE: `cabal build && cabal test`

- [ ] 2.2 Define PackageInfo and parse boundary types (GRAPH_CONSTRUCTION-FR-003, GRAPH_CONSTRUCTION-FR-004, GRAPH_CONSTRUCTION-FR-006, GRAPH_CONSTRUCTION-QA-001, GRAPH_CONSTRUCTION-QA-002)
  WHERE: `src/CabalDepGraph/Types.hs`
  WHAT: PackageInfo strict record (piName, piPath, piDependencies, piModuleCount). ParseError type.
  WHY: Core parse-don't-validate product. All downstream code works with this, never raw cabal data.
  RED: Test PackageInfo construction; verify all fields are strict
  GREEN: Implement record with strict fields
  GATE: `cabal build && cabal test`

- [ ] 2.3 Define score and result types (BLAST_RADIUS-FR-001, BLAST_RADIUS-FR-002, WHY_DEPENDS-FR-001, WHY_DEPENDS-FR-002, DEP_WEIGHT-FR-001, DEP_WEIGHT-FR-002, DEPTH-FR-001, DEPTH-FR-002, HUB_SCORE-FR-001, HUB_SCORE-FR-002, HUB_SCORE-FR-003, RIPPLE_SCORE-FR-001, RIPPLE_SCORE-FR-002, RIPPLE_REPORT-FR-001, RIPPLE_REPORT-FR-002)
  WHERE: `src/CabalDepGraph/Score/Types.hs`
  WHAT: RippleScore newtype. BlastRadiusResult, WhyDependsResult, DepWeightResult, DepthResult, HubScoreResult, RippleScoreResult, RippleReportResult, RippleReportRow, ReportSummary — all strict records per data-model.
  WHY: Every query returns a typed result. TDD anchor — tests written against these types.
  RED: Test construction and derived invariants (e.g., brCount == Set.size brPackages)
  GREEN: Implement all result types
  GATE: `cabal build && cabal test`

- [ ] 2.4 Define delta, evolution, output, lint, and error types (DELTA_MODE-FR-001, DELTA_MODE-FR-002, DELTA_MODE-FR-003, DELTA_MODE-FR-004, DELTA_MODE-FR-005, EVOLUTION_MODE-FR-001, EVOLUTION_MODE-FR-004, EVOLUTION_MODE-FR-005, OUTPUT_MODES-FR-001, OUTPUT_MODES-FR-002, OUTPUT_MODES-FR-003, OUTPUT_MODES-FR-004, OUTPUT_MODES-FR-006, OUTPUT_MODES-FR-008)
  WHERE: `src/CabalDepGraph/Types.hs`, `src/CabalDepGraph/Output/Types.hs`
  WHAT: DeltaRange (3-variant sum), Delta a (functor), DeltaAnnotation (4-variant enum), EvolutionRange, EvolutionPoint a (functor), OutputFormat (3-variant sum), ColorMode (3-variant enum), LintConfig, LintViolation, AppError (9-variant sum).
  WHY: Complete type vocabulary before implementation
  RED: Test DeltaRange/OutputFormat pattern matching is exhaustive; test Delta/EvolutionPoint Functor laws
  GREEN: Implement all types
  GATE: `cabal build && cabal test`

## 3. Git Interface

- [ ] 3.1 Define GitOps service record and production implementation (GRAPH_CONSTRUCTION-FR-001, GRAPH_CONSTRUCTION-FR-002, GRAPH_CONSTRUCTION-SC-004, GRAPH_CONSTRUCTION-SC-005, GRAPH_CONSTRUCTION-NFR-001)
  WHERE: `src/CabalDepGraph/Git.hs`
  WHAT: GitOps record with listFiles, readFile, mergeBase, logCabalCommits. Production mkGitOps using shelly proc. All git interaction through this boundary.
  WHY: D-4 — service record DI for testability. shelly proc per requirements.
  RED: Test against a real git repo (the project's own repo): listFiles returns files, readFile returns content matching `git show`
  GREEN: Implement mkGitOps with shelly proc calls
  GATE: `cabal build && cabal test`

- [ ] 3.2 Define mock GitOps for testing (GRAPH_CONSTRUCTION-FR-001, GRAPH_CONSTRUCTION-FR-002)
  WHERE: `test/CabalDepGraph/Git/Mock.hs`
  WHAT: mockGitOps :: Map (Rev, FilePath) ByteString -> GitOps (Either GitError). Pure mock for unit tests.
  WHY: Tests need deterministic git interaction without real repos
  RED: Test mockGitOps returns expected values for known inputs
  GREEN: Implement mock using Map lookup
  GATE: `cabal build && cabal test`

## 4. Cabal Parsing

- [ ] 4.1 Implement parseCabalFile (GRAPH_CONSTRUCTION-FR-003, GRAPH_CONSTRUCTION-FR-004, GRAPH_CONSTRUCTION-FR-006, GRAPH_CONSTRUCTION-SC-006, GRAPH_CONSTRUCTION-SC-007, GRAPH_CONSTRUCTION-SC-008, GRAPH_CONSTRUCTION-SC-009, GRAPH_CONSTRUCTION-SC-010, GRAPH_CONSTRUCTION-SC-013, GRAPH_CONSTRUCTION-SC-014, GRAPH_CONSTRUCTION-QA-001)
  WHERE: `src/CabalDepGraph/Cabal/Parse.hs`
  WHAT: parseCabalFile :: FilePath -> ByteString -> Either ParseError PackageInfo. Uses parseGenericPackageDescription, ignoreConditions for deps, exposedModules + otherModules for weight. Counts ALL component modules (GRAPH_CONSTRUCTION-QA-001).
  WHY: Parse-don't-validate boundary (D-5). Core of the ingest pipeline.
  RED: Test against fixture cabal files: correct package name, dependency set, module count. Test malformed input returns ParseError (GRAPH_CONSTRUCTION-SC-007). Test conditional deps included (GRAPH_CONSTRUCTION-SC-009). Test all component types extracted (GRAPH_CONSTRUCTION-SC-008, GRAPH_CONSTRUCTION-SC-010). Test module counts (GRAPH_CONSTRUCTION-SC-013, GRAPH_CONSTRUCTION-SC-014).
  GREEN: Implement using Cabal-syntax API
  GATE: `cabal build && cabal test`

## 5. Graph Construction

- [ ] 5.1 Implement buildGraph (GRAPH_CONSTRUCTION-FR-005, GRAPH_CONSTRUCTION-SC-011, GRAPH_CONSTRUCTION-SC-012, GRAPH_CONSTRUCTION-EDGE-002, GRAPH_CONSTRUCTION-EDGE-003, GRAPH_CONSTRUCTION-SC-017, GRAPH_CONSTRUCTION-SC-018)
  WHERE: `src/CabalDepGraph/Graph/Build.hs`
  WHAT: buildGraph :: [PackageInfo] -> Either DuplicatePackageError DepGraph. Uses Data.Graph.graphFromEdges + transposeG. Filters to internal deps only. Pre-computes reverse graph.
  WHY: Core graph construction (D-3). All queries operate on DepGraph.
  RED: Test: internal deps create edges (GRAPH_CONSTRUCTION-SC-011), external deps excluded (GRAPH_CONSTRUCTION-SC-012), isolated nodes included (GRAPH_CONSTRUCTION-SC-017, GRAPH_CONSTRUCTION-EDGE-002), duplicate names error (GRAPH_CONSTRUCTION-SC-018, GRAPH_CONSTRUCTION-EDGE-003). Test reverse graph is transpose of forward.
  GREEN: Implement using Data.Graph
  GATE: `cabal build && cabal test`

- [ ] 5.2 Implement full ingest pipeline: git → parse → graph (GRAPH_CONSTRUCTION-FR-001, GRAPH_CONSTRUCTION-FR-002, GRAPH_CONSTRUCTION-FR-003, GRAPH_CONSTRUCTION-FR-004, GRAPH_CONSTRUCTION-FR-005, GRAPH_CONSTRUCTION-FR-006, GRAPH_CONSTRUCTION-SC-001, GRAPH_CONSTRUCTION-SC-002, GRAPH_CONSTRUCTION-SC-003, GRAPH_CONSTRUCTION-SC-015, GRAPH_CONSTRUCTION-SC-016, GRAPH_CONSTRUCTION-EDGE-001, GRAPH_CONSTRUCTION-NFR-001)
  WHERE: `src/CabalDepGraph/Graph/Build.hs`
  WHAT: buildGraphFromGit :: GitOps m -> Rev -> m (Either AppError DepGraph). Combines listFiles → filter .cabal → readFile → parseCabalFile → buildGraph. Single ls-tree call for discovery (GRAPH_CONSTRUCTION-NFR-001).
  WHY: End-to-end ingest pipeline. Uses mock GitOps for testing.
  RED: Test with mock GitOps against fixture data. Test empty repo returns empty graph (GRAPH_CONSTRUCTION-SC-016, GRAPH_CONSTRUCTION-EDGE-001). Test at HEAD (GRAPH_CONSTRUCTION-SC-001) and specific rev (GRAPH_CONSTRUCTION-SC-002). Test non-cabal filtered (GRAPH_CONSTRUCTION-SC-003). Test single ls-tree call (GRAPH_CONSTRUCTION-SC-015).
  GREEN: Implement pipeline composition
  GATE: `cabal build && cabal test`

## 6. Graph Queries

- [ ] 6.1 Implement blastRadius (BLAST_RADIUS-FR-001, BLAST_RADIUS-FR-002, BLAST_RADIUS-SC-001, BLAST_RADIUS-SC-002, BLAST_RADIUS-SC-003, BLAST_RADIUS-SC-004, BLAST_RADIUS-SC-005, BLAST_RADIUS-SC-006, BLAST_RADIUS-SC-007, BLAST_RADIUS-EDGE-001, BLAST_RADIUS-EDGE-002, BLAST_RADIUS-EDGE-003)
  WHERE: `src/CabalDepGraph/Graph/Query.hs`
  WHAT: blastRadius :: DepGraph -> PackageName -> Either UnknownPackageError BlastRadiusResult. Uses transposeG + reachable on reverse graph.
  WHY: Core query — transitive reverse dependents
  RED: Test direct dependents (BLAST_RADIUS-SC-001), transitive (BLAST_RADIUS-SC-002), self excluded (BLAST_RADIUS-SC-003), count correct (BLAST_RADIUS-SC-004), leaf empty (BLAST_RADIUS-SC-005, BLAST_RADIUS-EDGE-001), root is everything (BLAST_RADIUS-SC-006, BLAST_RADIUS-EDGE-002), unknown package errors (BLAST_RADIUS-SC-007, BLAST_RADIUS-EDGE-003).
  GREEN: Implement using reachable on dgReverse
  GATE: `cabal build && cabal test`

- [ ] 6.2 Implement depWeight (DEP_WEIGHT-FR-001, DEP_WEIGHT-FR-002, DEP_WEIGHT-SC-001, DEP_WEIGHT-SC-002, DEP_WEIGHT-SC-003, DEP_WEIGHT-SC-004, DEP_WEIGHT-SC-005, DEP_WEIGHT-SC-006, DEP_WEIGHT-EDGE-001, DEP_WEIGHT-EDGE-002)
  WHERE: `src/CabalDepGraph/Graph/Query.hs`
  WHAT: depWeight :: DepGraph -> PackageName -> Either UnknownPackageError DepWeightResult. Sum of module counts in transitive dependency closure.
  WHY: Measures how heavy a package is to depend on
  RED: Test direct deps (DEP_WEIGHT-SC-001), transitive (DEP_WEIGHT-SC-002), shared counted once (DEP_WEIGHT-SC-003), breakdown (DEP_WEIGHT-SC-004), isolated self-weight (DEP_WEIGHT-SC-005, DEP_WEIGHT-EDGE-001), unknown error (DEP_WEIGHT-SC-006, DEP_WEIGHT-EDGE-002).
  GREEN: Implement using reachable on dgForward
  GATE: `cabal build && cabal test`

- [ ] 6.3 Implement depth (DEPTH-FR-001, DEPTH-FR-002, DEPTH-SC-001, DEPTH-SC-002, DEPTH-SC-003, DEPTH-SC-004, DEPTH-SC-005, DEPTH-EDGE-001, DEPTH-EDGE-002)
  WHERE: `src/CabalDepGraph/Graph/Query.hs`
  WHAT: depth :: DepGraph -> Maybe PackageName -> Either UnknownPackageError DepthResult. Longest path via topological sort + DP.
  WHY: Critical path length — build serialization pressure
  RED: Test linear chain (DEPTH-SC-001), multiple paths longest wins (DEPTH-SC-002), per-package (DEPTH-SC-003), single node zero (DEPTH-SC-004, DEPTH-EDGE-001), tie-breaking deterministic (DEPTH-SC-005, DEPTH-EDGE-002).
  GREEN: Implement via topSort + DP longest path
  GATE: `cabal build && cabal test`

- [ ] 6.4 Implement hubScore (HUB_SCORE-FR-001, HUB_SCORE-FR-002, HUB_SCORE-FR-003, HUB_SCORE-SC-001, HUB_SCORE-SC-002, HUB_SCORE-SC-003, HUB_SCORE-SC-004, HUB_SCORE-SC-005, HUB_SCORE-SC-006, HUB_SCORE-EDGE-001)
  WHERE: `src/CabalDepGraph/Graph/Query.hs`
  WHAT: hubScore :: DepGraph -> Maybe PackageName -> Either UnknownPackageError HubScoreResult. Fan-in × fan-out from direct edges.
  WHY: Coupling bottleneck detection
  RED: Test score computed (HUB_SCORE-SC-001), leaf zero (HUB_SCORE-SC-002), root zero (HUB_SCORE-SC-003), breakdown (HUB_SCORE-SC-004), ranked list (HUB_SCORE-SC-005), all zeros (HUB_SCORE-SC-006, HUB_SCORE-EDGE-001).
  GREEN: Implement using direct edge counts from forward and reverse graphs
  GATE: `cabal build && cabal test`

- [ ] 6.5 Implement rippleScore (RIPPLE_SCORE-FR-001, RIPPLE_SCORE-FR-002, RIPPLE_SCORE-SC-001, RIPPLE_SCORE-SC-002, RIPPLE_SCORE-SC-003, RIPPLE_SCORE-SC-004, RIPPLE_SCORE-EDGE-001)
  WHERE: `src/CabalDepGraph/Graph/Query.hs`
  WHAT: rippleScore :: DepGraph -> PackageName -> Either UnknownPackageError RippleScoreResult. Sum of blast-radius package weights.
  WHY: Aggregate rebuild cost metric
  RED: Test score sums weights (RIPPLE_SCORE-SC-001), leaf zero (RIPPLE_SCORE-SC-002, RIPPLE_SCORE-EDGE-001), breakdown (RIPPLE_SCORE-SC-003), unknown error (RIPPLE_SCORE-SC-004).
  GREEN: Implement composing blastRadius + module count lookup
  GATE: `cabal build && cabal test`

- [ ] 6.6 Implement rippleReport (RIPPLE_REPORT-FR-001, RIPPLE_REPORT-FR-002, RIPPLE_REPORT-SC-001, RIPPLE_REPORT-SC-002, RIPPLE_REPORT-SC-003, RIPPLE_REPORT-SC-004, RIPPLE_REPORT-SC-005, RIPPLE_REPORT-EDGE-001, RIPPLE_REPORT-EDGE-002)
  WHERE: `src/CabalDepGraph/Report/RippleReport.hs`
  WHAT: rippleReport :: DepGraph -> RippleReportResult. Ranked table of all packages + summary stats.
  WHY: Top-level health dashboard
  RED: Test full report (RIPPLE_REPORT-SC-001), sorted descending (RIPPLE_REPORT-SC-002), summary correct (RIPPLE_REPORT-SC-003), empty graph (RIPPLE_REPORT-SC-004, RIPPLE_REPORT-EDGE-001), zero ties sorted by name (RIPPLE_REPORT-SC-005, RIPPLE_REPORT-EDGE-002).
  GREEN: Implement composing all per-package queries
  GATE: `cabal build && cabal test`

- [ ] 6.7 Implement whyDepends (WHY_DEPENDS-FR-001, WHY_DEPENDS-FR-002, WHY_DEPENDS-FR-003, WHY_DEPENDS-SC-001, WHY_DEPENDS-SC-002, WHY_DEPENDS-SC-003, WHY_DEPENDS-SC-004, WHY_DEPENDS-SC-005, WHY_DEPENDS-SC-006, WHY_DEPENDS-SC-007, WHY_DEPENDS-SC-008, WHY_DEPENDS-EDGE-001, WHY_DEPENDS-EDGE-002, WHY_DEPENDS-EDGE-003)
  WHERE: `src/CabalDepGraph/Graph/Paths.hs`
  WHAT: whyDepends :: DepGraph -> PackageName -> PackageName -> PathLimit -> Either UnknownPackageError WhyDependsResult. All paths via DFS with path accumulation. Collapsible tree via common prefix folding.
  WHY: Diagnostic — explains dependency relationships
  RED: Test single path (WHY_DEPENDS-SC-001), multiple paths (WHY_DEPENDS-SC-002), no dependency (WHY_DEPENDS-SC-003), common prefix collapsed (WHY_DEPENDS-SC-004), new paths in delta (WHY_DEPENDS-SC-005), self-query (WHY_DEPENDS-SC-006, WHY_DEPENDS-EDGE-001), unknown package (WHY_DEPENDS-SC-007, WHY_DEPENDS-EDGE-002), truncation at limit (WHY_DEPENDS-SC-008, WHY_DEPENDS-EDGE-003).
  GREEN: Implement DFS all-paths with limit, tree construction
  GATE: `cabal build && cabal test`

## 7. Delta Mode

- [ ] 7.1 Implement withDelta combinator (DELTA_MODE-FR-001, DELTA_MODE-FR-002, DELTA_MODE-FR-003, DELTA_MODE-FR-004, DELTA_MODE-FR-005, DELTA_MODE-SC-001, DELTA_MODE-SC-002, DELTA_MODE-SC-003, DELTA_MODE-SC-004, DELTA_MODE-SC-005, DELTA_MODE-SC-006, DELTA_MODE-SC-010, DELTA_MODE-SC-011, DELTA_MODE-SC-012, DELTA_MODE-SC-013, DELTA_MODE-SC-014, DELTA_MODE-EDGE-001, DELTA_MODE-EDGE-002, DELTA_MODE-EDGE-003, DELTA_MODE-QA-001, DELTA_MODE-QA-002)
  WHERE: `src/CabalDepGraph/Graph/Delta.hs`
  WHAT: withDelta :: GitOps IO -> DeltaRange -> (DepGraph -> a) -> IO (Delta a). Auto-detect base branch (try main then master, DELTA_MODE-QA-001). Rev resolution for all three DeltaRange variants.
  WHY: Cross-cutting delta combinator (D-7). Two-graph comparison without per-command duplication.
  RED: Test default delta uses merge-base (DELTA_MODE-SC-003), master fallback (DELTA_MODE-SC-013), no base error (DELTA_MODE-SC-014), explicit base (DELTA_MODE-SC-004), explicit range (DELTA_MODE-SC-005), revspec syntax (DELTA_MODE-SC-006), bad rev error (DELTA_MODE-SC-010, DELTA_MODE-EDGE-001), same rev no changes (DELTA_MODE-SC-011, DELTA_MODE-EDGE-002), on main branch (DELTA_MODE-SC-012, DELTA_MODE-EDGE-003). Test on all commands (DELTA_MODE-SC-001, DELTA_MODE-SC-002).
  GREEN: Implement rev resolution + dual graph construction
  GATE: `cabal build && cabal test`

- [ ] 7.2 Implement DeltaAnnotation computation (DELTA_MODE-FR-005, DELTA_MODE-SC-007, DELTA_MODE-SC-008, DELTA_MODE-SC-009)
  WHERE: `src/CabalDepGraph/Graph/Delta.hs`
  WHAT: Functions to compute NEW/REMOVED/CHANGED/UNCHANGED annotations by diffing base and head results.
  WHY: Delta output needs per-item annotations
  RED: Test new package annotated (DELTA_MODE-SC-007), removed annotated (DELTA_MODE-SC-008), changed with delta value (DELTA_MODE-SC-009).
  GREEN: Implement set/map diffing for annotations
  GATE: `cabal build && cabal test`

## 8. Evolution Mode

- [ ] 8.1 Implement withEvolution combinator (EVOLUTION_MODE-FR-001, EVOLUTION_MODE-FR-002, EVOLUTION_MODE-FR-003, EVOLUTION_MODE-FR-007, EVOLUTION_MODE-FR-008, EVOLUTION_MODE-SC-001, EVOLUTION_MODE-SC-002, EVOLUTION_MODE-SC-003, EVOLUTION_MODE-SC-004, EVOLUTION_MODE-SC-005, EVOLUTION_MODE-SC-006, EVOLUTION_MODE-SC-010, EVOLUTION_MODE-SC-011, EVOLUTION_MODE-SC-012, EVOLUTION_MODE-SC-013, EVOLUTION_MODE-SC-014, EVOLUTION_MODE-SC-015, EVOLUTION_MODE-SC-018, EVOLUTION_MODE-EDGE-001, EVOLUTION_MODE-EDGE-002, EVOLUTION_MODE-EDGE-004, EVOLUTION_MODE-NFR-001)
  WHERE: `src/CabalDepGraph/Graph/Evolution.hs`
  WHAT: withEvolution :: GitOps IO -> EvolutionRange -> (DepGraph -> a) -> IO [EvolutionPoint a]. Stateless strict fold — build graph per commit, compute metrics, discard graph. Uses logCabalCommits for filtering. Progress to stderr for >10 commits.
  WHY: Time-series combinator (D-12). Constant graph memory via stateless fold.
  RED: Test cabal-only filtering (EVOLUTION_MODE-SC-004, EVOLUTION_MODE-SC-005), all commits evaluated (EVOLUTION_MODE-SC-006), mutual exclusivity with delta rejected (EVOLUTION_MODE-SC-010), progress to stderr (EVOLUTION_MODE-SC-011, EVOLUTION_MODE-SC-012), constant memory (EVOLUTION_MODE-SC-013, EVOLUTION_MODE-NFR-001), empty range (EVOLUTION_MODE-SC-014, EVOLUTION_MODE-EDGE-001), single commit (EVOLUTION_MODE-SC-015, EVOLUTION_MODE-EDGE-002), bad rev (EVOLUTION_MODE-SC-018, EVOLUTION_MODE-EDGE-004). Test metric commands accepted (EVOLUTION_MODE-SC-001, EVOLUTION_MODE-SC-002), why-depends rejected (EVOLUTION_MODE-SC-003).
  GREEN: Implement strict fold with git log commit enumeration
  GATE: `cabal build && cabal test`

- [ ] 8.2 Handle packages appearing/disappearing mid-range (EVOLUTION_MODE-EDGE-003, EVOLUTION_MODE-SC-016, EVOLUTION_MODE-SC-017)
  WHERE: `src/CabalDepGraph/Graph/Evolution.hs`
  WHAT: EvolutionPoint values handle absent packages — packages not present at a commit produce no data point for that package at that commit.
  WHY: Packages get added/removed over time
  RED: Test package added mid-range (EVOLUTION_MODE-SC-016), package removed mid-range (EVOLUTION_MODE-SC-017).
  GREEN: Implement absent-aware metric collection
  GATE: `cabal build && cabal test`

## 9. Output — Terminal

- [ ] 9.1 Implement terminal renderers for all result types (OUTPUT_MODES-FR-001, OUTPUT_MODES-FR-002, OUTPUT_MODES-SC-001, OUTPUT_MODES-SC-002, OUTPUT_MODES-SC-003, OUTPUT_MODES-SC-004, OUTPUT_MODES-SC-005, OUTPUT_MODES-SC-017, OUTPUT_MODES-NFR-001)
  WHERE: `src/CabalDepGraph/Output/Terminal.hs`
  WHAT: Renderable instances for BlastRadiusResult, WhyDependsResult, DepWeightResult, DepthResult, HubScoreResult, RippleScoreResult, RippleReportResult. ANSI colors, Unicode box-drawing, sparklines. ColorMode-aware (Color/NoColor/Auto). Auto-detection: isatty + NO_COLOR + TERM=dumb.
  WHY: Beautiful terminal output is a first-class requirement
  RED: Snapshot tests (hspec-golden) for each result type in no-color mode. Test auto-detection: piped output has no ANSI (OUTPUT_MODES-SC-003), NO_COLOR respected (OUTPUT_MODES-SC-004), TERM=dumb respected (OUTPUT_MODES-SC-005). Test deterministic output (OUTPUT_MODES-SC-017, OUTPUT_MODES-NFR-001).
  GREEN: Implement renderers with ANSI + Unicode. Use neat-interpolation for templates.
  GATE: `cabal build && cabal test && UPDATE_GOLDEN=1 cabal test` (first run to create golden files)

- [ ] 9.2 Implement terminal renderers for Delta and Evolution wrappers (DELTA_MODE-FR-005, EVOLUTION_MODE-FR-004, EVOLUTION_MODE-SC-007)
  WHERE: `src/CabalDepGraph/Output/Terminal.hs`
  WHAT: Renderable instances for Delta a and [EvolutionPoint a]. Delta: NEW/REMOVED/CHANGED/UNCHANGED annotations with color coding. Evolution: sparkline table with start/end/change columns (EVOLUTION_MODE-SC-007).
  WHY: Delta and evolution need specialized terminal formatting
  RED: Snapshot tests for delta-annotated output and evolution sparkline tables
  GREEN: Implement delta annotation rendering and sparkline generation
  GATE: `cabal build && cabal test`

## 10. Output — JSON

- [ ] 10.1 Implement JSON renderers for all result types (OUTPUT_MODES-FR-003, OUTPUT_MODES-SC-006, OUTPUT_MODES-SC-007, EVOLUTION_MODE-FR-005, EVOLUTION_MODE-SC-008)
  WHERE: `src/CabalDepGraph/Output/Json.hs`
  WHAT: Renderable renderJson for all result types, Delta a, and [EvolutionPoint a]. Uses aeson. Stable JSON schema. Evolution: full time-series array (EVOLUTION_MODE-SC-008).
  WHY: Machine-readable output for scripting and metrics pipelines
  RED: Snapshot tests (hspec-golden) for JSON output of each command. Test JSON is valid (OUTPUT_MODES-SC-006) and jq-parseable (OUTPUT_MODES-SC-007).
  GREEN: Implement aeson ToJSON instances or manual Value construction
  GATE: `cabal build && cabal test`

## 11. Output — HTML

- [ ] 11.1 Implement HTML renderers for all result types (OUTPUT_MODES-FR-004, OUTPUT_MODES-FR-005, OUTPUT_MODES-SC-008, OUTPUT_MODES-SC-009, OUTPUT_MODES-SC-010, OUTPUT_MODES-SC-011, OUTPUT_MODES-EDGE-001, EVOLUTION_MODE-FR-006, EVOLUTION_MODE-SC-009)
  WHERE: `src/CabalDepGraph/Output/Html.hs`
  WHAT: Self-contained single-file HTML reports using neat-interpolation. All CSS/JS inlined. Interactive: collapsible trees for why-depends (OUTPUT_MODES-SC-010), sortable tables for ripple-report (OUTPUT_MODES-SC-011), hover tooltips. Evolution: interactive line charts (EVOLUTION_MODE-SC-009). No external dependencies (OUTPUT_MODES-SC-009). --no-color is a no-op with --html (OUTPUT_MODES-EDGE-001).
  WHY: Stunning reports for Jenkins artifacts
  RED: Test HTML output is valid (parseable), self-contained (no external refs) (OUTPUT_MODES-SC-008, OUTPUT_MODES-SC-009).
  GREEN: Implement HTML templates with neat-interpolation. Inline minimal JS for interactivity.
  GATE: `cabal build && cabal test`

## 12. Lint Mode

- [ ] 12.1 Implement checkLint and checkLintDelta (OUTPUT_MODES-FR-006, OUTPUT_MODES-FR-007, OUTPUT_MODES-SC-012, OUTPUT_MODES-SC-013, OUTPUT_MODES-SC-014, OUTPUT_MODES-SC-015, OUTPUT_MODES-SC-018, OUTPUT_MODES-SC-019, OUTPUT_MODES-EDGE-002)
  WHERE: `src/CabalDepGraph/Lint.hs`
  WHAT: checkLint :: LintConfig -> RippleReportResult -> [LintViolation]. checkLintDelta :: LintConfig -> Delta RippleReportResult -> [LintViolation]. Threshold checking for absolute values and delta increases.
  WHY: CI lint gate — exit non-zero on violations
  RED: Test passes under threshold (OUTPUT_MODES-SC-012), fails over (OUTPUT_MODES-SC-013), delta passes (OUTPUT_MODES-SC-014), delta fails (OUTPUT_MODES-SC-015), --no-color ignored with html (OUTPUT_MODES-SC-018), lint without thresholds rejected (OUTPUT_MODES-SC-019, OUTPUT_MODES-EDGE-002).
  GREEN: Implement threshold comparison and violation collection
  GATE: `cabal build && cabal test`

## 13. CLI

- [ ] 13.1 Implement optparse-applicative CLI parser (OUTPUT_MODES-FR-008, OUTPUT_MODES-SC-016, DELTA_MODE-FR-001, DELTA_MODE-FR-002, DELTA_MODE-FR-003, DELTA_MODE-FR-004, EVOLUTION_MODE-FR-001, EVOLUTION_MODE-FR-007, EVOLUTION_MODE-SC-010)
  WHERE: `app/Main.hs`
  WHAT: Full CLI parser: subcommands (blast-radius, why-depends, dep-weight, depth, hub-score, ripple-score, ripple-report), cross-cutting flags (--delta, --evolution, --json, --html, --no-color, --lint + --max-*). Mutual exclusivity enforced: --json/--html (OUTPUT_MODES-SC-016), --delta/--evolution (EVOLUTION_MODE-SC-010).
  WHY: Thin CLI shell (D-1) — just parsing and dispatching to library
  RED: Test parse success for all subcommands + flag combos. Test mutual exclusivity errors.
  GREEN: Implement optparse-applicative parser
  GATE: `cabal build && cabal test`

- [ ] 13.2 Implement CLI dispatch and exit code logic (OUTPUT_MODES-FR-006, BLAST_RADIUS-EDGE-003, DEP_WEIGHT-EDGE-002, RIPPLE_SCORE-EDGE-001, WHY_DEPENDS-EDGE-002)
  WHERE: `app/Main.hs`
  WHAT: Wire CLI parsed args → library calls → output rendering → exit code. Error handling: unknown package → exit 1 with message + suggestions (BLAST_RADIUS-EDGE-003). Lint violations → exit non-zero.
  WHY: End-to-end integration of all components
  RED: Integration tests: run cabal-dep-graph against fixture repos (via shelly or process), verify output and exit codes for each command.
  GREEN: Implement dispatch logic
  GATE: `cabal build && cabal test`

## 14. Property Tests

- [ ] 14.1 Implement QuickCheck property tests for graph query laws (GRAPH_CONSTRUCTION-NFR-002, GRAPH_CONSTRUCTION-SC-019, GRAPH_CONSTRUCTION-SC-020, GRAPH_CONSTRUCTION-SC-021, GRAPH_CONSTRUCTION-NFR-003)
  WHERE: `test/CabalDepGraph/Graph/PropertySpec.hs`
  WHAT: Properties: blast-radius of leaf is empty, blast-radius of root is everything, dep-weight is monotonic with added edges, ripple-score >= 0, hub-score of leaf or root is 0, depth <= number of packages - 1. Arbitrary instance for DepGraph (generate random DAGs). Verify no thunk accumulation (GRAPH_CONSTRUCTION-SC-021, GRAPH_CONSTRUCTION-NFR-003).
  WHY: Algebraic laws prove correctness beyond example-based tests
  RED: Write properties; some may fail initially if Arbitrary instance is wrong
  GREEN: Fix Arbitrary instance and verify all properties pass
  GATE: `cabal build && cabal test`

## 15. Benchmarks

- [ ] 15.1 Implement criterion benchmarks (GRAPH_CONSTRUCTION-NFR-002, GRAPH_CONSTRUCTION-NFR-003, GRAPH_CONSTRUCTION-SC-019, GRAPH_CONSTRUCTION-SC-020)
  WHERE: `bench/Main.hs`, `bench/Fixtures.hs`
  WHAT: Criterion benchmarks for graph construction and all queries on synthetic fixtures of 10, 50, 200, 500 packages. Verify linear scaling (GRAPH_CONSTRUCTION-SC-019). Verify memory proportional (GRAPH_CONSTRUCTION-SC-020).
  WHY: Detect space leaks, quadratic algorithms, and performance regressions
  RED: Benchmark suite compiles and runs (initial baseline)
  GREEN: Generate synthetic fixtures programmatically. Benchmark all operations.
  GATE: `cabal build && cabal bench`

## Dependency Order

| Layer | Tasks | Can Parallel? |
|-------|-------|---------------|
| 0 | 1.1 (scaffolding) | no |
| 1 | 1.2 (fixtures), 2.1 (core types) | yes |
| 2 | 2.2 (PackageInfo), 2.3 (result types), 2.4 (delta/output types) | yes |
| 3 | 3.1 (GitOps prod), 3.2 (GitOps mock) | yes |
| 4 | 4.1 (cabal parsing) | no |
| 5 | 5.1 (buildGraph) | no |
| 6 | 5.2 (full ingest pipeline) | no |
| 7 | 6.1-6.7 (all queries) | yes |
| 8 | 7.1-7.2 (delta mode) | yes (after 6.x) |
| 9 | 8.1-8.2 (evolution mode) | yes (after 6.x) |
| 10 | 9.1-9.2 (terminal output), 10.1 (JSON output), 11.1 (HTML output) | yes (after 6.x) |
| 11 | 12.1 (lint mode) | after 10.1 |
| 12 | 13.1 (CLI parser) | after all output |
| 13 | 13.2 (CLI dispatch) | after 13.1 |
| 14 | 14.1 (property tests) | after 6.x |
| 15 | 15.1 (benchmarks) | after 5.x |
