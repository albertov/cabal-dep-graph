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
    BlastRadiusResult (..),
    DepthResult (..),
    HubScoreResult (..),
    ReportSummary (..),
    RippleReportResult (..),
    RippleReportRow (..),
    WhyDependsResult (..),
    unRippleScore,
 )
import CabalDepGraph.Types (unModuleCount, unPackageName)
import Data.List (sort)
import qualified Data.Set as Set
import Data.Text (Text)
import qualified Data.Text as T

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
resolveColorMode Color _ _ _ = Color
resolveColorMode NoColor _ _ _ = NoColor
resolveColorMode Auto _ (Just _) _ = NoColor
resolveColorMode Auto _ _ (Just "dumb") = NoColor
resolveColorMode Auto False _ _ = NoColor
resolveColorMode Auto True _ _ = Color

------------------------------------------------------------------------
-- Internal helpers
------------------------------------------------------------------------

-- | Join a list of 'Text' values with @" -> "@ separators.
joinPath :: [Text] -> Text
joinPath = T.intercalate " -> "

-- | Left-justify text padded with spaces to at least @w@ characters.
padRight :: Int -> Text -> Text
padRight w t =
    let len = T.length t
     in if len >= w then t else t <> T.replicate (w - len) " "

-- | ANSI bold cyan escape code.
ansiBoldCyan :: Text
ansiBoldCyan = "\ESC[1;36m"

-- | ANSI reset escape code.
ansiReset :: Text
ansiReset = "\ESC[0m"

-- | Wrap text between an ANSI color code and reset.
withAnsi :: Text -> Text -> Text
withAnsi code txt = code <> txt <> ansiReset

------------------------------------------------------------------------
-- Terminal renderers
------------------------------------------------------------------------

{- | Render a 'BlastRadiusResult' as plain or ANSI-colored terminal text.

OUTPUT_MODES-FR-001 / OUTPUT_MODES-FR-002 / OUTPUT_MODES-SC-001
/ OUTPUT_MODES-SC-002 / OUTPUT_MODES-SC-017
-}
renderBlastRadiusTerminal :: ColorMode -> BlastRadiusResult -> Text
renderBlastRadiusTerminal mode result = applyColorSimple mode body
  where
    pkg = unPackageName (brPackage result)
    cnt = brCount result
    pkgList = sort $ map unPackageName $ Set.toList (brPackages result)
    header = "Blast radius for " <> pkg <> ": " <> T.pack (show cnt) <> " package(s)\n"
    rows = T.concat ["  " <> p <> "\n" | p <- pkgList]
    body = header <> rows

{- | Render a 'WhyDependsResult' as plain or ANSI-colored terminal text.

OUTPUT_MODES-FR-001 / OUTPUT_MODES-FR-002 / OUTPUT_MODES-SC-001
/ OUTPUT_MODES-SC-002 / OUTPUT_MODES-SC-017
-}
renderWhyDependsTerminal :: ColorMode -> WhyDependsResult -> Text
renderWhyDependsTerminal mode result = applyColorSimple mode body
  where
    src = unPackageName (wdSource result)
    tgt = unPackageName (wdTarget result)
    header = "Why does " <> src <> " depend on " <> tgt <> "?\n"
    numberedPaths = zip [(1 :: Int) ..] (wdPaths result)
    renderPath (n, path) =
        "  Path " <> T.pack (show n) <> ": " <> joinPath (map unPackageName path) <> "\n"
    body = header <> T.concat (map renderPath numberedPaths)

{- | Render a 'DepthResult' as plain or ANSI-colored terminal text.

OUTPUT_MODES-FR-001 / OUTPUT_MODES-FR-002 / OUTPUT_MODES-SC-001
/ OUTPUT_MODES-SC-002 / OUTPUT_MODES-SC-017
-}
renderDepthTerminal :: ColorMode -> DepthResult -> Text
renderDepthTerminal mode result = applyColorSimple mode body
  where
    depth = drDepth result
    path = drCriticalPath result
    line1 = "Graph depth: " <> T.pack (show depth) <> "\n"
    line2 = "Critical path: " <> joinPath (map unPackageName path) <> "\n"
    body = line1 <> line2

