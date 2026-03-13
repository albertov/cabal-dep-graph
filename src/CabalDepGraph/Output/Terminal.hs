{- | Terminal renderer for query result types.

OUTPUT_MODES-FR-001: The system SHALL produce beautiful, colorful ANSI terminal
output by default, using Unicode box-drawing characters, sparklines, and
color-coded severity indicators.

OUTPUT_MODES-FR-002: The system SHALL support @--no-color@ to disable ANSI
output. The system SHALL automatically fall back to graceful plain-text output
(no ANSI escapes, ASCII-only box-drawing) when stdout is a pipe, when the
@NO_COLOR@ env var is set, or when @TERM=dumb@.

All renderers are pure, deterministic, and return 'Data.Text.Text'.
-}
module CabalDepGraph.Output.Terminal (
    resolveColorMode,
    renderBlastRadiusTerminal,
    renderWhyDependsTerminal,
    renderDepthTerminal,
    renderHubScoreTerminal,
    renderRippleReportTerminal,
) where

import CabalDepGraph.Output.Types (ColorMode (..))
import CabalDepGraph.Score.Types (
    BlastRadiusResult,
    DepthResult,
    HubScoreResult,
    RippleReportResult,
    WhyDependsResult,
 )
import Data.Text (Text)

------------------------------------------------------------------------
-- Color-mode resolution
------------------------------------------------------------------------

{- | Resolve the effective 'ColorMode' given user preference and environment.

OUTPUT_MODES-FR-002 / OUTPUT_MODES-SC-002 / OUTPUT_MODES-SC-003
/ OUTPUT_MODES-SC-004 / OUTPUT_MODES-SC-005

@resolveColorMode mode isTTY noColorEnv termEnv@

Rules (in priority order):
  1. 'Color' or 'NoColor' explicit preference is returned unchanged.
  2. 'Auto' + @NO_COLOR@ env var is @Just _@ → 'NoColor'.
  3. 'Auto' + @TERM=dumb@ → 'NoColor'.
  4. 'Auto' + stdout is not a TTY → 'NoColor'.
  5. 'Auto' + TTY with color support → 'Color'.

STUB: Returns 'NoColor' always — behaviorally wrong for the Color/Auto+TTY case.
-}
resolveColorMode ::
    -- | User-specified mode (@Auto@, @Color@, @NoColor@)
    ColorMode ->
    -- | Is stdout a TTY?
    Bool ->
    -- | Value of @NO_COLOR@ env var (if set)
    Maybe Text ->
    -- | Value of @TERM@ env var (if set)
    Maybe Text ->
    ColorMode
resolveColorMode _mode _isTTY _noColorEnv _termEnv = NoColor

------------------------------------------------------------------------
-- Terminal renderers  (stub implementations — behaviorally wrong)
------------------------------------------------------------------------

{- | Render a 'BlastRadiusResult' as plain or ANSI-colored terminal text.

OUTPUT_MODES-FR-001 / OUTPUT_MODES-FR-002 / OUTPUT_MODES-SC-001
/ OUTPUT_MODES-SC-002 / OUTPUT_MODES-SC-017

STUB: Returns 'mempty' — snapshot assertions will fail.
-}
renderBlastRadiusTerminal :: ColorMode -> BlastRadiusResult -> Text
renderBlastRadiusTerminal _mode _result = mempty

{- | Render a 'WhyDependsResult' as plain or ANSI-colored terminal text.

OUTPUT_MODES-FR-001 / OUTPUT_MODES-FR-002 / OUTPUT_MODES-SC-001
/ OUTPUT_MODES-SC-002 / OUTPUT_MODES-SC-017

STUB: Returns 'mempty' — snapshot assertions will fail.
-}
renderWhyDependsTerminal :: ColorMode -> WhyDependsResult -> Text
renderWhyDependsTerminal _mode _result = mempty

{- | Render a 'DepthResult' as plain or ANSI-colored terminal text.

OUTPUT_MODES-FR-001 / OUTPUT_MODES-FR-002 / OUTPUT_MODES-SC-001
/ OUTPUT_MODES-SC-002 / OUTPUT_MODES-SC-017

STUB: Returns 'mempty' — snapshot assertions will fail.
-}
renderDepthTerminal :: ColorMode -> DepthResult -> Text
renderDepthTerminal _mode _result = mempty

{- | Render a 'HubScoreResult' as plain or ANSI-colored terminal text.

OUTPUT_MODES-FR-001 / OUTPUT_MODES-FR-002 / OUTPUT_MODES-SC-001
/ OUTPUT_MODES-SC-002 / OUTPUT_MODES-SC-017

STUB: Returns 'mempty' — snapshot assertions will fail.
-}
renderHubScoreTerminal :: ColorMode -> HubScoreResult -> Text
renderHubScoreTerminal _mode _result = mempty

{- | Render a 'RippleReportResult' as plain or ANSI-colored terminal text.

OUTPUT_MODES-FR-001 / OUTPUT_MODES-FR-002 / OUTPUT_MODES-SC-001
/ OUTPUT_MODES-SC-002 / OUTPUT_MODES-SC-017

STUB: Returns 'mempty' — snapshot assertions will fail.
-}
renderRippleReportTerminal :: ColorMode -> RippleReportResult -> Text
renderRippleReportTerminal _mode _result = mempty
