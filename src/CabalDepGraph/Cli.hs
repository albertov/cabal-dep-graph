module CabalDepGraph.Cli (
    -- * Command
    Command (..),

    -- * CliOptions
    CliOptions (..),

    -- * Parsers
    parseCliArgs,
    parseCliText,

    -- * Help text
    renderHelpText,
) where

import CabalDepGraph.Output.Types (ColorMode (..), OutputFormat (..))
import CabalDepGraph.Types (
    AppError (..),
    DeltaRange (..),
    EvolutionRange (..),
    LintConfig (..),
    PackageName,
    mkPackageName,
    mkRev,
 )
import Data.List (isPrefixOf)
import Data.Text (Text)
import qualified Data.Text as T

------------------------------------------------------------------------
-- Command
------------------------------------------------------------------------

-- | Top-level subcommand selected by the user.
data Command
    = CmdBlastRadius !PackageName
    | CmdWhyDepends !PackageName !PackageName
    | CmdDepWeight !PackageName
    | CmdDepth !(Maybe PackageName)
    | CmdHubScore !(Maybe PackageName)
    | CmdRippleScore !PackageName
    | CmdRippleReport
    | CmdHelp
    deriving (Show, Eq)

------------------------------------------------------------------------
-- CliOptions
------------------------------------------------------------------------

-- | Fully-parsed CLI options for a single invocation.
data CliOptions = CliOptions
    { cliCommand :: !Command
    , cliDelta :: !(Maybe DeltaRange)
    , cliEvolution :: !(Maybe EvolutionRange)
    , cliOutput :: !OutputFormat
    , cliLint :: !(Maybe LintConfig)
    }
    deriving (Show, Eq)

------------------------------------------------------------------------
-- Internal flag accumulator
------------------------------------------------------------------------

data Flags = Flags
    { fJson :: !Bool
    , fHtml :: !Bool
    , fNoColor :: !Bool
    , fDelta :: !(Maybe DeltaRange)
    , fEvolution :: !(Maybe EvolutionRange)
    }

emptyFlags :: Flags
emptyFlags =
    Flags
        { fJson = False
        , fHtml = False
        , fNoColor = False
        , fDelta = Nothing
        , fEvolution = Nothing
        }

------------------------------------------------------------------------
-- Parsers
------------------------------------------------------------------------

-- | Parse a list of raw argument strings into 'CliOptions'.
parseCliArgs :: [String] -> Either AppError CliOptions
parseCliArgs [] =
    Left (GitError "cabal-dep-graph: no command given")
parseCliArgs args
    | any isHelpFlag args =
        Right
            CliOptions
                { cliCommand = CmdHelp
                , cliDelta = Nothing
                , cliEvolution = Nothing
                , cliOutput = Terminal Auto
                , cliLint = Nothing
                }
parseCliArgs (cmdStr : rest) = do
    let (flagArgs, positionals) = partitionArgs rest
    fs <- parseFlagArgs flagArgs
    out <- resolveOutput fs
    -- mutual exclusion: --evolution + --delta
    case (fEvolution fs, fDelta fs) of
        (Just _, Just _) ->
            Left (MutuallyExclusiveFlags "--evolution" "--delta")
        _ -> pure ()
    cmd <- parseCommand cmdStr positionals
    -- --evolution not supported with why-depends
    case (fEvolution fs, cmd) of
        (Just _, CmdWhyDepends _ _) ->
            Left (EvolutionNotSupported "why-depends")
        _ -> pure ()
    pure
        CliOptions
            { cliCommand = cmd
            , cliDelta = fDelta fs
            , cliEvolution = fEvolution fs
            , cliOutput = out
            , cliLint = Nothing
            }

-- | Separate flag args (starting with @--@) from positional args.
partitionArgs :: [String] -> ([String], [String])
partitionArgs = foldr classify ([], [])
  where
    classify arg (flags, pos)
        | "--" `isPrefixOf` arg = (arg : flags, pos)
        | otherwise = (flags, arg : pos)

