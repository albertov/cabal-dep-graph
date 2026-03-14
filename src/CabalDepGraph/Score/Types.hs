module CabalDepGraph.Score.Types (
    -- * RippleScore
    RippleScore,
    mkRippleScore,
    unRippleScore,

    -- * BlastRadiusResult
    BlastRadiusResult (..),
    mkBlastRadiusResult,

    -- * WhyDependsResult
    WhyDependsResult (..),
    mkWhyDependsResult,

    -- * DepWeightResult
    DepWeightResult (..),
    mkDepWeightResult,

    -- * DepthResult
    DepthResult (..),
    mkDepthResult,

    -- * HubScoreResult
    HubScoreResult (..),
    mkHubScoreResult,

    -- * RippleScoreResult
    RippleScoreResult (..),
    mkRippleScoreResult,

    -- * RippleReportRow
    RippleReportRow (..),

    -- * ReportSummary
    ReportSummary (..),

    -- * RippleReportResult
    RippleReportResult (..),
    mkRippleReportResult,
) where

import CabalDepGraph.Types (ModuleCount, PackageName, mkModuleCount, unModuleCount, unPackageName)
import Data.List (sortBy)
import Data.Ord (Down (..))
import Data.Set (Set)
import qualified Data.Set as Set

------------------------------------------------------------------------
-- RippleScore
------------------------------------------------------------------------

newtype RippleScore = RippleScore Int
    deriving (Show, Eq, Ord)

mkRippleScore :: Int -> RippleScore
mkRippleScore n = RippleScore (max 0 n)

unRippleScore :: RippleScore -> Int
unRippleScore (RippleScore n) = n

------------------------------------------------------------------------
-- BlastRadiusResult
------------------------------------------------------------------------

-- | BLAST_RADIUS-FR-002
data BlastRadiusResult = BlastRadiusResult
    { brPackage :: !PackageName
    , brCount :: !Int
    , brPackages :: !(Set PackageName)
    }
    deriving (Show, Eq)

mkBlastRadiusResult :: PackageName -> Set PackageName -> BlastRadiusResult
mkBlastRadiusResult pkg pkgs =
    BlastRadiusResult
        { brPackage = pkg
        , brCount = Set.size pkgs
        , brPackages = pkgs
        }

------------------------------------------------------------------------
-- WhyDependsResult
------------------------------------------------------------------------

-- | WHY_DEPENDS-FR-001
data WhyDependsResult = WhyDependsResult
    { wdSource :: !PackageName
    , wdTarget :: !PackageName
    , wdPaths :: ![[PackageName]]
    , wdTruncated :: !Bool
    , wdTruncatedCount :: !Int
    }
    deriving (Show, Eq)

mkWhyDependsResult :: PackageName -> PackageName -> [[PackageName]] -> Bool -> Int -> WhyDependsResult
mkWhyDependsResult src tgt paths truncated truncatedCount =
    WhyDependsResult
        { wdSource = src
        , wdTarget = tgt
        , wdPaths = paths
        , wdTruncated = truncated
        , wdTruncatedCount = truncatedCount
        }

------------------------------------------------------------------------
-- DepWeightResult
------------------------------------------------------------------------

-- | DEP_WEIGHT-FR-002
data DepWeightResult = DepWeightResult
    { dwPackage :: !PackageName
    , dwTotalWeight :: !ModuleCount
    , dwDependencyCount :: !Int
    , dwBreakdown :: ![(PackageName, ModuleCount)]
    }
    deriving (Show, Eq)

mkDepWeightResult :: PackageName -> [(PackageName, ModuleCount)] -> DepWeightResult
mkDepWeightResult pkg breakdown =
    DepWeightResult
        { dwPackage = pkg
        , dwTotalWeight = mkModuleCount (sum (map (unModuleCount . snd) breakdown))
        , dwDependencyCount = length breakdown
        , dwBreakdown = breakdown
        }

------------------------------------------------------------------------
-- DepthResult
------------------------------------------------------------------------

-- | DEPTH-FR-001
data DepthResult = DepthResult
    { drDepth :: !Int
    , drCriticalPath :: ![PackageName]
    }
    deriving (Show, Eq)

mkDepthResult :: [PackageName] -> DepthResult
mkDepthResult path =
    DepthResult
        { drDepth = max 0 (length path - 1)
        , drCriticalPath = path
        }

------------------------------------------------------------------------
-- HubScoreResult
------------------------------------------------------------------------

-- | HUB_SCORE-FR-002
data HubScoreResult = HubScoreResult
    { hsPackage :: !PackageName
    , hsScore :: !Int
    , hsFanIn :: !Int
    , hsFanOut :: !Int
    }
    deriving (Show, Eq)

mkHubScoreResult :: PackageName -> Int -> Int -> HubScoreResult
mkHubScoreResult pkg fanIn fanOut =
    HubScoreResult
        { hsPackage = pkg
        , hsScore = fanIn * fanOut
        , hsFanIn = fanIn
        , hsFanOut = fanOut
        }

------------------------------------------------------------------------
-- RippleScoreResult
------------------------------------------------------------------------

-- | RIPPLE_SCORE-FR-002
data RippleScoreResult = RippleScoreResult
    { rsPackage :: !PackageName
    , rsScore :: !RippleScore
    , rsBlastRadiusCount :: !Int
    , rsTopContributors :: ![(PackageName, ModuleCount)]
    }
    deriving (Show, Eq)

mkRippleScoreResult :: PackageName -> [(PackageName, ModuleCount)] -> RippleScoreResult
mkRippleScoreResult pkg contributors =
    RippleScoreResult
        { rsPackage = pkg
        , rsScore = mkRippleScore (sum (map (unModuleCount . snd) contributors))
        , rsBlastRadiusCount = length contributors
        , rsTopContributors = contributors
        }

------------------------------------------------------------------------
-- RippleReportRow
------------------------------------------------------------------------

-- | RIPPLE_REPORT-FR-001
data RippleReportRow = RippleReportRow
    { rrName :: !PackageName
    , rrRippleScore :: !RippleScore
    , rrBlastRadius :: !Int
    , rrModules :: !ModuleCount
    , rrFanIn :: !Int
    , rrFanOut :: !Int
    }
    deriving (Show, Eq)

------------------------------------------------------------------------
-- ReportSummary
------------------------------------------------------------------------

-- | RIPPLE_REPORT-FR-002
data ReportSummary = ReportSummary
    { rsTotalPackages :: !Int
    , rsTotalEdges :: !Int
    , rsGraphDepth :: !Int
    , rsTotalRipple :: !RippleScore
    }
    deriving (Show, Eq)

------------------------------------------------------------------------
-- RippleReportResult
------------------------------------------------------------------------

data RippleReportResult = RippleReportResult
    { rrSummary :: !ReportSummary
    , rrRows :: ![RippleReportRow]
    }
    deriving (Show, Eq)

mkRippleReportResult :: ReportSummary -> [RippleReportRow] -> RippleReportResult
mkRippleReportResult summary rows =
    RippleReportResult
        { rrSummary = summary
        , rrRows = sortBy rowOrd rows
        }
  where
    rowOrd a b =
        compare (Down (rrRippleScore a)) (Down (rrRippleScore b))
            <> compare (unPackageName (rrName a)) (unPackageName (rrName b))
