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
    renderWhyDependsDeltaTerminal,
    renderDepthTerminal,
    renderHubScoreTerminal,
    renderRippleReportTerminal,

    -- * Stub renderers (DEP_WEIGHT-EDGE-002 / RIPPLE_SCORE-EDGE-001)
    renderDepWeightTerminal,
    renderRippleScoreTerminal,

    -- * Delta / evolution terminal helpers (cabal-graph-9mb.9.3)
    renderDeltaTerminalSuffix,
    renderEvolutionSeriesTerminal,
) where

import CabalDepGraph.Output.Types (ColorMode (..))
import CabalDepGraph.Query.WhyDepends (annotateWhyDependsDeltaPaths, collapseWhyDependsPaths)
import CabalDepGraph.Score.Types (
    BlastRadiusResult (..),
    DepWeightResult (..),
    DepthResult (..),
    HubScoreResult (..),
    ReportSummary (..),
    RippleReportResult (..),
    RippleReportRow (..),
    RippleScoreResult (..),
    WhyDependsPath (..),
    WhyDependsResult (..),
    WhyDependsTreeNode (..),
    WhyPathAnnotation (..),
    unRippleScore,
 )
import CabalDepGraph.Types (
    Delta (..),
    DeltaAnnotation (..),
    EvolutionPoint (..),
    EvolutionState (..),
    EvolutionValue (..),
    unCommitSHA,
    unModuleCount,
    unPackageName,
 )
import Data.List (sort)
import qualified Data.List.NonEmpty as NE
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

-- | ANSI bold yellow escape code (used for headers).
ansiBoldYellow :: Text
ansiBoldYellow = "\ESC[1;33m"

-- | ANSI bold green escape code (used for low-intensity rows).
ansiBoldGreen :: Text
ansiBoldGreen = "\ESC[0;32m"

-- | ANSI bold red escape code (used for high-intensity rows).
ansiBoldRed :: Text
ansiBoldRed = "\ESC[1;31m"

-- | ANSI bold magenta escape code (used for medium-intensity rows).
ansiBoldMagenta :: Text
ansiBoldMagenta = "\ESC[0;35m"

-- | ANSI reset escape code.
ansiReset :: Text
ansiReset = "\ESC[0m"

-- | Wrap text between an ANSI color code and reset.
withAnsi :: Text -> Text -> Text
withAnsi code txt = code <> txt <> ansiReset

-- | Box-drawing horizontal separator of given width.
boxHRule :: Int -> Text
boxHRule w = T.replicate w "─"

-- | Top border: ┌──...──┐
boxTop :: Int -> Text
boxTop w = "┌" <> boxHRule w <> "┐"

-- | Bottom border: └──...──┘
boxBottom :: Int -> Text
boxBottom w = "└" <> boxHRule w <> "┘"

-- | Mid-divider: ├──...──┤
boxMid :: Int -> Text
boxMid w = "├" <> boxHRule w <> "┤"

------------------------------------------------------------------------
-- Sparkline / ripple intensity glyph
------------------------------------------------------------------------

{- | Map a normalised ripple score (0..1) to a sparkline glyph.

The eight block elements provide a visual ripple-intensity indicator:
  0     → ▁  (very low)
  0.125 → ▂
  0.25  → ▃
  0.375 → ▄
  0.5   → ▅
  0.625 → ▆
  0.75  → ▇
  >0.75 → █  (maximum)

OUTPUT_MODES-FR-001: visual indicator for ripple intensity.
-}
sparkGlyph :: Double -> Text
sparkGlyph ratio
    | ratio <= 0.0 = "▁"
    | ratio <= 0.125 = "▂"
    | ratio <= 0.25 = "▃"
    | ratio <= 0.375 = "▄"
    | ratio <= 0.5 = "▅"
    | ratio <= 0.625 = "▆"
    | ratio <= 0.75 = "▇"
    | otherwise = "█"

-- | Compute normalised ripple intensity (clamped to [0,1]).
rippleRatio :: Int -> Int -> Double
rippleRatio _score 0 = 0.0
rippleRatio score maxScore = min 1.0 (fromIntegral score / fromIntegral maxScore)

-- | Select an ANSI colour for a row based on normalised ripple intensity.
rippleColor :: Double -> Text
rippleColor ratio
    | ratio <= 0.25 = ansiBoldGreen
    | ratio <= 0.6 = ansiBoldMagenta
    | otherwise = ansiBoldRed

