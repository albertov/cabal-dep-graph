-- | Stub implementation of the cabal file parser.
--
-- RED phase: intentionally placeholder — success-path tests will FAIL.
module CabalDepGraph.CabalParser (
    parseCabalFile,
) where

import CabalDepGraph.Types (
    ModuleCount,
    PackageInfo,
    ParseError,
    mkModuleCount,
    mkPackageInfo,
    mkPackageName,
    mkParseError,
 )
import Data.ByteString (ByteString)
import Data.Set qualified as Set

-- | Parse a @.cabal@ file from its raw bytes.
--
-- Returns 'Left' 'ParseError' if the file cannot be parsed, or
-- 'Right' 'PackageInfo' on success.
--
-- RED stub: always returns a 'Right' with an empty placeholder — dependency
-- and module-count fields are intentionally wrong so the GREEN tests that
-- check real content will fail.
parseCabalFile :: FilePath -> ByteString -> Either ParseError PackageInfo
parseCabalFile path _bytes
    | null path =
        -- Preserve malformed-path contract so that branch compiles
        Left (mkParseError path "empty path")
    | otherwise =
        -- Placeholder: empty deps, zero modules — will not satisfy real assertions
        Right
            ( mkPackageInfo
                (mkPackageName "placeholder")
                path
                Set.empty
                stubModuleCount
            )

stubModuleCount :: ModuleCount
stubModuleCount = mkModuleCount 0
