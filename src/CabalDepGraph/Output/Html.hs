{-# LANGUAGE QuasiQuotes #-}
{-# LANGUAGE TemplateHaskell #-}

{- | HTML renderers for query result types.

OUTPUT_MODES-FR-004: The CLI SHALL support --html mode that emits self-contained
HTML markup for each command.

OUTPUT_MODES-FR-005: The ripple-report HTML output SHALL include accessible table
semantics and labelling (scope attributes, aria-label).

OUTPUT_MODES-SC-010: Why-depends tree nodes carry data-wd-collapsible markers
for click-to-collapse behaviour (wired by embedded JS).

OUTPUT_MODES-SC-011: Ripple-report table headers carry data-sortable markers
for click-to-sort behaviour (wired by embedded JS).

EVOLUTION_MODE-SC-009/FR-006: renderEvolutionHtml produces an HTML document
with a data-evolution-chart marker for browser-side chart rendering.

All renderers are pure, deterministic, and return 'Data.Text.Text'.
CSS and JS are embedded from separate asset files at compile time via
file-embed / TemplateHaskell (no escaped multi-line literals in source).
-}
module CabalDepGraph.Output.Html (
    renderBlastRadiusHtml,
    renderWhyDependsHtml,
    renderWhyDependsDeltaHtml,
    renderDepthHtml,
    renderHubScoreHtml,
    renderGraphBuildHtml,
    renderRippleReportHtml,
    renderEvolutionHtml,

    -- * Stub renderers (DEP_WEIGHT-EDGE-002 / RIPPLE_SCORE-EDGE-001)
    renderDepWeightHtml,
    renderRippleScoreHtml,
) where

import CabalDepGraph.Build (GraphBuildResult (..), ParseReport (..))
import CabalDepGraph.Graph (unDepGraph)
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
    EvolutionPoint (..),
    EvolutionState (..),
    EvolutionValue (..),
    unCommitSHA,
    unModuleCount,
    unPackageName,
 )
import Data.ByteString (ByteString)
import Data.FileEmbed (embedFile)
import Data.List (sort)
import qualified Data.List.NonEmpty as NE
import qualified Data.Map.Strict as Map
import Data.Maybe (fromMaybe)
import qualified Data.Set as Set
import Data.Text (Text)
import qualified Data.Text as T
import qualified Data.Text.Encoding as TE
import NeatInterpolation (text)

------------------------------------------------------------------------
-- Embedded assets (file-embed / TemplateHaskell)
------------------------------------------------------------------------

-- | Embedded CSS bytes from assets/style.css (compile-time).
embeddedCss :: ByteString
embeddedCss = $(embedFile "src/CabalDepGraph/Output/assets/style.css")

-- | Embedded JS bytes from assets/main.js (compile-time).
embeddedJs :: ByteString
embeddedJs = $(embedFile "src/CabalDepGraph/Output/assets/main.js")

-- | Decoded CSS text.
cssText :: Text
cssText = TE.decodeUtf8 embeddedCss

-- | Decoded JS text.
jsText :: Text
jsText = TE.decodeUtf8 embeddedJs

------------------------------------------------------------------------
-- HTML helpers
------------------------------------------------------------------------

{- | Escape HTML special characters to prevent XSS.
Escapes: & < > " '
-}
escapeHtml :: Text -> Text
escapeHtml =
    T.replace "'" "&#39;"
        . T.replace "\"" "&quot;"
        . T.replace ">" "&gt;"
        . T.replace "<" "&lt;"
        . T.replace "&" "&amp;"

{- | Wrap content in a full self-contained HTML document.
Inlines CSS from assets/style.css and JS from assets/main.js via file-embed.
No external links — fully offline/self-contained.
-}
doc :: Text -> Text -> Text
doc title body =
    let escapedTitle = escapeHtml title
     in [text|
          <!DOCTYPE html>
          <html lang="en">
          <head>
          <meta charset="UTF-8">
          <meta name="viewport" content="width=device-width, initial-scale=1">
          <title>${escapedTitle}</title>
          <style>
          ${cssText}
          </style>
          </head>
          <body>
          ${body}
          <script>
          ${jsText}
          </script>
          </body>
          </html>
          |]

-- | Render a definition list entry.
dl :: Text -> Text -> Text
dl term value =
    "<dt>"
        <> escapeHtml term
        <> "</dt><dd>"
        <> value
        <> "</dd>\n"

{- | Build a table with accessible semantics and sortable column headers.
@accessibleTable label headers rows@

OUTPUT_MODES-SC-011: Each @\<th\>@ carries a @data-sortable@ attribute so the
embedded JS can wire up click-to-sort behaviour.
-}
accessibleTable :: Text -> [Text] -> [[Text]] -> Text
accessibleTable label headers rows =
    "<table aria-label=\""
        <> escapeHtml label
        <> "\">\n"
        <> "<thead>\n<tr>\n"
        <> T.concat (map (\h -> "<th scope=\"col\" data-sortable>" <> escapeHtml h <> "</th>") headers)
        <> "\n</tr>\n</thead>\n"
        <> "<tbody>\n"
        <> T.concat (map renderRow rows)
        <> "</tbody>\n"
        <> "</table>\n"
  where
    renderRow cells =
        "<tr>"
            <> T.concat (map (\c -> "<td>" <> escapeHtml c <> "</td>") cells)
            <> "</tr>\n"

-- | Show an Int as Text.
showT :: (Show a) => a -> Text
showT = T.pack . show

------------------------------------------------------------------------
-- Renderers
------------------------------------------------------------------------

{- | Render a 'BlastRadiusResult' as self-contained HTML markup.

OUTPUT_MODES-FR-004
-}
renderBlastRadiusHtml :: BlastRadiusResult -> Text
renderBlastRadiusHtml result =
    doc title body
  where
    pkg = unPackageName (brPackage result)
    title = "Blast Radius: " <> pkg
    affected = sort $ map unPackageName $ Set.toList (brPackages result)
    body =
        "<h1>Blast Radius</h1>\n"
            <> "<dl>\n"
            <> dl "Package" (escapeHtml pkg)
            <> dl "Affected Count" (showT (brCount result))
            <> "</dl>\n"
            <> "<h2>Affected Packages</h2>\n"
            <> if null affected
                then "<p>No packages affected.</p>\n"
                else
                    "<ul>\n"
                        <> T.concat (map (\p -> "<li>" <> escapeHtml p <> "</li>\n") affected)
                        <> "</ul>\n"

{- | Render a 'WhyDependsResult' as self-contained HTML markup.

Paths sharing a common prefix are collapsed into a tree so that the shared
prefix appears exactly once (WHY_DEPENDS-FR-002 / WHY_DEPENDS-SC-004).

OUTPUT_MODES-FR-004 / WHY_DEPENDS-FR-002
-}
renderWhyDependsHtml :: WhyDependsResult -> Text
renderWhyDependsHtml result =
    doc title body
  where
    src = unPackageName (wdSource result)
    tgt = unPackageName (wdTarget result)
    title = "Why Depends: " <> src <> " -> " <> tgt
    paths = wdPaths result
    annotated =
        [ WhyDependsPath ne WhyPathUnchanged
        | p <- paths
        , Just ne <- [NE.nonEmpty p]
        ]
    treeHtml = case NE.nonEmpty annotated of
        Nothing -> "<p>No dependency paths found.</p>\n"
        Just ne ->
            let tree = collapseWhyDependsPaths ne
             in "<ul>\n" <> renderNonDeltaTreeHtml tree <> "</ul>\n"
    truncationNotice =
        if wdTruncated result && wdTruncatedCount result > 0
            then
                "<p><em>"
                    <> showT (wdTruncatedCount result)
                    <> " additional paths truncated"
                    <> "</em></p>\n"
            else ""
    body =
        "<h1>Why Depends</h1>\n"
            <> "<dl>\n"
            <> dl "Source" (escapeHtml src)
            <> dl "Target" (escapeHtml tgt)
            <> dl "Paths Found" (showT (length paths))
            <> dl "Truncated" (if wdTruncated result then "yes" else "no")
            <> "</dl>\n"
            <> "<h2>Dependency Paths</h2>\n"
            <> if null paths
                then "<p>No dependency paths found.</p>\n"
                else treeHtml <> truncationNotice

{- | Render a 'DepthResult' as self-contained HTML markup.

OUTPUT_MODES-FR-004
-}
renderDepthHtml :: DepthResult -> Text
renderDepthHtml result =
    doc title body
  where
    depth = drDepth result
    path = drCriticalPath result
    title = "Graph Depth: " <> showT depth
    body =
        "<h1>Graph Depth</h1>\n"
            <> "<dl>\n"
            <> dl "Depth (edges)" (showT depth)
            <> dl "Critical Path Length" (showT (length path))
            <> "</dl>\n"
            <> "<h2>Critical Path</h2>\n"
            <> if null path
                then "<p>No path available.</p>\n"
                else
                    "<ol>\n"
                        <> T.concat
                            ( map
                                (\p -> "<li>" <> escapeHtml (unPackageName p) <> "</li>\n")
                                path
                            )
                        <> "</ol>\n"

{- | Render a 'HubScoreResult' as self-contained HTML markup.

OUTPUT_MODES-FR-004
-}
renderHubScoreHtml :: HubScoreResult -> Text
renderHubScoreHtml result =
    doc title body
  where
    pkg = unPackageName (hsPackage result)
    title = "Hub Score: " <> pkg
    body =
        "<h1>Hub Score</h1>\n"
            <> "<dl>\n"
            <> dl "Package" (escapeHtml pkg)
            <> dl "Hub Score" (showT (hsScore result))
            <> dl "Fan-In (dependents)" (showT (hsFanIn result))
            <> dl "Fan-Out (dependencies)" (showT (hsFanOut result))
            <> "</dl>\n"

{- | Render a 'GraphBuildResult' as self-contained HTML markup.

OUTPUT_MODES-FR-004
-}
renderGraphBuildHtml :: GraphBuildResult -> Text
renderGraphBuildHtml result =
    doc title body
  where
    title = "Dependency Graph Build"
    g = unDepGraph (gbrGraph result)
    -- Sort packages for determinism
    pkgList = sort $ Map.keys g
    parseInfo = case gbrParseReport result of
        ParseClean -> "<p>All .cabal files parsed successfully.</p>\n"
        ParseWithErrors errs ->
            "<p>Parse errors encountered:</p>\n<ul>\n"
                <> T.concat
                    ( map
                        (const "<li>Parse error</li>\n")
                        (filter (const True) (T.pack . show <$> [errs]))
                    )
                <> "</ul>\n"
    cabalPaths = sort (gbrCabalPaths result)
    renderPkg pkg =
        let deps = fromMaybe Set.empty (Map.lookup pkg g)
            pkgName = unPackageName pkg
            depNames = sort $ map unPackageName $ Set.toList deps
         in "<li><strong>"
                <> escapeHtml pkgName
                <> "</strong>"
                <> ( if null depNames
                        then " (no internal deps)"
                        else
                            " &#8594; "
                                <> T.intercalate ", " (map escapeHtml depNames)
                   )
                <> "</li>\n"
    body =
        "<h1>Dependency Graph Build</h1>\n"
            <> "<dl>\n"
            <> dl "Total Packages" (showT (Map.size g))
            <> dl "Cabal Files Discovered" (showT (length cabalPaths))
            <> "</dl>\n"
            <> parseInfo
            <> "<h2>Packages</h2>\n"
            <> if null pkgList
                then "<p>No packages found.</p>\n"
                else
                    "<ul>\n"
                        <> T.concat (map renderPkg pkgList)
                        <> "</ul>\n"
                        <> "<h2>Discovered Cabal Files</h2>\n"
                        <> if null cabalPaths
                            then "<p>No cabal files.</p>\n"
                            else
                                "<ul>\n"
                                    <> T.concat
                                        (map (\p -> "<li>" <> escapeHtml (T.pack p) <> "</li>\n") cabalPaths)
                                    <> "</ul>\n"

{- | Render a 'RippleReportResult' as self-contained HTML markup with
accessible table semantics.

OUTPUT_MODES-FR-004 / OUTPUT_MODES-FR-005
-}
renderRippleReportHtml :: RippleReportResult -> Text
renderRippleReportHtml result =
    doc title body
  where
    summary = rrSummary result
    rows = rrRows result
    title = "Ripple Report"
    headers =
        [ "Package"
        , "Ripple Score"
        , "Blast Radius"
        , "Modules"
        , "Fan-In"
        , "Fan-Out"
        ]
    tableRows =
        map
            ( \row ->
                [ unPackageName (rrName row)
                , showT (unRippleScore (rrRippleScore row))
                , showT (rrBlastRadius row)
                , showT (unModuleCount (rrModules row))
                , showT (rrFanIn row)
                , showT (rrFanOut row)
                ]
            )
            rows
    body =
        "<h1>Ripple Report</h1>\n"
            <> "<dl>\n"
            <> dl "Total Packages" (showT (rsTotalPackages summary))
            <> dl "Total Edges" (showT (rsTotalEdges summary))
            <> dl "Graph Depth" (showT (rsGraphDepth summary))
            <> dl "Total Ripple Score" (showT (unRippleScore (rsTotalRipple summary)))
            <> "</dl>\n"
            <> "<h2>Package Rankings</h2>\n"
            <> accessibleTable "Ripple report package rankings" headers tableRows

------------------------------------------------------------------------
-- Why-depends delta HTML renderer
------------------------------------------------------------------------

{- | Render a 'WhyDependsTreeNode' recursively as HTML list items for
non-delta output (no annotation labels shown).

Internal nodes chain with " &#8594; " inline until a branch point, so
shared prefixes appear exactly once in the rendered HTML.

WHY_DEPENDS-FR-002 / WHY_DEPENDS-SC-004 / OUTPUT_MODES-SC-010

Branch nodes (those with children) carry the @data-wd-collapsible@ attribute
so the embedded JS can wire up click-to-toggle behaviour.
-}
renderNonDeltaTreeHtml :: WhyDependsTreeNode -> Text
renderNonDeltaTreeHtml = go ""
  where
    go :: Text -> WhyDependsTreeNode -> Text
    go prefix node =
        let chainedPkg =
                if T.null prefix
                    then escapeHtml (unPackageName (wdtnPackage node))
                    else prefix <> " &#8594; " <> escapeHtml (unPackageName (wdtnPackage node))
         in case node of
                WhyDependsInternal _pkg children ->
                    case NE.toList children of
                        [single] ->
                            -- Single child: continue chaining on the same line.
                            go chainedPkg single
                        _ ->
                            -- Multiple children: flush the chain, then branch.
                            -- OUTPUT_MODES-SC-010: data-wd-collapsible marks branch nodes.
                            "<li data-wd-collapsible>"
                                <> chainedPkg
                                <> "\n<ul>\n"
                                <> T.concat (map (go "") (NE.toList children))
                                <> "</ul>\n</li>\n"
                WhyDependsTerminalLeaf _pkg _ann ->
                    "<li>" <> chainedPkg <> "</li>\n"
                WhyDependsTerminalBranch _pkg _ann children ->
                    -- OUTPUT_MODES-SC-010: data-wd-collapsible marks branch nodes.
                    "<li data-wd-collapsible>"
                        <> chainedPkg
                        <> "\n<ul>\n"
                        <> T.concat (map (go "") (NE.toList children))
                        <> "</ul>\n</li>\n"

{- | Render a delta 'WhyDependsResult' (base vs head) as self-contained HTML
markup, annotating each path as NEW, REMOVED, or UNCHANGED.

Paths sharing a common prefix are collapsed into a tree so that the shared
prefix appears only once (WHY_DEPENDS-FR-002 / WHY_DEPENDS-SC-004).  Each
terminal node is labelled with its annotation (NEW / REMOVED / UNCHANGED)
as required by WHY_DEPENDS-FR-003 / WHY_DEPENDS-SC-005.

WHY_DEPENDS-FR-002 / WHY_DEPENDS-SC-004 / WHY_DEPENDS-FR-003 / WHY_DEPENDS-SC-005
-}
renderWhyDependsDeltaHtml :: Delta WhyDependsResult -> Text
renderWhyDependsDeltaHtml delta =
    doc title body
  where
    baseResult = deltaBase delta
    headResult = deltaHead delta
    src = unPackageName (wdSource headResult)
    tgt = unPackageName (wdTarget headResult)
    title = "Why Depends (delta): " <> src <> " -> " <> tgt
    annotated = annotateWhyDependsDeltaPaths baseResult headResult
    treeHtml = case NE.nonEmpty annotated of
        Nothing -> "<p>No dependency paths found.</p>\n"
        Just ne ->
            let tree = collapseWhyDependsPaths ne
             in "<ul>\n" <> renderTreeHtml tree <> "</ul>\n"
    body =
        "<h1>Why Depends (delta)</h1>\n"
            <> "<dl>\n"
            <> dl "Source" (escapeHtml src)
            <> dl "Target" (escapeHtml tgt)
            <> "</dl>\n"
            <> "<h2>Dependency Paths</h2>\n"
            <> treeHtml

-- | Render a 'WhyDependsTreeNode' recursively as HTML list items.
renderTreeHtml :: WhyDependsTreeNode -> Text
renderTreeHtml node =
    case node of
        WhyDependsInternal pkg children ->
            "<li>"
                <> escapeHtml (unPackageName pkg)
                <> "\n<ul>\n"
                <> T.concat (map renderTreeHtml (NE.toList children))
                <> "</ul>\n</li>\n"
        WhyDependsTerminalLeaf pkg ann ->
            "<li>"
                <> "<span class=\""
                <> annotationClass ann
                <> "\">"
                <> escapeHtml (annotationLabel ann)
                <> "</span> "
                <> escapeHtml (unPackageName pkg)
                <> "</li>\n"
        WhyDependsTerminalBranch pkg ann children ->
            "<li>"
                <> "<span class=\""
                <> annotationClass ann
                <> "\">"
                <> escapeHtml (annotationLabel ann)
                <> "</span> "
                <> escapeHtml (unPackageName pkg)
                <> "\n<ul>\n"
                <> T.concat (map renderTreeHtml (NE.toList children))
                <> "</ul>\n</li>\n"

-- | CSS class name for an annotation.
annotationClass :: WhyPathAnnotation -> Text
annotationClass WhyPathNew = "new"
annotationClass WhyPathRemoved = "removed"
annotationClass WhyPathUnchanged = "unchanged"

-- | Short label text for an annotation.
annotationLabel :: WhyPathAnnotation -> Text
annotationLabel WhyPathNew = "NEW"
annotationLabel WhyPathRemoved = "REMOVED"
annotationLabel WhyPathUnchanged = "UNCHANGED"

------------------------------------------------------------------------
-- Evolution HTML renderer
------------------------------------------------------------------------

{- | Render a list of 'EvolutionPoint' values as a self-contained HTML
document containing a @data-evolution-chart@ table, an SVG line-chart
container with @data-evolution-line-chart@ and @data-evolution-zoom@ markers,
a tooltip element with @data-evolution-tooltip@, and an inline @\<script\>@
block for browser-side chart rendering.

EVOLUTION_MODE-SC-009 / EVOLUTION_MODE-FR-006
-}
renderEvolutionHtml :: [EvolutionPoint (EvolutionValue Text)] -> Text
renderEvolutionHtml pts =
    doc "Evolution Series" body
  where
    body =
        "<h1>Evolution Series</h1>\n"
            -- SVG line-chart container: data-evolution-line-chart + data-evolution-zoom
            -- hooks let the JS render the polyline and wire pan/zoom behaviour.
            -- EVOLUTION_MODE-FR-006 / EVOLUTION_MODE-SC-009
            <> "<div class=\"evolution-chart-wrapper\" data-evolution-zoom>\n"
            <> "<svg class=\"evolution-line-chart\" data-evolution-line-chart\n"
            <> "     width=\"100%\" height=\"300\"\n"
            <> "     viewBox=\"0 0 800 300\" preserveAspectRatio=\"xMidYMid meet\"\n"
            <> "     aria-label=\"Evolution metric line chart\">\n"
            -- Axes
            <> "<line x1=\"60\" y1=\"10\" x2=\"60\" y2=\"260\" stroke=\"#888\" stroke-width=\"1\"/>\n"
            <> "<line x1=\"60\" y1=\"260\" x2=\"790\" y2=\"260\" stroke=\"#888\" stroke-width=\"1\"/>\n"
            -- Data points rendered as a polyline; JS will recompute from table rows.
            <> "<polyline data-evolution-polyline fill=\"none\" stroke=\"#4a90d9\" stroke-width=\"2\" points=\"\"/>\n"
            <> "<g data-evolution-points></g>\n"
            <> "</svg>\n"
            -- Floating tooltip — hidden by default, shown by JS on point hover.
            -- EVOLUTION_MODE-FR-006: data-evolution-tooltip hook
            <> "<div class=\"evolution-tooltip\" data-evolution-tooltip style=\"display:none;position:absolute;pointer-events:none;\"></div>\n"
            <> "</div>\n"
            -- Accessible fallback table — always present for offline/screen-reader use.
            <> "<div class=\"evolution-chart\">\n"
            <> "<table data-evolution-chart aria-label=\"Evolution metric series\">\n"
            <> "<thead>\n<tr>\n"
            <> "<th scope=\"col\">Commit</th>\n"
            <> "<th scope=\"col\">Timestamp</th>\n"
            <> "<th scope=\"col\" class=\"val\">Value</th>\n"
            <> "</tr>\n</thead>\n"
            <> "<tbody>\n"
            <> T.concat (map renderRow pts)
            <> "</tbody>\n"
            <> "</table>\n"
            <> "</div>\n"

    renderRow pt =
        let ev = epValue pt
            stateText = case evState ev of
                EvolutionAbsent -> "ABSENT"
                EvolutionNew -> "NEW"
                EvolutionPresent -> "PRESENT"
                EvolutionRemoved -> "REMOVED"
            cellText = case (evState ev, evValue ev) of
                (EvolutionAbsent, _) -> "ABSENT"
                (EvolutionRemoved, _) -> "REMOVED"
                (_, Just v) -> escapeHtml v
                (_, Nothing) -> stateText
         in "<tr"
                <> " data-commit=\""
                <> escapeHtml (unCommitSHA (epCommit pt))
                <> "\""
                <> " data-date=\""
                <> escapeHtml (showT (epDate pt))
                <> "\""
                <> " data-state=\""
                <> stateText
                <> "\""
                <> ">"
                <> "<td>"
                <> escapeHtml (unCommitSHA (epCommit pt))
                <> "</td>"
                <> "<td>"
                <> showT (epDate pt)
                <> "</td>"
                <> "<td class=\"val\">"
                <> cellText
                <> "</td>"
                <> "</tr>\n"

------------------------------------------------------------------------
-- Stub renderers (RED phase — placeholder bodies)
------------------------------------------------------------------------

{- | Render a 'DepWeightResult' as self-contained HTML.

DEP_WEIGHT-EDGE-002: full rendering — GREEN phase.
-}
renderDepWeightHtml :: DepWeightResult -> Text
renderDepWeightHtml result =
    let pkg = escapeHtml (unPackageName (dwPackage result))
        totalW = T.pack (show (unModuleCount (dwTotalWeight result)))
        depCnt = T.pack (show (dwDependencyCount result))
        rows =
            map
                ( \(p, mc) ->
                    [ escapeHtml (unPackageName p)
                    , T.pack (show (unModuleCount mc))
                    ]
                )
                (dwBreakdown result)
        title = "Dep Weight: " <> pkg
        body =
            dl "Package" pkg
                <> dl "Total Modules" totalW
                <> dl "Dependency Count" depCnt
                <> accessibleTable "Breakdown" ["Package", "Modules"] rows
     in doc title body

{- | Render a 'RippleScoreResult' as self-contained HTML.

RIPPLE_SCORE-EDGE-001: full rendering — GREEN phase.
-}
renderRippleScoreHtml :: RippleScoreResult -> Text
renderRippleScoreHtml result =
    let pkg = escapeHtml (unPackageName (rsPackage result))
        score = T.pack (show (unRippleScore (rsScore result)))
        blastCnt = T.pack (show (rsBlastRadiusCount result))
        rows =
            map
                ( \(p, mc) ->
                    [ escapeHtml (unPackageName p)
                    , T.pack (show (unModuleCount mc))
                    ]
                )
                (rsTopContributors result)
        title = "Ripple Score: " <> pkg
        body =
            dl "Package" pkg
                <> dl "Ripple Score" score
                <> dl "Blast Radius Count" blastCnt
                <> accessibleTable "Top Contributors" ["Package", "Modules"] rows
     in doc title body
