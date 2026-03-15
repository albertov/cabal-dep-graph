module CabalDepGraph.Types (
    -- * Rev
    Rev,
    mkRev,
    unRev,

    -- * CommitSHA
    CommitSHA,
    mkCommitSHA,
    unCommitSHA,

    -- * PackageName
    PackageName,
    mkPackageName,
    unPackageName,

    -- * ModuleCount
    ModuleCount,
    mkModuleCount,
    unModuleCount,

    -- * PackageInfo
    PackageInfo,
    mkPackageInfo,
    piName,
    piPath,
    piDependencies,
    piModuleCount,

    -- * ParseError
    ParseError,
    mkParseError,
    pePath,
    peMessage,

    -- * DeltaRange
    DeltaRange (..),

    -- * Delta
    Delta (..),

    -- * DeltaAnnotation
    DeltaAnnotation (..),

    -- * EvolutionRange
    EvolutionRange (..),

    -- * EvolutionPoint
    EvolutionPoint (..),

    -- * EvolutionState
    EvolutionState (..),

    -- * EvolutionValue
    EvolutionValue (..),

    -- * LintConfig
    LintConfig (..),

    -- * LintViolation
    LintViolation (..),

    -- * DiscoveryScope
    DiscoveryScope (..),
    defaultDiscoveryScope,

    -- * AppError
    AppError (..),
) where

import Data.Char (isDigit)
import Data.Set (Set)
import Data.Text (Text)
import qualified Data.Text as T
import Data.Time.Clock (UTCTime)

------------------------------------------------------------------------
-- Core opaque newtypes
------------------------------------------------------------------------

newtype Rev = Rev Text
    deriving (Show, Eq, Ord)

newtype CommitSHA = CommitSHA Text
    deriving (Show, Eq, Ord)

newtype PackageName = PackageName Text
    deriving (Show, Eq, Ord)

newtype ModuleCount = ModuleCount Int
    deriving (Show, Eq, Ord)

mkRev :: Text -> Rev
mkRev = Rev

unRev :: Rev -> Text
unRev (Rev t) = t

{- | Validate and construct a 'CommitSHA'.
Accepts exactly 40 lowercase hex characters ([0-9a-f]).
-}
mkCommitSHA :: Text -> Either String CommitSHA
mkCommitSHA t
    | T.length t == 40 && T.all isLowerHex t = Right (CommitSHA t)
    | otherwise = Left "invalid CommitSHA: must be exactly 40 lowercase hex characters"
  where
    isLowerHex c = isDigit c || (c >= 'a' && c <= 'f')

unCommitSHA :: CommitSHA -> Text
unCommitSHA (CommitSHA t) = t

mkPackageName :: Text -> PackageName
mkPackageName = PackageName

unPackageName :: PackageName -> Text
unPackageName (PackageName t) = t

-- | Construct a 'ModuleCount', clamping any negative value to zero.
mkModuleCount :: Int -> ModuleCount
mkModuleCount n = ModuleCount (max 0 n)

unModuleCount :: ModuleCount -> Int
unModuleCount (ModuleCount n) = n

------------------------------------------------------------------------
-- Parse-boundary types
------------------------------------------------------------------------

-- | Information about a discovered package at the parse boundary.
data PackageInfo = PackageInfo
    { piName :: !PackageName
    , piPath :: !FilePath
    , piDependencies :: !(Set PackageName)
    , piModuleCount :: !ModuleCount
    }
    deriving (Show, Eq)

-- | Construct a 'PackageInfo', preserving all inputs exactly.
mkPackageInfo ::
    PackageName ->
    FilePath ->
    Set PackageName ->
    ModuleCount ->
    PackageInfo
mkPackageInfo name path deps mc =
    PackageInfo
        { piName = name
        , piPath = path
        , piDependencies = deps
        , piModuleCount = mc
        }

-- | A structured parse error carrying the offending file path and message.
data ParseError = ParseError
    { pePath :: !FilePath
    , peMessage :: !Text
    }
    deriving (Show, Eq)

-- | Construct a 'ParseError', preserving both path and message exactly.
mkParseError :: FilePath -> Text -> ParseError
mkParseError path msg =
    ParseError
        { pePath = path
        , peMessage = msg
        }

------------------------------------------------------------------------
-- Delta types
------------------------------------------------------------------------