-- | Parse all flag args into a 'Flags' accumulator.
parseFlagArgs :: [String] -> Either AppError Flags
parseFlagArgs = foldr (\flag acc -> acc >>= applyFlag flag) (Right emptyFlags)

applyFlag :: String -> Flags -> Either AppError Flags
applyFlag "--json" fs = Right fs{fJson = True}
applyFlag "--html" fs = Right fs{fHtml = True}
applyFlag "--no-color" fs = Right fs{fNoColor = True}
applyFlag "--delta" fs = Right fs{fDelta = Just DefaultDelta}
applyFlag flag fs
    | Just val <- stripPrefix' "--delta=" flag =
        case parseDeltaValue val of
            Left err -> Left err
            Right dr -> Right fs{fDelta = Just dr}
    | Just val <- stripPrefix' "--evolution=" flag =
        case parseEvolutionValue val of
            Left err -> Left err
            Right er -> Right fs{fEvolution = Just er}
    | otherwise =
        Left (GitError (T.pack ("cabal-dep-graph: unknown flag: " <> flag)))

-- | Strip a string prefix, returning @Just@ the suffix if found.
stripPrefix' :: String -> String -> Maybe String
stripPrefix' prefix str
    | prefix `isPrefixOf` str = Just (drop (length prefix) str)
    | otherwise = Nothing

-- | Parse @--delta=\<value\>@: either a range @rev1..rev2@ or a single base @rev@.
parseDeltaValue :: String -> Either AppError DeltaRange
parseDeltaValue val =
    case splitOnDotDot val of
        Just (left, right) ->
            case (left, right) of
                ("", _) ->
                    Left (InvalidRevision (mkRev (T.pack val)) "empty revision on left side of range")
                (_, "") ->
                    Left (InvalidRevision (mkRev (T.pack val)) "empty revision on right side of range")
                _ ->
                    Right (ExplicitRange (mkRev (T.pack left)) (mkRev (T.pack right)))
        Nothing ->
            if null val
                then Left (InvalidRevision (mkRev "") "empty revision")
                else Right (ExplicitBase (mkRev (T.pack val)))

-- | Parse @--evolution=\<value\>@: must be a range @rev1..rev2@.
parseEvolutionValue :: String -> Either AppError EvolutionRange
parseEvolutionValue val =
    case splitOnDotDot val of
        Just (left, right) ->
            case (left, right) of
                ("", _) ->
                    Left
                        ( InvalidRevision
                            (mkRev (T.pack val))
                            "empty revision on left side of evolution range"
                        )
                (_, "") ->
                    Left
                        ( InvalidRevision
                            (mkRev (T.pack val))
                            "empty revision on right side of evolution range"
                        )
                _ ->
                    Right
                        EvolutionRange
                            { erFrom = mkRev (T.pack left)
                            , erTo = mkRev (T.pack right)
                            }
        Nothing ->
            Left
                ( InvalidRevision
                    (mkRev (T.pack val))
                    "--evolution requires a range rev1..rev2"
                )

{- | Split a string on the first occurrence of @..@.
Returns @Just (before, after)@ if @..@ is found, else @Nothing@.
-}
splitOnDotDot :: String -> Maybe (String, String)
splitOnDotDot [] = Nothing
splitOnDotDot ('.' : '.' : rest) = Just ("", rest)
splitOnDotDot (c : cs) =
    case splitOnDotDot cs of
        Nothing -> Nothing
        Just (before, after) -> Just (c : before, after)

-- | Resolve output format from flags, checking mutual exclusion.
resolveOutput :: Flags -> Either AppError OutputFormat
resolveOutput Flags{fJson = True, fHtml = True} =
    Left (MutuallyExclusiveFlags "--json" "--html")
resolveOutput Flags{fJson = True} = Right Json
resolveOutput Flags{fHtml = True} = Right Html
resolveOutput Flags{fNoColor = True} = Right (Terminal NoColor)
resolveOutput _ = Right (Terminal Auto)

-- | Parse the command name and its positional arguments.
parseCommand :: String -> [String] -> Either AppError Command
parseCommand "blast-radius" [pkg] =
    Right (CmdBlastRadius (mkPackageName (T.pack pkg)))