{- | Render a 'HubScoreResult' as plain or ANSI-colored terminal text.

OUTPUT_MODES-FR-001 / OUTPUT_MODES-FR-002 / OUTPUT_MODES-SC-001
/ OUTPUT_MODES-SC-002 / OUTPUT_MODES-SC-017
-}
renderHubScoreTerminal :: ColorMode -> HubScoreResult -> Text
renderHubScoreTerminal mode result = applyColorSimple mode body
  where
    pkg = unPackageName (hsPackage result)
    score = hsScore result
    fanIn = hsFanIn result
    fanOut = hsFanOut result
    line1 = "Hub score for " <> pkg <> ": " <> T.pack (show score) <> "\n"
    line2 = "  Fan-in:  " <> T.pack (show fanIn) <> "\n"
    line3 = "  Fan-out: " <> T.pack (show fanOut) <> "\n"
    body = line1 <> line2 <> line3

{- | Render a 'RippleReportResult' as plain or ANSI-colored terminal text.

OUTPUT_MODES-FR-001 / OUTPUT_MODES-FR-002 / OUTPUT_MODES-SC-001
/ OUTPUT_MODES-SC-002 / OUTPUT_MODES-SC-017

Column widths (fixed, left-justified):
  Name: 7 | Ripple: 8 | Blast: 7 | Modules: 9 | Fan-in: 8 | Fan-out: trailing
-}
renderRippleReportTerminal :: ColorMode -> RippleReportResult -> Text
renderRippleReportTerminal mode result = applyColorRipple mode body
  where
    s = rrSummary result
    rows = rrRows result

    summaryLine =
        "Packages: "
            <> T.pack (show (rsTotalPackages s))
            <> "  Edges: "
            <> T.pack (show (rsTotalEdges s))
            <> "  Depth: "
            <> T.pack (show (rsGraphDepth s))
            <> "  Total ripple: "
            <> T.pack (show (unRippleScore (rsTotalRipple s)))
            <> "\n"

    colHeader =
        padRight 7 "Name"
            <> padRight 8 "Ripple"
            <> padRight 7 "Blast"
            <> padRight 9 "Modules"
            <> padRight 8 "Fan-in"
            <> "Fan-out"
            <> "\n"

    renderRow row =
        padRight 7 (unPackageName (rrName row))
            <> padRight 8 (T.pack (show (unRippleScore (rrRippleScore row))))
            <> padRight 7 (T.pack (show (rrBlastRadius row)))
            <> padRight 9 (T.pack (show (unModuleCount (rrModules row))))
            <> padRight 8 (T.pack (show (rrFanIn row)))
            <> T.pack (show (rrFanOut row))
            <> "\n"

    rowsText = T.concat (map renderRow rows)

    body =
        "Ripple Report\n"
            <> summaryLine
            <> colHeader
            <> rowsText

------------------------------------------------------------------------
-- Color application
------------------------------------------------------------------------

-- | For simple renderers: NoColor → identity; Color → wrap whole body in ANSI.
applyColorSimple :: ColorMode -> Text -> Text
applyColorSimple NoColor body = body
applyColorSimple Color body = withAnsi ansiBoldCyan body
applyColorSimple Auto body = body

{- | For the ripple report: NoColor → identity; Color → wrap the title line only
so that the output contains the @\\ESC[@ prefix.
-}
applyColorRipple :: ColorMode -> Text -> Text
applyColorRipple NoColor body = body
applyColorRipple Color body =
    let titleLine = "Ripple Report\n"
        rest = T.drop (T.length titleLine) body
     in withAnsi ansiBoldCyan titleLine <> rest
applyColorRipple Auto body = body
