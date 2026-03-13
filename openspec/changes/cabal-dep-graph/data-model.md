## Domain Types

### Rev (GRAPH_CONSTRUCTION-FR-001, GRAPH_CONSTRUCTION-FR-002, DELTA_MODE-FR-001)
Git revision specifier — a tag, branch, SHA, or revspec like `main~30`. Validated at the git boundary; interior code trusts it.

```haskell
newtype Rev = Rev { unRev :: Text }
  deriving (Eq, Ord, Show)
```

- **Kind**: newtype
- **Smart constructor**: None needed — any Text is a valid revspec (git validates on use)
- **Invariants**: Non-empty
- **Precision**: ∞ / ∞ = 1.0 (any git revspec is valid syntax; resolution errors are runtime)

---

### CommitSHA (EVOLUTION_MODE-FR-002, EVOLUTION_MODE-FR-005)
A resolved 40-character hex commit hash. Distinguished from `Rev` because it's guaranteed to be resolved.

```haskell
newtype CommitSHA = CommitSHA { unCommitSHA :: Text }
  deriving (Eq, Ord, Show)
```

- **Kind**: newtype
- **Smart constructor**: `mkCommitSHA :: Text -> Either InvalidSHA CommitSHA` — validates 40 hex chars
- **Invariants**: Exactly 40 lowercase hex characters
- **Precision**: 16^40 / ∞ = effectively 1.0 (only valid SHAs)

---

### PackageName (GRAPH_CONSTRUCTION-FR-003, GRAPH_CONSTRUCTION-FR-005)
Name of a cabal package as declared in its `.cabal` file. Extracted from `GenericPackageDescription` at the parse boundary.

```haskell
newtype PackageName = PackageName { unPackageName :: Text }
  deriving (Eq, Ord, Show)
```

- **Kind**: newtype
- **Smart constructor**: Constructed only by `parseCabalFile` — never from raw user input (package names come from cabal parsing)
- **Invariants**: Non-empty, valid cabal package name (alphanumeric + hyphens)
- **Precision**: ~1.0 (only valid cabal names produced by parser)

---

### ModuleCount (GRAPH_CONSTRUCTION-FR-006, DEP_WEIGHT-FR-001, RIPPLE_SCORE-FR-001)
Count of modules in a package — the "weight" metric. Non-negative.

```haskell
newtype ModuleCount = ModuleCount { unModuleCount :: Int }
  deriving (Eq, Ord, Show, Num)
```

- **Kind**: newtype
- **Smart constructor**: `mkModuleCount :: Int -> ModuleCount` — clamps to 0 minimum
- **Invariants**: >= 0
- **Precision**: (MaxInt+1) / (2*MaxInt+1) ≈ 0.5 → acceptable because runtime values are always small positive ints; `Num` instance is for convenient summing

---

### PackageInfo (GRAPH_CONSTRUCTION-FR-003, GRAPH_CONSTRUCTION-FR-004, GRAPH_CONSTRUCTION-FR-006)
Validated, parsed cabal package metadata. The core parse-don't-validate product. Produced only by `parseCabalFile`.

```haskell
data PackageInfo = PackageInfo
  { piName         :: !PackageName
  , piPath         :: !FilePath
  , piDependencies :: !(Set PackageName)
  , piModuleCount  :: !ModuleCount
  }
  deriving (Eq, Show)
```

- **Kind**: strict product
- **Smart constructor**: Constructed only by `parseCabalFile` — not exported
- **Invariants**: `piName` matches the cabal file's declared name. `piDependencies` is the conservative flattened set (via `ignoreConditions`). `piModuleCount` sums all components (GRAPH_CONSTRUCTION-QA-001).
- **Precision**: All fields are meaningful and always present — no optionality. 4 fields = 4 meaningful values. Precision ≈ 1.0.

---

### DepGraph (GRAPH_CONSTRUCTION-FR-005, BLAST_RADIUS-FR-001, DEP_WEIGHT-FR-001, DEPTH-FR-001, HUB_SCORE-FR-001, RIPPLE_SCORE-FR-001)
The central dependency graph. Wraps `Data.Graph` internals. Forward and reverse graphs pre-computed at construction time.

```haskell
data DepGraph = DepGraph
  { dgForward   :: !Graph               -- A depends on B
  , dgReverse   :: !Graph               -- B is depended on by A (transposeG)
  , dgNodeMap   :: !(Map PackageName Vertex)
  , dgVertexMap :: !(Array Vertex PackageInfo)
  }
```

