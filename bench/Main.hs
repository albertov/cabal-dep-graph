-- | Metrics-only benchmark suite for dependency query functions.
--
-- Covers all major query APIs over deterministic synthetic DAG fixtures
-- of 64, 128, and 256 packages.  No performance budget enforcement or
-- threshold gating is performed; this suite gathers timing metrics only.
--
-- Each benchmark adapter reduces its result to a scalar @Int@ so
-- Criterion can force the work without requiring 'NFData' instances on
-- result types.
module Main (main) where

import Fixtures (
    SyntheticGraph (..),
    graph128,
    graph256,
    graph64,
    leafPkg,
    midPkg,
    rootPkg,
 )
import CabalDepGraph.Graph (DepGraph)
import CabalDepGraph.Query.BlastRadius (blastRadius)
import CabalDepGraph.Query.Depth (graphDepth, packageDepth)
import CabalDepGraph.Query.DepWeight (depWeight)
import CabalDepGraph.Query.HubScore (hubScore)
import CabalDepGraph.Query.RippleReport (rippleReport)
import CabalDepGraph.Query.RippleScore (rippleScore)
import CabalDepGraph.Query.WhyDepends (whyDepends)
import CabalDepGraph.Score.Types (
    BlastRadiusResult (..),
    DepWeightResult (..),
    DepthResult (..),
    HubScoreResult (..),
    ReportSummary (..),
    RippleReportResult (..),
    RippleScoreResult (..),
    WhyDependsResult (..),
    unRippleScore,
 )
import CabalDepGraph.Types (PackageName, unModuleCount)
import Criterion.Main

------------------------------------------------------------------------
-- Entry point
------------------------------------------------------------------------

main :: IO ()
main =
    defaultMain
        [ bgroup "blast-radius" (blastRadiusGroup <$> fixtures)
        , bgroup "why-depends" (whyDependsGroup <$> fixtures)
        , bgroup "dep-weight" (depWeightGroup <$> fixtures)
        , bgroup "depth-graph" (graphDepthGroup <$> fixtures)
        , bgroup "depth-package" (packageDepthGroup <$> fixtures)
        , bgroup "hub-score" (hubScoreGroup <$> fixtures)
        , bgroup "ripple-score" (rippleScoreGroup <$> fixtures)
        , bgroup "ripple-report" (rippleReportGroup <$> fixtures)
        ]

------------------------------------------------------------------------
-- Fixture registry
------------------------------------------------------------------------

fixtures :: [SyntheticGraph]
fixtures = [graph64, graph128, graph256]

------------------------------------------------------------------------
-- Benchmark groups (one group per query, parameterised by fixture)
------------------------------------------------------------------------

blastRadiusGroup :: SyntheticGraph -> Benchmark
blastRadiusGroup sg =
    let g = sgGraph sg
        n = sgSize sg
        label = "n=" <> show n
     in bgroup
            label
            [ bench "root" $ nf (blastRadiusInt g) (rootPkg sg)
            , bench "mid" $ nf (blastRadiusInt g) (midPkg sg)
            , bench "leaf" $ nf (blastRadiusInt g) (leafPkg sg)
            ]

whyDependsGroup :: SyntheticGraph -> Benchmark
whyDependsGroup sg =
    let g = sgGraph sg
        n = sgSize sg
        label = "n=" <> show n
     in bgroup
            label
            [ bench "root->leaf" $ nf (whyDependsInt g (rootPkg sg)) (leafPkg sg)
            , bench "root->mid" $ nf (whyDependsInt g (rootPkg sg)) (midPkg sg)
            , bench "mid->leaf" $ nf (whyDependsInt g (midPkg sg)) (leafPkg sg)
            ]

depWeightGroup :: SyntheticGraph -> Benchmark
depWeightGroup sg =
    let g = sgGraph sg
        n = sgSize sg
        label = "n=" <> show n
     in bgroup
            label
            [ bench "root" $ nf (depWeightInt g) (rootPkg sg)
            , bench "mid" $ nf (depWeightInt g) (midPkg sg)
            , bench "leaf" $ nf (depWeightInt g) (leafPkg sg)
            ]

graphDepthGroup :: SyntheticGraph -> Benchmark
graphDepthGroup sg =
    let g = sgGraph sg
        n = sgSize sg
        label = "n=" <> show n
     in bgroup label [bench "graph" $ nf graphDepthInt g]

packageDepthGroup :: SyntheticGraph -> Benchmark
packageDepthGroup sg =
    let g = sgGraph sg
        n = sgSize sg
        label = "n=" <> show n
     in bgroup
            label
            [ bench "root" $ nf (packageDepthInt g) (rootPkg sg)
            , bench "mid" $ nf (packageDepthInt g) (midPkg sg)
            , bench "leaf" $ nf (packageDepthInt g) (leafPkg sg)
            ]

hubScoreGroup :: SyntheticGraph -> Benchmark
hubScoreGroup sg =
    let g = sgGraph sg
        n = sgSize sg
        label = "n=" <> show n
     in bgroup
            label
            [ bench "root" $ nf (hubScoreInt g) (rootPkg sg)
            , bench "mid" $ nf (hubScoreInt g) (midPkg sg)
            , bench "leaf" $ nf (hubScoreInt g) (leafPkg sg)
            ]

rippleScoreGroup :: SyntheticGraph -> Benchmark
rippleScoreGroup sg =
    let g = sgGraph sg
        n = sgSize sg
        label = "n=" <> show n
     in bgroup
            label
            [ bench "root" $ nf (rippleScoreInt g) (rootPkg sg)
            , bench "mid" $ nf (rippleScoreInt g) (midPkg sg)
            , bench "leaf" $ nf (rippleScoreInt g) (leafPkg sg)
            ]

rippleReportGroup :: SyntheticGraph -> Benchmark
rippleReportGroup sg =
    let g = sgGraph sg
        n = sgSize sg
        label = "n=" <> show n
     in bgroup label [bench "full" $ nf rippleReportInt g]

------------------------------------------------------------------------
-- Scalar adapters
-- All use 'either (const 0) ...' to stay total — no partial functions.
------------------------------------------------------------------------

blastRadiusInt :: DepGraph -> PackageName -> Int
blastRadiusInt g pkg = either (const 0) brCount (blastRadius g pkg)

whyDependsInt :: DepGraph -> PackageName -> PackageName -> Int
whyDependsInt g src tgt = either (const 0) (length . wdPaths) (whyDepends g src tgt)

depWeightInt :: DepGraph -> PackageName -> Int
depWeightInt g pkg =
    either (const 0) (unModuleCount . dwTotalWeight) (depWeight g pkg)

graphDepthInt :: DepGraph -> Int
graphDepthInt g = drDepth (graphDepth g)

packageDepthInt :: DepGraph -> PackageName -> Int
packageDepthInt g pkg = either (const 0) drDepth (packageDepth g pkg)

hubScoreInt :: DepGraph -> PackageName -> Int
hubScoreInt g pkg = either (const 0) hsScore (hubScore g pkg)

rippleScoreInt :: DepGraph -> PackageName -> Int
rippleScoreInt g pkg =
    either (const 0) (unRippleScore . rsScore) (rippleScore g pkg)

rippleReportInt :: DepGraph -> Int
rippleReportInt g = rsTotalPackages (rrSummary (rippleReport g))
