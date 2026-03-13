module CabalDepGraph.Query.BlastRadius (
    -- * Query
    blastRadius,
) where

import CabalDepGraph.Graph (DepGraph, outgoingDeps)
import CabalDepGraph.Score.Types (BlastRadiusResult, mkBlastRadiusResult)
import CabalDepGraph.Types (AppError (..), PackageName, mkPackageName)
import Data.Set qualified as Set

{- | Compute the blast radius of a package: the set of all packages
(direct and transitive) that depend on the queried package.

The queried package itself is excluded from the result set.

Returns @Left (UnknownPackage …)@ when the package is not a node in the
graph.

BLAST_RADIUS-FR-001 / BLAST_RADIUS-FR-002
-}
blastRadius :: DepGraph -> PackageName -> Either AppError BlastRadiusResult
-- INTENTIONAL STUB: always returns an empty result regardless of input.
-- This satisfies the type signature but causes all RED tests to fail.
blastRadius graph pkg =
    case outgoingDeps graph pkg of
        Nothing ->
            -- Package not in graph — but stub returns empty instead of proper result
            Right (mkBlastRadiusResult (mkPackageName "stub") Set.empty)
        Just _ ->
            Right (mkBlastRadiusResult pkg Set.empty)