- **Kind**: strict product (opaque — constructor not exported)
- **Smart constructor**: `buildGraph :: [PackageInfo] -> Either DuplicatePackageError DepGraph`
- **Invariants**: `dgReverse == transposeG dgForward`. Every `PackageName` in any `piDependencies` that exists in `dgNodeMap` has a corresponding edge. External deps (not in `dgNodeMap`) are excluded. No duplicate package names.
- **Precision**: ~1.0 (invariants enforced by `buildGraph`, hidden constructor prevents violation)

---

### BlastRadiusResult (BLAST_RADIUS-FR-001, BLAST_RADIUS-FR-002)
Result of a blast-radius query.

```haskell
data BlastRadiusResult = BlastRadiusResult
  { brPackage  :: !PackageName
  , brCount    :: !Int
  , brPackages :: !(Set PackageName)
  }
  deriving (Eq, Show)
```

- **Kind**: strict product
- **Invariants**: `brCount == Set.size brPackages`. `brPackage` is not in `brPackages`.
- **Precision**: 1.0 (count is derived, not independent)

---

### WhyDependsResult (WHY_DEPENDS-FR-001, WHY_DEPENDS-FR-002)
Result of a why-depends query — all dependency paths between two packages.

```haskell
data WhyDependsResult = WhyDependsResult
  { wdSource    :: !PackageName
  , wdTarget    :: !PackageName
  , wdPaths     :: ![[PackageName]]
  , wdTruncated :: !Bool
  }
  deriving (Eq, Show)
```

- **Kind**: strict product
- **Invariants**: Every path starts with `wdSource` and ends with `wdTarget`. If `wdTruncated` is True, `length wdPaths == pathLimit`. If source == target, `wdPaths` is empty (trivial case, WHY_DEPENDS-EDGE-001).
- **Precision**: 1.0

---

### DepWeightResult (DEP_WEIGHT-FR-001, DEP_WEIGHT-FR-002)
Result of a dep-weight query.

```haskell
data DepWeightResult = DepWeightResult
  { dwPackage         :: !PackageName
  , dwTotalWeight     :: !ModuleCount
  , dwDependencyCount :: !Int
  , dwBreakdown       :: ![(PackageName, ModuleCount)]
  }
  deriving (Eq, Show)
```

- **Kind**: strict product
- **Invariants**: `dwTotalWeight == sum (map snd dwBreakdown)`. `dwDependencyCount == length dwBreakdown`. Includes self.
- **Precision**: 1.0 (totals derived from breakdown)

---

### DepthResult (DEPTH-FR-001, DEPTH-FR-002)
Result of a depth (critical path) query.

```haskell
data DepthResult = DepthResult
  { drDepth        :: !Int
  , drCriticalPath :: ![PackageName]
  }
  deriving (Eq, Show)
```

- **Kind**: strict product
- **Invariants**: `drDepth == length drCriticalPath - 1` (edges, not nodes). `drDepth >= 0`. Path is deterministic (lexicographic tie-breaking, DEPTH-EDGE-002).
- **Precision**: 1.0

---

### HubScoreResult (HUB_SCORE-FR-001, HUB_SCORE-FR-002)
Result of a hub-score query for a single package.

```haskell
data HubScoreResult = HubScoreResult
  { hsPackage  :: !PackageName
  , hsScore    :: !Int
  , hsFanIn    :: !Int
  , hsFanOut   :: !Int
  }
  deriving (Eq, Show)
```

- **Kind**: strict product
- **Invariants**: `hsScore == hsFanIn * hsFanOut`. All values >= 0.
- **Precision**: 1.0 (score is derived)

---

### RippleScore (RIPPLE_SCORE-FR-001)
Ripple score value — the aggregate weight of a package's blast radius.

```haskell
newtype RippleScore = RippleScore { unRippleScore :: Int }
  deriving (Eq, Ord, Show, Num)
```

- **Kind**: newtype
- **Invariants**: >= 0
- **Precision**: ~0.5 (same as ModuleCount — non-negative but Int allows negatives; acceptable for arithmetic convenience)

---

### RippleScoreResult (RIPPLE_SCORE-FR-001, RIPPLE_SCORE-FR-002)
Result of a ripple-score query.

```haskell
data RippleScoreResult = RippleScoreResult
  { rsPackage         :: !PackageName
  , rsScore           :: !RippleScore
  , rsBlastRadiusCount :: !Int
  , rsTopContributors :: ![(PackageName, ModuleCount)]
  }
  deriving (Eq, Show)
```

- **Kind**: strict product
- **Invariants**: `rsScore == sum (map snd rsTopContributors)`. `rsBlastRadiusCount == length rsTopContributors`.
- **Precision**: 1.0

---

### RippleReportResult (RIPPLE_REPORT-FR-001, RIPPLE_REPORT-FR-002)
Full report across all packages.

