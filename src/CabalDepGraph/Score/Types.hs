module CabalDepGraph.Score.Types
    ( -- * RippleScore
      RippleScore
    , mkRippleScore
    , unRippleScore
      -- * BlastRadiusResult
    , BlastRadiusResult (..)
    , mkBlastRadiusResult
      -- * WhyDependsResult
    , WhyDependsResult (..)
    , mkWhyDependsResult
      -- * DepWeightResult
    , DepWeightResult (..)
    , mkDepWeightResult
      -- * DepthResult
    , DepthResult (..)
    , mkDepthResult
      -- * HubScoreResult
    , HubScoreResult (..)
    , mkHubScoreResult
      -- * RippleScoreResult
    , RippleScoreResult (..)
    , mkRippleScoreResult
      -- * RippleReportRow
    , RippleReportRow (..)
      -- * ReportSummary
    , ReportSummary (..)
      -- * RippleReportResult
    , RippleReportResult (..)
    , mkRippleReportResult
    ) where

import CabalDepGraph.Types (ModuleCount, PackageName)
import Data.Set (Set)

------------------------------------------------------------------------
-- RippleScore
------------------------------------------------------------------------

newtype RippleScore = RippleScore Int
    deriving (Show, Eq, Ord)

-- RED stub: intentionally does NOT clamp negatives (tests will catch this)
{-# ANN mkRippleScore ("HLint: ignore Eta reduce" :: String) #-}
mkRippleScore :: Int -> RippleScore
mkRippleScore n = RippleScore n

unRippleScore :: RippleScore -> Int
unRippleScore (RippleScore n) = n

------------------------------------------------------------------------
-- BlastRadiusResult
------------------------------------------------------------------------

-- | BLAST_RADIUS-FR-002
data BlastRadiusResult = BlastRadiusResult
    { brPackage  :: !PackageName
    , brCount    :: !Int
    , brPackages :: !(Set PackageName)
    } deriving (Show, Eq)

-- RED stub: intentionally does NOT derive brCount from Set.size (tests will catch this)
mkBlastRadiusResult :: PackageName -> Set PackageName -> BlastRadiusResult
mkBlastRadiusResult pkg pkgs =
    BlastRadiusResult
        { brPackage  = pkg
        , brCount    = 0
        , brPackages = pkgs
        }

------------------------------------------------------------------------
-- WhyDependsResult
------------------------------------------------------------------------

-- | WHY_DEPENDS-FR-001
data WhyDependsResult = WhyDependsResult
    { wdSource    :: !PackageName
    , wdTarget    :: !PackageName
    , wdPaths     :: ![[PackageName]]
    , wdTruncated :: !Bool
    } deriving (Show, Eq)

mkWhyDependsResult :: PackageName -> PackageName -> [[PackageName]] -> Bool -> WhyDependsResult
mkWhyDependsResult src tgt paths truncated =
    WhyDependsResult
        { wdSource    = src
        , wdTarget    = tgt
        , wdPaths     = paths
        , wdTruncated = truncated
        }

------------------------------------------------------------------------
-- DepWeightResult
------------------------------------------------------------------------

-- | DEP_WEIGHT-FR-002
data DepWeightResult = DepWeightResult
    { dwPackage         :: !PackageName
    , dwTotalWeight     :: !ModuleCount
    , dwDependencyCount :: !Int
    , dwBreakdown       :: ![(PackageName, ModuleCount)]
    } deriving (Show, Eq)

-- RED stub: intentionally does NOT derive total from breakdown (tests will catch this)
mkDepWeightResult :: PackageName -> [(PackageName, ModuleCount)] -> DepWeightResult
mkDepWeightResult pkg breakdown =
    DepWeightResult
        { dwPackage         = pkg
        , dwTotalWeight     = error "mkDepWeightResult: not implemented"
        , dwDependencyCount = 0
        , dwBreakdown       = breakdown
        }

------------------------------------------------------------------------
-- DepthResult
------------------------------------------------------------------------

-- | DEPTH-FR-001
data DepthResult = DepthResult
    { drDepth        :: !Int
    , drCriticalPath :: ![PackageName]
    } deriving (Show, Eq)

-- RED stub: intentionally does NOT compute edges as length - 1 and does NOT
-- preserve the critical path (tests will catch both failures)
mkDepthResult :: [PackageName] -> DepthResult
mkDepthResult _path =
    DepthResult
        { drDepth        = 0
        , drCriticalPath = []
        }

------------------------------------------------------------------------
-- HubScoreResult
------------------------------------------------------------------------

-- | HUB_SCORE-FR-002
data HubScoreResult = HubScoreResult
    { hsPackage :: !PackageName
    , hsScore   :: !Int
    , hsFanIn   :: !Int
    , hsFanOut  :: !Int
    } deriving (Show, Eq)

-- RED stub: intentionally does NOT derive hsScore = fanIn * fanOut (tests will catch this)
mkHubScoreResult :: PackageName -> Int -> Int -> HubScoreResult
mkHubScoreResult pkg fanIn fanOut =
    HubScoreResult
        { hsPackage = pkg
        , hsScore   = 0
        , hsFanIn   = fanIn
        , hsFanOut  = fanOut
        }

------------------------------------------------------------------------
-- RippleScoreResult
------------------------------------------------------------------------

-- | RIPPLE_SCORE-FR-002
data RippleScoreResult = RippleScoreResult
    { rsPackage          :: !PackageName
    , rsScore            :: !RippleScore
    , rsBlastRadiusCount :: !Int
    , rsTopContributors  :: ![(PackageName, ModuleCount)]
    } deriving (Show, Eq)

-- RED stub: intentionally does NOT derive score/count from contributors and does
-- NOT preserve top contributors list (tests will catch all failures)
mkRippleScoreResult :: PackageName -> [(PackageName, ModuleCount)] -> RippleScoreResult
mkRippleScoreResult pkg _contributors =
    RippleScoreResult
        { rsPackage          = pkg
        , rsScore            = RippleScore 0
        , rsBlastRadiusCount = 0
        , rsTopContributors  = []
        }

------------------------------------------------------------------------
-- RippleReportRow
------------------------------------------------------------------------

-- | RIPPLE_REPORT-FR-001
data RippleReportRow = RippleReportRow
    { rrName        :: !PackageName
    , rrRippleScore :: !RippleScore
    , rrBlastRadius :: !Int
    , rrModules     :: !ModuleCount
    , rrFanIn       :: !Int
    , rrFanOut      :: !Int
    } deriving (Show, Eq)

------------------------------------------------------------------------
-- ReportSummary
------------------------------------------------------------------------

-- | RIPPLE_REPORT-FR-002
data ReportSummary = ReportSummary
    { rsTotalPackages :: !Int
    , rsTotalEdges    :: !Int
    , rsGraphDepth    :: !Int
    , rsTotalRipple   :: !RippleScore
    } deriving (Show, Eq)

------------------------------------------------------------------------
-- RippleReportResult
------------------------------------------------------------------------

data RippleReportResult = RippleReportResult
    { rrSummary :: !ReportSummary
    , rrRows    :: ![RippleReportRow]
    } deriving (Show, Eq)

-- RED stub: intentionally does NOT sort rows by descending ripple score and does
-- NOT preserve the summary (tests will catch both failures)
mkRippleReportResult :: ReportSummary -> [RippleReportRow] -> RippleReportResult
mkRippleReportResult _summary rows =
    RippleReportResult
        { rrSummary = ReportSummary 0 0 0 (RippleScore 0)
        , rrRows    = rows
        }
