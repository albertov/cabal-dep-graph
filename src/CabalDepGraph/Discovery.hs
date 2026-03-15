{- | Shared discovery scope filtering for .cabal file paths.

DISCOVERY_SCOPE-FR-001: path-scope filters for graph construction.
DISCOVERY_SCOPE-FR-002: deterministic include/exclude precedence (exclude wins).
DISCOVERY_SCOPE-SC-001: no filters → all paths pass.
DISCOVERY_SCOPE-SC-002: include narrows to matching paths.
DISCOVERY_SCOPE-SC-003: exclude removes matching paths.
DISCOVERY_SCOPE-SC-004: exclude wins on conflict.
GRAPH_CONSTRUCTION-SC-003: scope applied after .cabal extension filtering.
GRAPH_CONSTRUCTION-SC-015: filtering is in-process, no extra git calls.
-}
module CabalDepGraph.Discovery (
    -- * Filtering
    filterDiscoveryScope,
) where

import CabalDepGraph.Types (DiscoveryScope (..))
import Data.Text (Text)
import qualified Data.Text as T
import System.FilePath.Glob (Pattern, compile, match)

{- | Apply discovery scope filters to a list of .cabal file paths.

Semantics (DISCOVERY_SCOPE-FR-002, exclude wins on conflict):
  1. If 'dsInclude' is non-empty, keep only paths matching at least one include pattern.
  2. Remove any path matching at least one exclude pattern.
  3. Empty scope (no includes, no excludes) returns input unchanged (DISCOVERY_SCOPE-SC-001).

Patterns use glob syntax via "System.FilePath.Glob":
  - @libs\/**\/*@  matches all files under @libs/@
  - @test\/*@      matches direct children of @test/@
  - @**\/*.cabal@  matches any @.cabal@ file at any depth

This is a pure function applied in-process after .cabal extension filtering
(GRAPH_CONSTRUCTION-SC-003, GRAPH_CONSTRUCTION-SC-015).
-}
filterDiscoveryScope :: DiscoveryScope -> [FilePath] -> [FilePath]
filterDiscoveryScope (DiscoveryScope [] []) paths = paths
filterDiscoveryScope scope paths =
    let includePatterns = map compileGlob (dsInclude scope)
        excludePatterns = map compileGlob (dsExclude scope)
        -- Step 1: apply includes (if any)
        included = case includePatterns of
            [] -> paths -- no includes = all eligible
            ps -> filter (matchesAny ps) paths
        -- Step 2: apply excludes (exclude wins on conflict)
        filtered = case excludePatterns of
            [] -> included
            ps -> filter (not . matchesAny ps) included
     in filtered

-- | Compile a glob pattern from Text.
compileGlob :: Text -> Pattern
compileGlob = compile . T.unpack

-- | Check if a path matches any of the given patterns.
matchesAny :: [Pattern] -> FilePath -> Bool
matchesAny patterns path = any (`match` path) patterns