------------------------------------------------------------------------
-- Terminal renderers
------------------------------------------------------------------------

{- | Render a 'BlastRadiusResult' as plain or ANSI-colored terminal text.

OUTPUT_MODES-FR-001 / OUTPUT_MODES-FR-002 / OUTPUT_MODES-SC-001
/ OUTPUT_MODES-SC-002 / OUTPUT_MODES-SC-017
-}
renderBlastRadiusTerminal :: ColorMode -> BlastRadiusResult -> Text
renderBlastRadiusTerminal NoColor result = blastRadiusPlain result
renderBlastRadiusTerminal Auto result = blastRadiusPlain result
renderBlastRadiusTerminal Color result = blastRadiusColor result

-- | Plain (NoColor) blast-radius rendering.
blastRadiusPlain :: BlastRadiusResult -> Text
blastRadiusPlain result =
    let pkg = unPackageName (brPackage result)
        cnt = brCount result
        pkgList = sort $ map unPackageName $ Set.toList (brPackages result)
        header = "Blast Radius for " <> pkg <> ": " <> T.pack (show cnt) <> " package(s)\n"
        rows = T.concat ["  " <> p <> "\n" | p <- pkgList]
     in header <> rows

-- | Color blast-radius rendering with box-drawing structure.
blastRadiusColor :: BlastRadiusResult -> Text
blastRadiusColor result =
    let pkg = unPackageName (brPackage result)
        cnt = brCount result
        pkgList = sort $ map unPackageName $ Set.toList (brPackages result)
        w = 40
        headerContent = "Blast radius: " <> pkg
        countContent = "Affected packages: " <> T.pack (show cnt)
        topBorder = withAnsi ansiBoldCyan (boxTop w) <> "\n"
        headerLine = withAnsi ansiBoldCyan "│" <> withAnsi ansiBoldYellow (padRight w headerContent) <> withAnsi ansiBoldCyan "│" <> "\n"
        countLine = withAnsi ansiBoldCyan "│" <> padRight w countContent <> withAnsi ansiBoldCyan "│" <> "\n"
        midBorder = withAnsi ansiBoldCyan (boxMid w) <> "\n"
        rowLines = T.concat [withAnsi ansiBoldCyan "│" <> padRight w ("  " <> p) <> withAnsi ansiBoldCyan "│" <> "\n" | p <- pkgList]
        bottomBorder = withAnsi ansiBoldCyan (boxBottom w) <> "\n"
     in topBorder <> headerLine <> countLine <> midBorder <> rowLines <> bottomBorder

{- | Render a 'WhyDependsResult' as plain or ANSI-colored terminal text.

OUTPUT_MODES-FR-001 / OUTPUT_MODES-FR-002 / OUTPUT_MODES-SC-001
/ OUTPUT_MODES-SC-002 / OUTPUT_MODES-SC-017
-}
renderWhyDependsTerminal :: ColorMode -> WhyDependsResult -> Text
renderWhyDependsTerminal NoColor result = whyDependsPlain result
renderWhyDependsTerminal Auto result = whyDependsPlain result
renderWhyDependsTerminal Color result = whyDependsColor result

{- | Plain (NoColor) why-depends rendering.
WHY_DEPENDS-FR-002: collapses shared path prefixes via 'collapseWhyDependsPaths'.
-}
whyDependsPlain :: WhyDependsResult -> Text
whyDependsPlain result =
    let src = unPackageName (wdSource result)
        tgt = unPackageName (wdTarget result)
        header = "Why does " <> src <> " depend on " <> tgt <> "?\n"
        annotated =
            [ WhyDependsPath ne WhyPathUnchanged
            | p <- wdPaths result
            , Just ne <- [NE.nonEmpty p]
            ]
        treeText = case NE.nonEmpty annotated of
            Nothing -> "  (no dependency paths)\n"
            Just ne ->
                let tree = collapseWhyDependsPaths ne
                 in renderNonDeltaTreeTerminal "" 1 tree
        truncationNotice =
            if wdTruncated result && wdTruncatedCount result > 0
                then
                    "  ("
                        <> T.pack (show (wdTruncatedCount result))
                        <> " additional paths truncated)\n"
                else ""
     in header <> treeText <> truncationNotice

