{- | OUTPUT_MODES-FR-006: Lint threshold checking for ripple-report metrics.
| OUTPUT_MODES-FR-007: Lint mode composes with --delta for metric change gating.
-}
module CabalDepGraph.Lint (
    checkLint,
    checkLintDelta,
    validateLintConfig,
) where

import CabalDepGraph.Score.Types (RippleReportResult (..), RippleReportRow (..), unRippleScore)
import CabalDepGraph.Types (AppError (..), Delta (..), LintConfig (..), LintViolation (..))
import qualified Data.Map.Strict as Map

{- | OUTPUT_MODES-FR-006: Check absolute metric thresholds against a ripple report.
Returns all packages whose metrics exceed configured thresholds.
Strict comparison: score must be strictly greater than threshold to violate.
-}
checkLint :: LintConfig -> RippleReportResult -> [LintViolation]
checkLint cfg report =
    case lcMaxRippleScore cfg of
        Nothing -> []
        Just threshold ->
            [ LintViolation
                { lvPackage = rrName row
                , lvMetric = "ripple-score"
                , lvActual = actual
                , lvThreshold = threshold
                }
            | row <- rrRows report
            , let actual = unRippleScore (rrRippleScore row)
            , actual > threshold
            ]

{- | OUTPUT_MODES-FR-007: Check metric-increase thresholds against a delta of ripple reports.
Returns all packages whose metrics increased beyond configured thresholds.
Strict comparison: increase must be strictly greater than threshold to violate.
-}
checkLintDelta :: LintConfig -> Delta RippleReportResult -> [LintViolation]
checkLintDelta cfg delta =
    case lcMaxIncrease cfg of
        Nothing -> []
        Just threshold ->
            [ LintViolation
                { lvPackage = rrName row
                , lvMetric = "ripple-score-increase"
                , lvActual = increase
                , lvThreshold = threshold
                }
            | row <- rrRows (deltaHead delta)
            , let headScore = unRippleScore (rrRippleScore row)
                  baseScore = Map.findWithDefault 0 (rrName row) baseScoreMap
                  increase = headScore - baseScore
            , increase > threshold
            ]
  where
    baseScoreMap =
        Map.fromList
            [ (rrName row, unRippleScore (rrRippleScore row))
            | row <- rrRows (deltaBase delta)
            ]

{- | OUTPUT_MODES-EDGE-002: Validate that a LintConfig has at least one threshold set.
Returns 'LintWithoutThresholds' if no threshold flags were provided.
-}
validateLintConfig :: LintConfig -> Either AppError LintConfig
validateLintConfig cfg
    | noThresholds = Left LintWithoutThresholds
    | otherwise = Right cfg
  where
    noThresholds =
        all
            (== Nothing)
            [ lcMaxRippleScore cfg
            , lcMaxDepWeight cfg
            , lcMaxDepth cfg
            , lcMaxIncrease cfg
            ]