```haskell
data RippleReportRow = RippleReportRow
  { rrName        :: !PackageName
  , rrRippleScore :: !RippleScore
  , rrBlastRadius :: !Int
  , rrModules     :: !ModuleCount
  , rrFanIn       :: !Int
  , rrFanOut      :: !Int
  }
  deriving (Eq, Show)

data ReportSummary = ReportSummary
  { rsTotalPackages :: !Int
  , rsTotalEdges    :: !Int
  , rsGraphDepth    :: !Int
  , rsTotalRipple   :: !RippleScore
  }
  deriving (Eq, Show)

data RippleReportResult = RippleReportResult
  { rrSummary :: !ReportSummary
  , rrRows    :: ![RippleReportRow]   -- sorted descending by ripple score
  }
  deriving (Eq, Show)
```

- **Kind**: strict products
- **Invariants**: `rrRows` sorted descending by `rrRippleScore`, ties broken by `rrName` ascending (RIPPLE_REPORT-EDGE-002). `rsTotalPackages == length rrRows`.
- **Precision**: 1.0

---

### DeltaRange (DELTA_MODE-FR-002, DELTA_MODE-FR-003, DELTA_MODE-FR-004)
How the user specified the delta range — a sum type capturing the three CLI forms.

```haskell
data DeltaRange
  = DefaultDelta
  | ExplicitBase !Rev
  | ExplicitRange !Rev !Rev
```

- **Kind**: sum type (3 variants)
- **Smart constructor**: Parsed from CLI by `optparse-applicative`
- **Invariants**: None beyond variant structure
- **Precision**: 3 / 3 = 1.0

---

### Delta (DELTA_MODE-FR-001, DELTA_MODE-FR-005)
Container for base/head pair of any query result.

```haskell
data Delta a = Delta
  { deltaBase :: !a
  , deltaHead :: !a
  }
  deriving (Eq, Show, Functor)
```

- **Kind**: strict product (polymorphic)
- **Invariants**: `deltaBase` is from the base rev, `deltaHead` from the head rev
- **Precision**: 1.0

---

### DeltaAnnotation (DELTA_MODE-FR-005)
Per-item annotation in delta output.

```haskell
data DeltaAnnotation = New | Removed | Changed | Unchanged
  deriving (Eq, Show)
```

- **Kind**: enum (4 variants)
- **Precision**: 4 / 4 = 1.0

---

### EvolutionRange (EVOLUTION_MODE-FR-001)
Explicit rev range for evolution mode.

```haskell
data EvolutionRange = EvolutionRange
  { erFrom :: !Rev
  , erTo   :: !Rev
  }
```

- **Kind**: strict product
- **Invariants**: Both revs must be resolvable
- **Precision**: 1.0

---

### EvolutionPoint (EVOLUTION_MODE-FR-004, EVOLUTION_MODE-FR-005)
A single data point in an evolution time series.

```haskell
data EvolutionPoint a = EvolutionPoint
  { epCommit :: !CommitSHA
  , epDate   :: !UTCTime
  , epValue  :: !a
  }
  deriving (Eq, Show, Functor)
```

- **Kind**: strict product (polymorphic)
- **Invariants**: Chronologically ordered within a list
- **Precision**: 1.0

---

### OutputFormat (OUTPUT_MODES-FR-001, OUTPUT_MODES-FR-003, OUTPUT_MODES-FR-004)
Which output format to use — a sum type, not three booleans.

```haskell
data OutputFormat
  = Terminal !ColorMode
  | Json
  | Html
```

- **Kind**: sum type (3 variants)
- **Precision**: 3 / 3 = 1.0 (mutually exclusive by construction, OUTPUT_MODES-FR-008)

---

### ColorMode (OUTPUT_MODES-FR-001, OUTPUT_MODES-FR-002)
Terminal color handling — explicit states, not a boolean.

```haskell
data ColorMode = Color | NoColor | Auto
```

- **Kind**: enum (3 variants)
- **Precision**: 3 / 3 = 1.0

---

### LintConfig (OUTPUT_MODES-FR-006, OUTPUT_MODES-FR-007)
Threshold configuration for lint mode.

```haskell
data LintConfig = LintConfig
  { lcMaxRippleScore :: !(Maybe RippleScore)
  , lcMaxDepWeight   :: !(Maybe DepWeight)
  , lcMaxDepth       :: !(Maybe Int)
  , lcMaxIncrease    :: !(Maybe RippleScore)
  }
```

- **Kind**: product of Maybes
- **Precision**: 2^4 = 16 states, all valid (any combination of thresholds). But: the all-Nothing case is rejected at CLI parse time (OUTPUT_MODES-EDGE-002), so 15/16 = 0.94. Acceptable — the rejection is at the boundary, not in the type.
- **Note**: Products of Maybes is normally an anti-pattern, but here each threshold is independently optional and all combinations are meaningful.