{- | Color why-depends rendering with box-drawing structure.
WHY_DEPENDS-FR-002: collapses shared path prefixes via 'collapseWhyDependsPaths'.
-}
whyDependsColor :: WhyDependsResult -> Text
whyDependsColor result =
    let src = unPackageName (wdSource result)
        tgt = unPackageName (wdTarget result)
        w = 50
        headerContent = "Why does " <> src <> " depend on " <> tgt <> "?"
        annotated =
            [ WhyDependsPath ne WhyPathUnchanged
            | p <- wdPaths result
            , Just ne <- [NE.nonEmpty p]
            ]
        treeText = case NE.nonEmpty annotated of
            Nothing -> ""
            Just ne ->
                let tree = collapseWhyDependsPaths ne
                 in renderNonDeltaTreeTerminal "" 1 tree
        renderTreeLine line =
            withAnsi ansiBoldCyan "│"
                <> padRight w ("  " <> line)
                <> withAnsi ansiBoldCyan "│"
                <> "\n"
        pathLines =
            T.concat $
                map renderTreeLine $
                    filter (not . T.null) $
                        T.lines treeText
        truncationLine =
            if wdTruncated result && wdTruncatedCount result > 0
                then
                    withAnsi ansiBoldCyan "│"
                        <> withAnsi
                            ansiBoldYellow
                            ( padRight
                                w
                                ( "  "
                                    <> T.pack (show (wdTruncatedCount result))
                                    <> " additional paths truncated"
                                )
                            )
                        <> withAnsi ansiBoldCyan "│"
                        <> "\n"
                else ""
        topBorder = withAnsi ansiBoldCyan (boxTop w) <> "\n"
        headerLine = withAnsi ansiBoldCyan "│" <> withAnsi ansiBoldYellow (padRight w headerContent) <> withAnsi ansiBoldCyan "│" <> "\n"
        midBorder = withAnsi ansiBoldCyan (boxMid w) <> "\n"
        bottomBorder = withAnsi ansiBoldCyan (boxBottom w) <> "\n"
     in topBorder <> headerLine <> midBorder <> pathLines <> truncationLine <> bottomBorder

{- | Render a 'DepthResult' as plain or ANSI-colored terminal text.

OUTPUT_MODES-FR-001 / OUTPUT_MODES-FR-002 / OUTPUT_MODES-SC-001
/ OUTPUT_MODES-SC-002 / OUTPUT_MODES-SC-017
-}
renderDepthTerminal :: ColorMode -> DepthResult -> Text
renderDepthTerminal NoColor result = depthPlain result
renderDepthTerminal Auto result = depthPlain result
renderDepthTerminal Color result = depthColor result

-- | Plain (NoColor) depth rendering.
depthPlain :: DepthResult -> Text
depthPlain result =
    let depth = drDepth result
        path = drCriticalPath result
        line1 = "Graph depth: " <> T.pack (show depth) <> "\n"
        line2 = "Critical path: " <> joinPath (map unPackageName path) <> "\n"
     in line1 <> line2

-- | Color depth rendering with box-drawing structure.
depthColor :: DepthResult -> Text
depthColor result =
    let depth = drDepth result
        path = drCriticalPath result
        w = 50
        depthContent = "Graph depth: " <> T.pack (show depth)
        pathContent = "Critical path: " <> joinPath (map unPackageName path)
        topBorder = withAnsi ansiBoldCyan (boxTop w) <> "\n"
        depthLine = withAnsi ansiBoldCyan "│" <> withAnsi ansiBoldYellow (padRight w depthContent) <> withAnsi ansiBoldCyan "│" <> "\n"
        pathLine = withAnsi ansiBoldCyan "│" <> padRight w pathContent <> withAnsi ansiBoldCyan "│" <> "\n"
        bottomBorder = withAnsi ansiBoldCyan (boxBottom w) <> "\n"
     in topBorder <> depthLine <> pathLine <> bottomBorder

{- | Render a 'HubScoreResult' as plain or ANSI-colored terminal text.

OUTPUT_MODES-FR-001 / OUTPUT_MODES-FR-002 / OUTPUT_MODES-SC-001
/ OUTPUT_MODES-SC-002 / OUTPUT_MODES-SC-017
-}
renderHubScoreTerminal :: ColorMode -> HubScoreResult -> Text
renderHubScoreTerminal NoColor result = hubScorePlain result
renderHubScoreTerminal Auto result = hubScorePlain result
renderHubScoreTerminal Color result = hubScoreColor result

