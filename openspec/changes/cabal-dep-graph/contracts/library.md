## Contracts

### GitOps service record (GRAPH_CONSTRUCTION-FR-001, GRAPH_CONSTRUCTION-FR-002)

- **Boundary**: `CabalDepGraph.Git` module — IO boundary for all git interaction
- **Direction**: internal (library → git subprocess via shelly)
- **Input**: `Rev` (newtype over Text) + `FilePath` for readFile
- **Output**: `[FilePath]` for listFiles, `ByteString` for readFile, `Rev` for mergeBase, `[(CommitSHA, UTCTime)]` for logCabalCommits
- **Errors**: Git command failure → `GitError` (rev not found, path not found, git not available)
- **Preconditions**: Running inside a git repository. Specified revs exist in the local object store.
- **Postconditions**: `listFiles` returns all files at that rev (caller filters for `.cabal`). `readFile` returns raw byte content identical to `git show <rev>:<path>`. `mergeBase` returns the merge-base SHA. `logCabalCommits` returns commits between two revs that touch `.cabal` files, chronologically ordered.

#### Example
```haskell
-- Production
mkGitOps :: GitOps IO
mkGitOps = GitOps
  { listFiles       = \rev -> shelly $ ...
  , readFile        = \rev path -> shelly $ ...
  , mergeBase       = \a b -> shelly $ ...
  , logCabalCommits = \from to -> shelly $ ...  -- git log --format="%H %aI" -- "*.cabal"
  }

-- Test mock
mockGitOps :: Map (Rev, FilePath) ByteString -> GitOps (Either GitError)
mockGitOps fileMap = GitOps
  { listFiles       = \rev -> Right [p | ((r, p), _) <- Map.toList fileMap, r == rev]
  , readFile        = \rev path -> maybe (Left $ PathNotFound rev path) Right $ Map.lookup (rev, path) fileMap
  , mergeBase       = \_ _ -> Right (Rev "mock-merge-base")
  , logCabalCommits = \_ _ -> Right []
  }
```

---

### parseCabalFile (GRAPH_CONSTRUCTION-FR-003, GRAPH_CONSTRUCTION-FR-004, GRAPH_CONSTRUCTION-FR-006)

- **Boundary**: `CabalDepGraph.Cabal.Parse` module — parse-don't-validate boundary
- **Direction**: internal
- **Input**: `FilePath` (for error reporting) + `ByteString` (raw cabal file contents)
- **Output**: `Either ParseError PackageInfo`
- **Errors**: `ParseError` with file path and cabal parse error details
- **Preconditions**: None (any ByteString is accepted; invalid content produces Left)
- **Postconditions**: On success, `PackageInfo` contains: validated package name, file path, set of dependency names (all components flattened via `ignoreConditions`), module count (all components summed)

#### Example
```haskell
parseCabalFile :: FilePath -> ByteString -> Either ParseError PackageInfo

-- Success case
parseCabalFile "lib/core/core.cabal" validBytes
  == Right PackageInfo
       { piName = PackageName "core"
       , piPath = "lib/core/core.cabal"
       , piDependencies = Set.fromList [PackageName "base-types"]
       , piModuleCount = ModuleCount 20
       }

-- Failure case
parseCabalFile "bad.cabal" invalidBytes
  == Left (ParseError "bad.cabal" "line 5: invalid field")
```

---

### buildGraph (GRAPH_CONSTRUCTION-FR-005)

- **Boundary**: `CabalDepGraph.Graph.Build` module
- **Direction**: internal
- **Input**: `[PackageInfo]` — list of parsed packages
- **Output**: `Either DuplicatePackageError DepGraph`
- **Errors**: `DuplicatePackageError` if two packages share a name (with both paths)
- **Preconditions**: Each `PackageInfo` is valid (guaranteed by parse boundary)
- **Postconditions**: Graph contains one node per package. Edges only between packages present in the input (external deps filtered out). Reverse graph pre-computed.

#### Example
```haskell
buildGraph :: [PackageInfo] -> Either DuplicatePackageError DepGraph

-- The DepGraph newtype hides internals; only query functions expose data
```

---

### Query functions (BLAST_RADIUS-FR-001, DEP_WEIGHT-FR-001, DEPTH-FR-001, HUB_SCORE-FR-001, RIPPLE_SCORE-FR-001)

