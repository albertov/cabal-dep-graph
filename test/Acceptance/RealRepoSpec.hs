{- | Acceptance tests for the cabal-dep-graph CLI pipeline using real git repos.

cabal-graph-9mb.4.5: end-to-end tests that create real git repositories
in temp dirs and invoke the production CLI pipeline through 'runCliOptions'.
-}
module Acceptance.RealRepoSpec (spec) where

import CabalDepGraph.App (runCliOptionsInDir)
import CabalDepGraph.Cli (CliOptions (..), Command (..))
import CabalDepGraph.Output.Types (ColorMode (..), OutputFormat (..))
import CabalDepGraph.Types (
    DeltaRange (..),
    EvolutionRange (..),
    defaultDiscoveryScope,
    mkPackageName,
    mkRev,
 )
import Data.Aeson (Value (..))
import Data.Aeson qualified as Aeson
import Data.Aeson.Key qualified as AesonKey
import Data.Aeson.KeyMap qualified as KeyMap
import Data.ByteString.Lazy qualified as BL
import Data.Maybe (isJust)
import Data.Text qualified as T
import Data.Text.Encoding (encodeUtf8)
import System.IO.Temp (withSystemTempDirectory)
import System.Process (readCreateProcess, shell)
import Test.Hspec

------------------------------------------------------------------------
-- Git fixture helpers
------------------------------------------------------------------------

-- | Run a shell command in a directory via shell.
gitCmd :: FilePath -> String -> IO String
gitCmd dir cmd =
    readCreateProcess (shell ("cd " <> show dir <> " && " <> cmd)) ""

-- | Write a minimal cabal file for @pkg@ with optional internal deps.
writePkgCabal :: FilePath -> String -> [String] -> IO ()
writePkgCabal dir pkg deps = do
    let depLine =
            if null deps
                then ""
                else "  build-depends: " <> concatMap (<> ", ") (init deps) <> last deps
    writeFile (dir <> "/" <> pkg <> ".cabal") $
        unlines
            ( [ "cabal-version: 3.0"
              , "name: " <> pkg
              , "version: 0.1.0.0"
              , "library"
              , "  default-language: Haskell2010"
              , "  exposed-modules: " <> capitalize pkg
              ]
                <> [depLine | not (null deps)]
            )
  where
    capitalize [] = []
    capitalize (c : cs) = toEnum (fromEnum c - 32) : cs

-- | Initialize a git repo in dir with local user config.
initGitRepo :: FilePath -> IO ()
initGitRepo dir = do
    _ <- gitCmd dir "git init"
    _ <- gitCmd dir "git config user.email test@example.com"
    _ <- gitCmd dir "git config user.name TestUser"
    pure ()

-- | Stage all files and create a commit.
commitAll :: FilePath -> String -> IO ()
commitAll dir msg = do
    _ <- gitCmd dir "git add -A"
    _ <- gitCmd dir ("git commit -m " <> show msg)
    pure ()

-- | Get HEAD SHA (no trailing newline).
headSha :: FilePath -> IO String
headSha dir = filter (/= '\n') <$> gitCmd dir "git rev-parse HEAD"

-- | Get the root (first) commit SHA (no trailing newline).
firstCommitSha :: FilePath -> IO String
firstCommitSha dir = filter (/= '\n') <$> gitCmd dir "git rev-list --max-parents=0 HEAD"

------------------------------------------------------------------------
-- Spec
------------------------------------------------------------------------

spec :: Spec
spec =
    -- \| cabal-graph-9mb.4.5: acceptance e2e tests with real git repos
    describe "Acceptance.RealRepoSpec" $ do
        -- \| cabal-graph-9mb.4.5 SCENARIO 1:
        -- Real repo, two commits, delta range.
        -- ripple-score alpha with Terminal NoColor + --delta should return
        -- Right output that contains metric text and "-- delta:" marker.
        it "SCENARIO 1: ripple-score with delta range produces metric text and delta marker" $
            withSystemTempDirectory "cabal-graph-acceptance-s1" $ \dir -> do
                -- Commit 1: alpha alone
                initGitRepo dir
                writePkgCabal dir "alpha" []
                commitAll dir "initial: add alpha"
                firstSha <- firstCommitSha dir

                -- Commit 2: beta depends on alpha
                writePkgCabal dir "beta" ["alpha"]
                commitAll dir "add beta"
                secondSha <- headSha dir

                let opts =
                        CliOptions
                            { cliCommand = CmdRippleScore (mkPackageName "alpha")
                            , cliDelta =
                                Just
                                    ( ExplicitRange
                                        (mkRev (T.pack firstSha))
                                        (mkRev (T.pack secondSha))
                                    )
                            , cliEvolution = Nothing
                            , cliOutput = Terminal NoColor
                            , cliLint = Nothing
                            , cliDiscoveryScope = defaultDiscoveryScope
                            }

                -- cabal-graph-9mb.4.5: RED stub always returns Left.
                -- The test therefore FAILS here (Left does not satisfy isRight).
                result <- runCliOptionsInDir dir opts
                result `shouldSatisfy` isRight
                case result of
                    Left _ -> pure () -- already failed above
                    Right txt -> do
                        -- GREEN expectations: metric text + delta marker
                        T.isInfixOf "alpha" txt `shouldBe` True
                        T.isInfixOf "-- delta:" txt `shouldBe` True

        -- \| cabal-graph-9mb.4.5 SCENARIO 2:
        -- Real repo, evolution range, blast-radius + JSON.
        -- JSON output should decode to an object with a "timeSeries" key.
        it "SCENARIO 2: blast-radius with evolution range produces JSON with timeSeries key" $
            withSystemTempDirectory "cabal-graph-acceptance-s2" $ \dir -> do
                -- Commit 1: alpha alone
                initGitRepo dir
                writePkgCabal dir "alpha" []
                commitAll dir "initial: add alpha"
                firstSha <- firstCommitSha dir

                -- Commit 2: beta depends on alpha
                writePkgCabal dir "beta" ["alpha"]
                commitAll dir "add beta"
                secondSha <- headSha dir

                let opts =
                        CliOptions
                            { cliCommand = CmdBlastRadius (mkPackageName "alpha")
                            , cliDelta = Nothing
                            , cliEvolution =
                                Just
                                    EvolutionRange
                                        { erFrom = mkRev (T.pack firstSha)
                                        , erTo = mkRev (T.pack secondSha)
                                        }
                            , cliOutput = Json
                            , cliLint = Nothing
                            , cliDiscoveryScope = defaultDiscoveryScope
                            }

                -- cabal-graph-9mb.4.5: RED stub always returns Left.
                -- The test therefore FAILS here (Left does not satisfy isRight).
                result <- runCliOptionsInDir dir opts
                result `shouldSatisfy` isRight
                case result of
                    Left _ -> pure () -- already failed above
                    Right txt -> do
                        -- GREEN expectations: valid JSON with "timeSeries"
                        case Aeson.decode (BL.fromStrict (encodeUtf8 txt)) :: Maybe (KeyMap.KeyMap Value) of
                            Nothing -> expectationFailure "output is not valid JSON"
                            Just obj ->
                                isJust (KeyMap.lookup (AesonKey.fromText "timeSeries") obj)
                                    `shouldBe` True

------------------------------------------------------------------------
-- Local helpers
------------------------------------------------------------------------

isRight :: Either a b -> Bool
isRight (Right _) = True
isRight _ = False