-- | Plain (NoColor) hub-score rendering.
hubScorePlain :: HubScoreResult -> Text
hubScorePlain result =
    let pkg = unPackageName (hsPackage result)
        score = hsScore result
        fanIn = hsFanIn result
        fanOut = hsFanOut result
        line1 = "Hub score for " <> pkg <> ": " <> T.pack (show score) <> "\n"
        line2 = "  Fan-in:  " <> T.pack (show fanIn) <> "\n"
        line3 = "  Fan-out: " <> T.pack (show fanOut) <> "\n"
     in line1 <> line2 <> line3

-- | Color hub-score rendering with box-drawing structure.
hubScoreColor :: HubScoreResult -> Text
hubScoreColor result =
    let pkg = unPackageName (hsPackage result)
        score = hsScore result
        fanIn = hsFanIn result
        fanOut = hsFanOut result
        w = 40
        headerContent = "Hub score: " <> pkg
        scoreContent = "Score: " <> T.pack (show score)
        fanInContent = "Fan-in:  " <> T.pack (show fanIn)
        fanOutContent = "Fan-out: " <> T.pack (show fanOut)
        topBorder = withAnsi ansiBoldCyan (boxTop w) <> "\n"
        headerLine = withAnsi ansiBoldCyan "│" <> withAnsi ansiBoldYellow (padRight w headerContent) <> withAnsi ansiBoldCyan "│" <> "\n"
        midBorder = withAnsi ansiBoldCyan (boxMid w) <> "\n"
        scoreLine = withAnsi ansiBoldCyan "│" <> withAnsi ansiBoldMagenta (padRight w scoreContent) <> withAnsi ansiBoldCyan "│" <> "\n"
        fanInLine = withAnsi ansiBoldCyan "│" <> padRight w fanInContent <> withAnsi ansiBoldCyan "│" <> "\n"
        fanOutLine = withAnsi ansiBoldCyan "│" <> padRight w fanOutContent <> withAnsi ansiBoldCyan "│" <> "\n"
        bottomBorder = withAnsi ansiBoldCyan (boxBottom w) <> "\n"
     in topBorder <> headerLine <> midBorder <> scoreLine <> fanInLine <> fanOutLine <> bottomBorder

{- | Render a 'RippleReportResult' as plain or ANSI-colored terminal text.

OUTPUT_MODES-FR-001 / OUTPUT_MODES-FR-002 / OUTPUT_MODES-SC-001
/ OUTPUT_MODES-SC-002 / OUTPUT_MODES-SC-017

Color mode adds:
  - Unicode box-drawing border (┌ ┬ └ │ ─)
  - ANSI styling on title and header sections
  - A sparkline glyph (▁▂▃▄▅▆▇█) per row indicating ripple intensity
  - Row color grading: green (low) → magenta (medium) → red (high)

NoColor mode column widths (fixed, left-justified):
  Name: 7 | Ripple: 8 | Blast: 7 | Modules: 9 | Fan-in: 8 | Fan-out: trailing
-}
renderRippleReportTerminal :: ColorMode -> RippleReportResult -> Text
renderRippleReportTerminal NoColor result = rippleReportPlain result
renderRippleReportTerminal Auto result = rippleReportPlain result
renderRippleReportTerminal Color result = rippleReportColor result

-- | Plain (NoColor) ripple report rendering — preserved exactly.
rippleReportPlain :: RippleReportResult -> Text
rippleReportPlain result =
    let s = rrSummary result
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
     in "Ripple Report\n" <> summaryLine <> colHeader <> rowsText