-- | How to determine the base revision for a delta comparison.
data DeltaRange
    = DefaultDelta
    | ExplicitBase !Rev
    | ExplicitRange !Rev !Rev
    deriving (Show, Eq)

-- | A pair of values representing base and head states.
data Delta a = Delta
    { deltaBase :: !a
    , deltaHead :: !a
    }
    deriving (Show, Eq, Functor)

-- | Annotation describing how a package changed between two revisions.
data DeltaAnnotation
    = New
    | Removed
    | Changed
    | Unchanged
    deriving (Show, Eq, Ord, Enum, Bounded)

------------------------------------------------------------------------
-- Evolution types
------------------------------------------------------------------------

-- | A range of revisions to analyse for evolution.
data EvolutionRange = EvolutionRange
    { erFrom :: !Rev
    , erTo :: !Rev
    }
    deriving (Show, Eq)

-- | A single point in a package's evolution timeline.
data EvolutionPoint a = EvolutionPoint
    { epCommit :: !CommitSHA
    , epDate :: !UTCTime
    , epValue :: !a
    }
    deriving (Show, Eq, Functor)

-- | The lifecycle state of a metric at a given commit.
data EvolutionState
    = -- | The package/metric did not exist at this commit.
      EvolutionAbsent
    | -- | The package/metric appeared for the first time at this commit.
      EvolutionNew
    | -- | The package/metric was present (and had been previously present).
      EvolutionPresent
    | -- | The package/metric was present before but is now gone.
      EvolutionRemoved
    deriving (Show, Eq, Ord, Enum, Bounded)

-- | A metric value annotated with its lifecycle state.
data EvolutionValue a = EvolutionValue
    { evState :: !EvolutionState
    , evValue :: !(Maybe a)
    }
    deriving (Show, Eq, Functor)

------------------------------------------------------------------------
-- Lint types
------------------------------------------------------------------------

-- | Threshold configuration for lint checks.
data LintConfig = LintConfig
    { lcMaxRippleScore :: !(Maybe Int)
    , lcMaxDepWeight :: !(Maybe Int)
    , lcMaxDepth :: !(Maybe Int)
    , lcMaxIncrease :: !(Maybe Int)
    }
    deriving (Show, Eq)

-- | A single lint violation for a package.
data LintViolation = LintViolation
    { lvPackage :: !PackageName
    , lvMetric :: !Text
    , lvActual :: !Int
    , lvThreshold :: !Int
    }
    deriving (Show, Eq)

------------------------------------------------------------------------
-- Discovery scope
------------------------------------------------------------------------

{- | User-provided include/exclude glob patterns for .cabal file discovery.

DISCOVERY_SCOPE-FR-001: path-scope filters for graph construction.
DISCOVERY_SCOPE-FR-002: deterministic include/exclude precedence.

Semantics (exclude wins on conflict):
  1. If includes are non-empty, only paths matching at least one include are eligible.
  2. Any path matching at least one exclude is removed, regardless of includes.
  3. Empty scope (no includes, no excludes) = all paths eligible.
-}
data DiscoveryScope = DiscoveryScope
    { dsInclude :: ![Text]
    -- ^ Include glob patterns. Empty = include all.
    , dsExclude :: ![Text]
    -- ^ Exclude glob patterns. Exclude wins on conflict.
    }
    deriving (Show, Eq)

-- | Default scope: no filters, all .cabal files eligible.
defaultDiscoveryScope :: DiscoveryScope
defaultDiscoveryScope = DiscoveryScope{dsInclude = [], dsExclude = []}

------------------------------------------------------------------------
-- Application errors
------------------------------------------------------------------------

-- | Errors that can occur during application execution.
data AppError
    = UnknownPackage !PackageName ![PackageName]
    | DuplicatePackage !PackageName !FilePath !FilePath
    | CabalParseError !FilePath !Text
    | GitError !Text
    | InvalidRevision !Rev !Text
    | NoBaseBranch
    | MutuallyExclusiveFlags !Text !Text
    | LintWithoutThresholds
    | EvolutionNotSupported !Text
    | -- | DISCOVERY_SCOPE-EDGE-001: scope filters eliminated all .cabal candidates.
      NoEligibleCabalFiles !DiscoveryScope
    deriving (Show, Eq)
