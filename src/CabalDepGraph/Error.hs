{- | Deterministic rendering and exit-code mapping for 'AppError'.

ERROR_HANDLING-SC-001: every 'AppError' maps to 'ExitFailure' 1.
ERROR_HANDLING-SC-002: 'UnknownPackage' message includes typo package + suggestions.
ERROR_HANDLING-SC-003: 'MutuallyExclusiveFlags' message includes both flags.
ERROR_HANDLING-SC-004: 'InvalidRevision' message includes rev and reason.
-}
module CabalDepGraph.Error (
    appErrorToStderr,
    appErrorToExitCode,
    printAppErrorAndExit,
) where

import CabalDepGraph.Types (AppError (..), DiscoveryScope (..), unPackageName, unRev)
import Data.Text (Text)
import qualified Data.Text as T
import qualified Data.Text.IO as TIO
import System.Exit (ExitCode (..), exitWith)
import System.IO (stderr)

stderrPrefix :: Text
stderrPrefix = "cabal-dep-graph: "

{- | Render an 'AppError' as a deterministic user-facing message for stderr.
Every constructor produces a unique, information-rich string.
-}
appErrorToStderr :: AppError -> Text
appErrorToStderr err = stderrPrefix <> body
  where
    body = case err of
        UnknownPackage pkg suggestions ->
            "unknown package '"
                <> unPackageName pkg
                <> "'. Did you mean: "
                <> if null suggestions
                    then "<none available>"
                    else T.intercalate ", " (map unPackageName suggestions)
        DuplicatePackage pkg path1 path2 ->
            "duplicate package '"
                <> unPackageName pkg
                <> "' found at "
                <> T.pack path1
                <> " and "
                <> T.pack path2
        CabalParseError path msg ->
            "cabal parse error in '"
                <> T.pack path
                <> "': "
                <> msg
        GitError msg ->
            "git error: " <> msg
        InvalidRevision rev reason ->
            "invalid revision '"
                <> unRev rev
                <> "': "
                <> reason
        NoBaseBranch ->
            "no base branch found; specify a revision explicitly"
        MutuallyExclusiveFlags a b ->
            "flags are mutually exclusive: " <> a <> " and " <> b
        LintWithoutThresholds ->
            "lint requires at least one threshold flag"
        EvolutionNotSupported feature ->
            "evolution not supported: " <> feature
        NoEligibleCabalFiles scope ->
            "no eligible .cabal files after applying discovery scope filters"
                <> ". Includes: "
                <> renderPatterns (dsInclude scope)
                <> ". Excludes: "
                <> renderPatterns (dsExclude scope)

    renderPatterns [] = "(none)"
    renderPatterns ps = T.intercalate ", " ps

-- | Every 'AppError' maps to 'ExitFailure' 1.
appErrorToExitCode :: AppError -> ExitCode
appErrorToExitCode _ = ExitFailure 1

-- | Write the error message to stderr then exit with 'ExitFailure' 1.
printAppErrorAndExit :: AppError -> IO a
printAppErrorAndExit err = do
    TIO.hPutStrLn stderr (appErrorToStderr err)
    exitWith (appErrorToExitCode err)