- **Boundary**: `CabalDepGraph.Graph.Query` module
- **Direction**: internal
- **Input**: `DepGraph` + `PackageName` (for per-package queries)
- **Output**: Typed result per query
- **Errors**: `UnknownPackageError` if the package is not in the graph
- **Preconditions**: `DepGraph` is well-formed (guaranteed by `buildGraph`)
- **Postconditions**: Pure, deterministic results. No IO.

#### Example
```haskell
blastRadius  :: DepGraph -> PackageName -> Either UnknownPackageError BlastRadiusResult
depWeight    :: DepGraph -> PackageName -> Either UnknownPackageError DepWeightResult
depth        :: DepGraph -> Maybe PackageName -> Either UnknownPackageError DepthResult
hubScore     :: DepGraph -> Maybe PackageName -> Either UnknownPackageError HubScoreResult
rippleScore  :: DepGraph -> PackageName -> Either UnknownPackageError RippleScoreResult
rippleReport :: DepGraph -> RippleReportResult
```

---

### allPaths (WHY_DEPENDS-FR-001, WHY_DEPENDS-FR-002)

- **Boundary**: `CabalDepGraph.Graph.Paths` module
- **Direction**: internal
- **Input**: `DepGraph` + source `PackageName` + target `PackageName` + max path limit
- **Output**: `Either UnknownPackageError WhyDependsResult`
- **Errors**: `UnknownPackageError` if either package not in graph
- **Preconditions**: `DepGraph` is well-formed
- **Postconditions**: Returns all paths up to limit. `wdTruncated` is True if limit was hit.

#### Example
```haskell
whyDepends :: DepGraph -> PackageName -> PackageName -> PathLimit -> Either UnknownPackageError WhyDependsResult

data WhyDependsResult = WhyDependsResult
  { wdSource    :: !PackageName
  , wdTarget    :: !PackageName
  , wdPaths     :: ![[PackageName]]
  , wdTruncated :: !Bool
  }
```

---

### withDelta combinator (DELTA_MODE-FR-001, DELTA_MODE-FR-005)

- **Boundary**: `CabalDepGraph.Graph.Delta` module
- **Direction**: internal
- **Input**: `GitOps m` + `DeltaRange` + a query function `(DepGraph -> a)`
- **Output**: `m (Delta a)`
- **Errors**: Git errors from rev resolution propagated via `m`
- **Preconditions**: Both revs in the range are resolvable
- **Postconditions**: `Delta a` contains base result, head result. Renderers compute diff semantics.

#### Example
```haskell
data DeltaRange
  = DefaultDelta                    -- merge-base(auto, HEAD)..HEAD
  | ExplicitBase !Rev               -- <rev>..HEAD
  | ExplicitRange !Rev !Rev         -- <rev1>..<rev2>

data Delta a = Delta
  { deltaBase :: !a
  , deltaHead :: !a
  }

withDelta :: Monad m => GitOps m -> DeltaRange -> (DepGraph -> a) -> m (Delta a)
```

---

### withEvolution combinator (EVOLUTION_MODE-FR-001 through FR-003, EVOLUTION_MODE-NFR-001)

- **Boundary**: `CabalDepGraph.Graph.Evolution` module
- **Direction**: internal
- **Input**: `GitOps m` + `EvolutionRange` + a query function `(DepGraph -> a)`
- **Output**: `m [EvolutionPoint a]`
- **Errors**: Git errors from rev resolution propagated via `m`
- **Preconditions**: Both revs in the range are resolvable
- **Postconditions**: One `EvolutionPoint` per cabal-touching commit in the range, chronologically ordered. Blob-level caching prevents redundant parsing. Empty list if no cabal-touching commits exist.

#### Example
```haskell
data EvolutionRange = EvolutionRange !Rev !Rev

data EvolutionPoint a = EvolutionPoint
  { epCommit :: !CommitSHA
  , epDate   :: !UTCTime
  , epValue  :: !a
  }

withEvolution :: GitOps IO -> EvolutionRange -> (DepGraph -> a) -> IO [EvolutionPoint a]

-- Evolution-wrapped results are renderable
instance Renderable a => Renderable [EvolutionPoint a] where ...
```