-- | Color ripple report rendering with box-drawing, sparklines, and graded ANSI colors.
rippleReportColor :: RippleReportResult -> Text
rippleReportColor result =
    let s = rrSummary result
        rows = rrRows result
        -- Width inside the box (excluding the two │ characters)
        innerW = 58

        -- Find maximum ripple score for normalisation
        maxScore =
            if null rows
                then 1
                else maximum (map (unRippleScore . rrRippleScore) rows)

        -- Title line
        titleContent = " Ripple Report"
        titleLine =
            withAnsi ansiBoldCyan "│"
                <> withAnsi ansiBoldYellow (padRight innerW titleContent)
                <> withAnsi ansiBoldCyan "│"
                <> "\n"

        -- Summary line
        summaryContent =
            " Packages: "
                <> T.pack (show (rsTotalPackages s))
                <> "  Edges: "
                <> T.pack (show (rsTotalEdges s))
                <> "  Depth: "
                <> T.pack (show (rsGraphDepth s))
                <> "  Ripple: "
                <> T.pack (show (unRippleScore (rsTotalRipple s)))
        summaryLine =
            withAnsi ansiBoldCyan "│"
                <> padRight innerW summaryContent
                <> withAnsi ansiBoldCyan "│"
                <> "\n"

        -- Column header
        -- Columns: ▪ | Name(10) | Ripple(8) | Blast(7) | Modules(9) | Fan-in(8) | Fan-out
        colHeaderContent =
            " "
                <> padRight 2 "▪"
                <> padRight 12 "Name"
                <> padRight 9 "Ripple"
                <> padRight 8 "Blast"
                <> padRight 10 "Modules"
                <> padRight 9 "Fan-in"
                <> "Fan-out"
        colHeaderLine =
            withAnsi ansiBoldCyan "│"
                <> withAnsi ansiBoldYellow (padRight innerW colHeaderContent)
                <> withAnsi ansiBoldCyan "│"
                <> "\n"

        -- Each data row with sparkline and color
        renderColorRow row =
            let score = unRippleScore (rrRippleScore row)
                ratio = rippleRatio score maxScore
                glyph = sparkGlyph ratio
                color = rippleColor ratio
                rowContent =
                    " "
                        <> glyph
                        <> " "
                        <> padRight 12 (unPackageName (rrName row))
                        <> padRight 9 (T.pack (show score))
                        <> padRight 8 (T.pack (show (rrBlastRadius row)))
                        <> padRight 10 (T.pack (show (unModuleCount (rrModules row))))
                        <> padRight 9 (T.pack (show (rrFanIn row)))
                        <> T.pack (show (rrFanOut row))
             in withAnsi ansiBoldCyan "│"
                    <> withAnsi color (padRight innerW rowContent)
                    <> withAnsi ansiBoldCyan "│"
                    <> "\n"

        topBorder = withAnsi ansiBoldCyan (boxTop innerW) <> "\n"
        midBorder1 = withAnsi ansiBoldCyan (boxMid innerW) <> "\n"
        midBorder2 = withAnsi ansiBoldCyan (boxMid innerW) <> "\n"
        bottomBorder = withAnsi ansiBoldCyan (boxBottom innerW) <> "\n"
        rowLines = T.concat (map renderColorRow rows)
     in topBorder
            <> titleLine
            <> midBorder1
            <> summaryLine
            <> midBorder2
            <> colHeaderLine
            <> withAnsi ansiBoldCyan (boxMid innerW)
            <> "\n"
            <> rowLines
            <> bottomBorder

------------------------------------------------------------------------
-- Why-depends delta renderer
------------------------------------------------------------------------

{- | Render a 'WhyDependsTreeNode' recursively for non-delta terminal output.

No annotation markers are shown — this is for plain why-depends output
where all paths are implicitly present.  Internal-node chains are
compressed with " -> " on one line until a branch or terminal is reached,
so shared prefixes appear exactly once.

WHY_DEPENDS-FR-002 / WHY_DEPENDS-SC-004
-}
renderNonDeltaTreeTerminal :: Text -> Int -> WhyDependsTreeNode -> Text
renderNonDeltaTreeTerminal prefix depth node =
    let indent = T.replicate (depth * 2) " "
        chainedPkg =
            if T.null prefix
                then unPackageName (wdtnPackage node)
                else prefix <> " -> " <> unPackageName (wdtnPackage node)
     in case node of
            WhyDependsInternal _pkg children ->
                case NE.toList children of
                    [single] ->
                        -- Single child: continue chaining on the same line.
                        renderNonDeltaTreeTerminal chainedPkg depth single
                    _ ->
                        -- Multiple children: flush the chain, then branch.
                        indent
                            <> chainedPkg
                            <> "\n"
                            <> T.concat
                                ( map
                                    (renderNonDeltaTreeTerminal "" (depth + 1))
                                    (NE.toList children)
                                )
            WhyDependsTerminalLeaf _pkg _ann ->
                indent <> chainedPkg <> "\n"
            WhyDependsTerminalBranch _pkg _ann children ->
                indent
                    <> chainedPkg
                    <> "\n"
                    <> T.concat
                        ( map
                            (renderNonDeltaTreeTerminal "" (depth + 1))
                            (NE.toList children)
                        )

