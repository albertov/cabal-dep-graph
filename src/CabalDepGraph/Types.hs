module CabalDepGraph.Types
    ( -- * Rev
      Rev
    , mkRev
    , unRev
      -- * CommitSHA
    , CommitSHA
    , mkCommitSHA
    , unCommitSHA
      -- * PackageName
    , PackageName
    , mkPackageName
    , unPackageName
      -- * ModuleCount
    , ModuleCount
    , mkModuleCount
    , unModuleCount
    ) where

import Data.Char (isDigit)
import Data.Text (Text)
import qualified Data.Text as T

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

-- | Validate and construct a 'CommitSHA'.
-- Accepts exactly 40 lowercase hex characters ([0-9a-f]).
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
