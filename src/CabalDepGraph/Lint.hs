-- | OUTPUT_MODES-FR-006: Lint threshold checking for ripple-report metrics.
-- | OUTPUT_MODES-FR-007: Lint mode composes with --delta for metric change gating.
module CabalDepGraph.Lint (
    checkLint,
    checkLintDelta,
    validateLintConfig,
) where

import CabalDepGraph.Score.Types (RippleReportResult)
import CabalDepGraph.Types (AppError (..), Delta (..), LintConfig (..), LintViolation)

-- | OUTPUT_MODES-FR-006: Check absolute metric thresholds against a ripple report.
-- Returns all packages whose metrics exceed configured thresholds.
-- Stub: always returns no violations (RED phase).
checkLint :: LintConfig -> RippleReportResult -> [LintViolation]
checkLint _ _ = []

-- | OUTPUT_MODES-FR-007: Check metric-increase thresholds against a delta of ripple reports.
-- Returns all packages whose metrics increased beyond configured thresholds.
-- Stub: always returns no violations (RED phase).
checkLintDelta :: LintConfig -> Delta RippleReportResult -> [LintViolation]
checkLintDelta _ _ = []

-- | OUTPUT_MODES-EDGE-002: Validate that a LintConfig has at least one threshold set.
-- Returns 'LintWithoutThresholds' if no threshold flags were provided.
-- Stub: always accepts config (RED phase).
validateLintConfig :: LintConfig -> Either AppError LintConfig
validateLintConfig cfg = Right cfg