{- | Render a delta 'WhyDependsResult' (base vs head) as plain or ANSI-coloured
terminal output, annotating each path as NEW, REMOVED, or UNCHANGED.

Paths sharing a common prefix are collapsed into a tree so that the shared
prefix appears only once (WHY_DEPENDS-FR-002 / WHY_DEPENDS-SC-004).  Each
terminal (leaf/branch) node is prefixed with its annotation marker
(NEW / REMOVED / UNCHANGED) as required by WHY_DEPENDS-FR-003 / WHY_DEPENDS-SC-005.

The rendering joins internal-node chains with " -> " on one line, branching
when there are multiple children.

WHY_DEPENDS-FR-002 / WHY_DEPENDS-SC-004 / WHY_DEPENDS-FR-003 / WHY_DEPENDS-SC-005
-}
renderWhyDependsDeltaTerminal :: ColorMode -> Delta WhyDependsResult -> Text
renderWhyDependsDeltaTerminal colorMode delta =
    let baseResult = deltaBase delta
        headResult = deltaHead delta
        src = unPackageName (wdSource headResult)
        tgt = unPackageName (wdTarget headResult)
        annotated = annotateWhyDependsDeltaPaths baseResult headResult
        header = "Why does " <> src <> " depend on " <> tgt <> "? (delta)\n"
        treeText = case NE.nonEmpty annotated of
            Nothing -> "  (no dependency paths)\n"
            Just ne ->
                let tree = collapseWhyDependsPaths ne
                 in renderTreeTerminal colorMode "" 0 tree
     in header <> treeText

{- | Render a 'WhyDependsTreeNode' recursively for terminal output.

Internal nodes are chained with " -> " on the same line until a branch
or terminal is reached, ensuring that common prefixes (e.g. "app -> api")
appear exactly once in the output.
-}
renderTreeTerminal :: ColorMode -> Text -> Int -> WhyDependsTreeNode -> Text
renderTreeTerminal colorMode prefix depth node =
    let indent = T.replicate (depth * 2) " "
        chainedPkg =
            if T.null prefix
                then unPackageName (wdtnPackage node)
                else prefix <> " -> " <> unPackageName (wdtnPackage node)
     in case node of
            WhyDependsInternal _pkg children ->
                case NE.toList children of
                    [single] ->
                        -- Single child: continue chaining on the same line
                        renderTreeTerminal colorMode chainedPkg depth single
                    _ ->
                        -- Multiple children: flush the prefix line, then branch
                        indent
                            <> chainedPkg
                            <> "\n"
                            <> T.concat
                                ( map
                                    (renderTreeTerminal colorMode "" (depth + 1))
                                    (NE.toList children)
                                )
            WhyDependsTerminalLeaf _pkg ann ->
                indent
                    <> "["
                    <> annotationText colorMode ann
                    <> "] "
                    <> chainedPkg
                    <> "\n"
            WhyDependsTerminalBranch _pkg ann children ->
                indent
                    <> "["
                    <> annotationText colorMode ann
                    <> "] "
                    <> chainedPkg
                    <> "\n"
                    <> T.concat
                        ( map
                            (renderTreeTerminal colorMode "" (depth + 1))
                            (NE.toList children)
                        )

-- | Render a 'WhyPathAnnotation' as a short text label.
annotationText :: ColorMode -> WhyPathAnnotation -> Text
annotationText Color WhyPathNew = withAnsi ansiBoldGreen "NEW"
annotationText Color WhyPathRemoved = withAnsi ansiBoldRed "REMOVED"
annotationText Color WhyPathUnchanged = "UNCHANGED"
annotationText _ WhyPathNew = "NEW"
annotationText _ WhyPathRemoved = "REMOVED"
annotationText _ WhyPathUnchanged = "UNCHANGED"

------------------------------------------------------------------------
-- Stub renderers (RED phase — placeholder bodies)
------------------------------------------------------------------------

