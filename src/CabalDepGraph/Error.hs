-- | Deterministic rendering and exit-code mapping for 'AppError'.
--
-- ERROR_HANDLING-SC-001: every 'AppError' maps to 'ExitFailure' 1.
-- ERROR_HANDLING-SC-002: 'UnknownPackage' message includes typo package + suggestions.
-- ERROR_HANDLING-SC-003: 'MutuallyExclusiveFlags' message includes both flags.
-- ERROR_HANDLING-SC-004: 'InvalidRevision' message includes rev and reason.
module CabalDepGraph.Error (
    appErrorToStderr,
    appErrorToExitCode,
    printAppErrorAndExit,
) where

import CabalDepGraph.Types (AppError)
import Data.Text (Text)
import System.Exit (ExitCode (..), exitSuccess)

-- RED stub: returns a generic message regardless of constructor.
-- GREEN implementation must produce deterministic, constructor-specific messages.
appErrorToStderr :: AppError -> Text
appErrorToStderr _err = "error: an application error occurred"

-- RED stub: always returns ExitSuccess.
-- GREEN must return ExitFailure 1 for every constructor.
appErrorToExitCode :: AppError -> ExitCode
appErrorToExitCode _err = ExitSuccess

-- RED stub: prints nothing useful and exits successfully.
-- GREEN must print appErrorToStderr to stderr then call exitWith (appErrorToExitCode err).
printAppErrorAndExit :: AppError -> IO a
printAppErrorAndExit _err = exitSuccess