---

### Renderable typeclass (OUTPUT_MODES-FR-001 through FR-005)

- **Boundary**: `CabalDepGraph.Output.Types` module
- **Direction**: internal
- **Input**: A query result type + `OutputFormat`
- **Output**: `Text` (for terminal/JSON) or `LByteString` (for HTML)
- **Errors**: None — rendering is total
- **Preconditions**: Query result is well-formed (guaranteed by query functions)
- **Postconditions**: Terminal output respects `ColorMode`. JSON is valid. HTML is self-contained.

#### Example
```haskell
data OutputFormat = Terminal !ColorMode | Json | Html
data ColorMode = Color | NoColor | Auto

class Renderable a where
  renderTerminal :: ColorMode -> a -> Text
  renderJson     :: a -> Value        -- aeson Value
  renderHtml     :: a -> LByteString

-- Delta-wrapped results also renderable
instance Renderable a => Renderable (Delta a) where ...

-- Evolution-wrapped results also renderable (sparklines for terminal, time-series for JSON, charts for HTML)
instance Renderable a => Renderable [EvolutionPoint a] where ...
```

---

### checkLint (OUTPUT_MODES-FR-006, OUTPUT_MODES-FR-007)

- **Boundary**: `CabalDepGraph.Lint` module
- **Direction**: internal
- **Input**: `LintConfig` + query result (possibly `Delta`-wrapped)
- **Output**: `[LintViolation]`
- **Errors**: None — returns empty list on pass
- **Preconditions**: `LintConfig` has at least one threshold set (enforced at CLI parse time, OUTPUT_MODES-EDGE-002)
- **Postconditions**: Each violation identifies the package and the threshold exceeded. Empty list → exit 0. Non-empty → exit non-zero.

#### Example
```haskell
data LintConfig = LintConfig
  { maxRippleScore :: !(Maybe RippleScore)
  , maxDepWeight   :: !(Maybe DepWeight)
  , maxDepth       :: !(Maybe Int)
  , maxIncrease    :: !(Maybe RippleScore)
  }

data LintViolation = LintViolation
  { lvPackage   :: !PackageName
  , lvMetric    :: !Text
  , lvActual    :: !Int
  , lvThreshold :: !Int
  }

checkLint :: LintConfig -> RippleReportResult -> [LintViolation]
checkLintDelta :: LintConfig -> Delta RippleReportResult -> [LintViolation]
```

---

## Contract Index

| Contract | Boundary | Direction | Traces To |
|----------|----------|-----------|-----------|
| GitOps | CabalDepGraph.Git | internal | GRAPH_CONSTRUCTION-FR-001, FR-002 |
| parseCabalFile | CabalDepGraph.Cabal.Parse | internal | GRAPH_CONSTRUCTION-FR-003, FR-004, FR-006 |
| buildGraph | CabalDepGraph.Graph.Build | internal | GRAPH_CONSTRUCTION-FR-005 |
| blastRadius | CabalDepGraph.Graph.Query | internal | BLAST_RADIUS-FR-001 |
| depWeight | CabalDepGraph.Graph.Query | internal | DEP_WEIGHT-FR-001 |
| depth | CabalDepGraph.Graph.Query | internal | DEPTH-FR-001, FR-002 |
| hubScore | CabalDepGraph.Graph.Query | internal | HUB_SCORE-FR-001 |
| rippleScore | CabalDepGraph.Graph.Query | internal | RIPPLE_SCORE-FR-001 |
| rippleReport | CabalDepGraph.Graph.Query | internal | RIPPLE_REPORT-FR-001 |
| whyDepends | CabalDepGraph.Graph.Paths | internal | WHY_DEPENDS-FR-001, FR-002 |
| withDelta | CabalDepGraph.Graph.Delta | internal | DELTA_MODE-FR-001, FR-005 |
| withEvolution | CabalDepGraph.Graph.Evolution | internal | EVOLUTION_MODE-FR-001 through FR-003, NFR-001 |
| Renderable | CabalDepGraph.Output.Types | internal | OUTPUT_MODES-FR-001 through FR-005 |
| checkLint | CabalDepGraph.Lint | internal | OUTPUT_MODES-FR-006, FR-007 |