{- | Render a 'DepWeightResult' as terminal text.

DEP_WEIGHT-EDGE-002: full rendering — GREEN phase.
-}
renderDepWeightTerminal :: ColorMode -> DepWeightResult -> Text
renderDepWeightTerminal _colorMode result =
    let pkg = unPackageName (dwPackage result)
        totalW = unModuleCount (dwTotalWeight result)
        depCnt = dwDependencyCount result
        header = "Dep Weight for " <> pkg <> ": " <> T.pack (show totalW) <> " module(s) across " <> T.pack (show depCnt) <> " dep(s)\n"
        rows = T.concat ["  " <> unPackageName p <> ": " <> T.pack (show (unModuleCount m)) <> "\n" | (p, m) <- dwBreakdown result]
     in header <> rows

{- | Render a 'RippleScoreResult' as terminal text.

RIPPLE_SCORE-EDGE-001: full rendering — GREEN phase.
-}
renderRippleScoreTerminal :: ColorMode -> RippleScoreResult -> Text
renderRippleScoreTerminal _colorMode result =
    let pkg = unPackageName (rsPackage result)
        score = unRippleScore (rsScore result)
        blastCnt = rsBlastRadiusCount result
        header = "Ripple Score for " <> pkg <> ": " <> T.pack (show score) <> " (blast radius: " <> T.pack (show blastCnt) <> ")\n"
        rows = T.concat ["  " <> unPackageName p <> ": " <> T.pack (show (unModuleCount m)) <> "\n" | (p, m) <- rsTopContributors result]
     in header <> rows

------------------------------------------------------------------------
-- Delta / evolution terminal helpers (cabal-graph-9mb.9.3)
------------------------------------------------------------------------

{- | Map a 'DeltaAnnotation' to its short text marker.

Used for both inline suffixes (@"-- delta: \<STATUS\>"@) and evolution
state labels.  Centralised here so Runner and tests share one source of
truth for annotation text.

cabal-graph-9mb.9.3
-}
deltaAnnotationText :: DeltaAnnotation -> Text
deltaAnnotationText New = "NEW"
deltaAnnotationText Removed = "REMOVED"
deltaAnnotationText Changed = "CHANGED"
deltaAnnotationText Unchanged = "UNCHANGED"

{- | Append a @"\\n-- delta: \<STATUS\>"@ suffix to a terminal-rendered value.

This captures the pattern that appears throughout @Runner.runOnGraphDelta@
for blast-radius, dep-weight, ripple-score, depth, and hub-score commands:

@
renderFooTerminal cm result \<\> "\\n-- delta: " \<\> annotationMarker status
@

The newline prefix ensures the suffix appears on its own line, separated
from the base output.

cabal-graph-9mb.9.3 / DELTA_MODE-FR-005
-}
renderDeltaTerminalSuffix :: Text -> DeltaAnnotation -> Text
renderDeltaTerminalSuffix baseText ann =
    baseText <> "\n-- delta: " <> deltaAnnotationText ann

{- | Render an evolution series as newline-separated lines for terminal output.

Format per line: @\<sha\> \<STATE\>[ \<value\>]@

Value is appended only for NEW and PRESENT states (when 'evValue' is @Just@).
ABSENT and REMOVED lines never include a numeric value.

This is the canonical terminal evolution renderer; @Runner.runEvolutionCommand@
routes @Terminal@ output through this function.

cabal-graph-9mb.9.3 / EVOLUTION_MODE-SC-003 / EVOLUTION_MODE-SC-017
-}
renderEvolutionSeriesTerminal :: [EvolutionPoint (EvolutionValue Text)] -> Text
renderEvolutionSeriesTerminal = T.unlines . map renderPoint
  where
    renderPoint pt =
        let sha = unCommitSHA (epCommit pt)
            ev = epValue pt
            stateLabel = case evState ev of
                EvolutionAbsent -> "ABSENT"
                EvolutionNew -> "NEW"
                EvolutionPresent -> "PRESENT"
                EvolutionRemoved -> "REMOVED"
         in case (evState ev, evValue ev) of
                (EvolutionAbsent, _) -> sha <> " " <> stateLabel
                (EvolutionRemoved, _) -> sha <> " " <> stateLabel
                (_, Just v) -> sha <> " " <> stateLabel <> " " <> v
                (_, Nothing) -> sha <> " " <> stateLabel