---

### LintViolation (OUTPUT_MODES-FR-006)
A single lint threshold violation.

```haskell
data LintViolation = LintViolation
  { lvPackage   :: !PackageName
  , lvMetric    :: !Text
  , lvActual    :: !Int
  , lvThreshold :: !Int
  }
  deriving (Eq, Show)
```

- **Kind**: strict product
- **Invariants**: `lvActual > lvThreshold`
- **Precision**: 1.0

---

### Error types (GRAPH_CONSTRUCTION-EDGE-003, BLAST_RADIUS-EDGE-003, DELTA_MODE-EDGE-001)
Errors as sum types — explicit, not strings.

```haskell
data AppError
  = UnknownPackage !PackageName ![PackageName]   -- name + suggestions
  | DuplicatePackage !PackageName !FilePath !FilePath
  | CabalParseError !FilePath !Text
  | GitError !Text
  | InvalidRevision !Rev !Text
  | NoBaseBranch                                  -- neither main nor master
  | MutuallyExclusiveFlags !Text !Text
  | LintWithoutThresholds
  | EvolutionNotSupported !Text                   -- command name
  deriving (Show)
```

- **Kind**: sum type (9 variants)
- **Precision**: 9 / 9 = 1.0 (each error case is a distinct variant with relevant payload)

---

## Invariants

- **INV-1**: `DepGraph` reverse graph is always the transpose of the forward graph
- **INV-2**: Every `PackageName` in `piDependencies` that exists in the graph has a corresponding edge; external names are silently excluded
- **INV-3**: All `ModuleCount` and `RippleScore` values are >= 0
- **INV-4**: `RippleReportResult.rrRows` is always sorted descending by ripple score, then ascending by name
- **INV-5**: All record fields are strict — no thunks accumulate in any domain type
- **INV-6**: `BlastRadiusResult.brCount == Set.size brPackages` — count is never stale
- **INV-7**: Evolution points within a list are always chronologically ordered

## Validation Boundaries

| Boundary | Input | Parsed Into | Rejects |
|----------|-------|-------------|---------|
| `parseCabalFile` | `ByteString` (git show output) | `PackageInfo` | Malformed cabal syntax |
| `buildGraph` | `[PackageInfo]` | `DepGraph` | Duplicate package names |
| CLI arg parsing | `String` (argv) | `DeltaRange`, `EvolutionRange`, `OutputFormat`, `LintConfig` | Invalid flag combos, missing args |
| `mkCommitSHA` | `Text` | `CommitSHA` | Non-hex, wrong length |

## Precision Summary

| Type | Valid States | Cardinality | Precision | Notes |
|------|-------------|-------------|-----------|-------|
| Rev | ∞ | ∞ | 1.0 | Any text; git validates |
| CommitSHA | 16^40 | 16^40 | 1.0 | Validated hex |
| PackageName | ~∞ | ~∞ | 1.0 | Only from parser |
| ModuleCount | MaxInt+1 | 2*MaxInt+1 | ~0.5 | Non-negative; Num convenience |
| PackageInfo | 1.0 | product | 1.0 | All fields mandatory |
| DepGraph | 1.0 | opaque | 1.0 | Hidden constructor |
| DeltaRange | 3 | 3 | 1.0 | Sum type |
| Delta a | 1.0 | product | 1.0 | Polymorphic pair |
| DeltaAnnotation | 4 | 4 | 1.0 | Enum |
| EvolutionRange | 1.0 | product | 1.0 | Two revs |
| EvolutionPoint a | 1.0 | product | 1.0 | Polymorphic |
| OutputFormat | 3 | 3 | 1.0 | Sum type |
| ColorMode | 3 | 3 | 1.0 | Enum |
| LintConfig | 15 | 16 | 0.94 | All-Nothing rejected at boundary |
| RippleScore | MaxInt+1 | 2*MaxInt+1 | ~0.5 | Non-negative; Num convenience |
| AppError | 9 | 9 | 1.0 | Sum type |
| BlastRadiusResult | 1.0 | product | 1.0 | Derived count |
| WhyDependsResult | 1.0 | product | 1.0 | All fields meaningful |
| DepWeightResult | 1.0 | product | 1.0 | Derived totals |
| DepthResult | 1.0 | product | 1.0 | Derived depth |
| HubScoreResult | 1.0 | product | 1.0 | Derived score |
| RippleScoreResult | 1.0 | product | 1.0 | Derived score |
| RippleReportResult | 1.0 | product | 1.0 | Sorted invariant |
| LintViolation | 1.0 | product | 1.0 | All fields meaningful |