parseCommand "blast-radius" args =
    Left
        ( GitError
            (T.pack ("blast-radius requires exactly 1 argument, got: " <> show (length args)))
        )
parseCommand "why-depends" [src, tgt] =
    Right (CmdWhyDepends (mkPackageName (T.pack src)) (mkPackageName (T.pack tgt)))
parseCommand "why-depends" args =
    Left
        ( GitError
            (T.pack ("why-depends requires exactly 2 arguments, got: " <> show (length args)))
        )
parseCommand "dep-weight" [pkg] =
    Right (CmdDepWeight (mkPackageName (T.pack pkg)))
parseCommand "dep-weight" args =
    Left
        ( GitError
            (T.pack ("dep-weight requires exactly 1 argument, got: " <> show (length args)))
        )
parseCommand "depth" [] =
    Right (CmdDepth Nothing)
parseCommand "depth" [pkg] =
    Right (CmdDepth (Just (mkPackageName (T.pack pkg))))
parseCommand "depth" args =
    Left
        ( GitError
            (T.pack ("depth requires 0 or 1 arguments, got: " <> show (length args)))
        )
parseCommand "hub-score" [] =
    Right (CmdHubScore Nothing)
parseCommand "hub-score" [pkg] =
    Right (CmdHubScore (Just (mkPackageName (T.pack pkg))))
parseCommand "hub-score" args =
    Left
        ( GitError
            (T.pack ("hub-score requires 0 or 1 arguments, got: " <> show (length args)))
        )
parseCommand "ripple-score" [pkg] =
    Right (CmdRippleScore (mkPackageName (T.pack pkg)))
parseCommand "ripple-score" args =
    Left
        ( GitError
            (T.pack ("ripple-score requires exactly 1 argument, got: " <> show (length args)))
        )
parseCommand "ripple-report" [] =
    Right CmdRippleReport
parseCommand "ripple-report" args =
    Left
        ( GitError
            (T.pack ("ripple-report takes no arguments, got: " <> show (length args)))
        )
parseCommand cmd _ =
    Left (GitError (T.pack ("cabal-dep-graph: unknown command: " <> cmd)))

-- | Convenience wrapper: convert 'Text' args to 'String' first.
parseCliText :: [Text] -> Either AppError CliOptions
parseCliText = parseCliArgs . map T.unpack

------------------------------------------------------------------------
-- Help text
------------------------------------------------------------------------

-- | Check whether a single argument is a help flag.
isHelpFlag :: String -> Bool
isHelpFlag "--help" = True
isHelpFlag "-h" = True
isHelpFlag _ = False

-- | Structured help text for the CLI.
renderHelpText :: Text
renderHelpText =
    T.unlines
        [ "cabal-dep-graph -- Cabal package dependency analysis tool"
        , ""
        , "Usage:"
        , "  cabal-dep-graph <command> [<args>] [<flags>]"
        , "  cabal-dep-graph --help | -h"
        , ""
        , "Commands:"
        , "  blast-radius <pkg>          Packages transitively affected if <pkg> changes."
        , "  why-depends <src> <tgt>     All dependency paths from <src> to <tgt>."
        , "  dep-weight <pkg>            Weighted dependency count for <pkg>."
        , "  depth [<pkg>]               Maximum dependency depth (or for one package)."
        , "  hub-score [<pkg>]           Hub centrality score (or for one package)."
        , "  ripple-score <pkg>          Change-ripple score for <pkg>."
        , "  ripple-report               Full ripple-score report for all packages."
        , ""
        , "Global flags:"
        , "  --delta[=<rev>|=<r1>..<r2>] Restrict analysis to packages changed in range."
        , "  --evolution=<r1>..<r2>      Compare metrics across a revision range."
        , "  --json                      Output results as JSON."
        , "  --html                      Output results as HTML."
        , "  --no-color                  Disable ANSI colour in terminal output."
        , "  --help, -h                  Show this help text and exit."
        ]
