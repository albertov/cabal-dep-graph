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

import Data.Text (Text)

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

-- | Stub: always returns Right regardless of input.
-- RED: tests expecting Left will fail.
mkCommitSHA :: Text -> Either String CommitSHA
mkCommitSHA t = Right (CommitSHA t)

unCommitSHA :: CommitSHA -> Text
unCommitSHA (CommitSHA t) = t

mkPackageName :: Text -> PackageName
mkPackageName = PackageName

unPackageName :: PackageName -> Text
unPackageName (PackageName t) = t

-- | Stub: no clamping applied.
-- RED: test expecting clamp to 0 for negatives will fail.
mkModuleCount :: Int -> ModuleCount
mkModuleCount = ModuleCount

unModuleCount :: ModuleCount -> Int
unModuleCount (ModuleCount n) = n
