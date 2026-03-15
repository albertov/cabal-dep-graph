## 1. CLI and option model

- [x] 1.1 Add discovery-scope fields to `CliOptions` (repeatable include/exclude path patterns).
- [x] 1.2 Extend flag parsing and validation for new discovery-scope flags, including overlap/empty-argument error handling.
- [x] 1.3 Update `renderHelpText` and command docs to define deterministic include/exclude precedence.

## 2. Shared discovery filtering policy

- [x] 2.1 Introduce a shared pure discovery filter function that takes candidate `.cabal` paths and returns in-scope paths.
- [x] 2.2 Apply extension filtering and scope filtering in one canonical place to avoid Build/App/Runner drift.
- [x] 2.3 Ensure default no-filter behavior remains equivalent to current all-`.cabal` discovery.

## 3. Runtime integration across command modes

- [x] 3.1 Wire scope filtering into normal command graph builds at HEAD and explicit revisions.
- [x] 3.2 Wire scope filtering into delta mode for both base and head revisions.
- [x] 3.3 Wire scope filtering into evolution mode for every sampled revision.

## 4. Error and duplicate semantics

- [x] 4.1 Preserve `DuplicatePackage` hard-fail behavior for in-scope duplicates, including both paths in the error.
- [x] 4.2 Add explicit no-eligible-cabal-files error for scope configurations that remove all candidates.
- [x] 4.3 Confirm out-of-scope duplicate manifests do not block graph construction.

## 5. Verification and regression coverage

- [x] 5.1 Add RED tests for include/exclude semantics, precedence, and default parity.
- [x] 5.2 Add RED tests covering normal/delta/evolution consistency for scoped discovery.
- [x] 5.3 Add RED tests for duplicate-in-scope rejection and duplicate-out-of-scope tolerance.
- [x] 5.4 Implement GREEN changes and run full gates (`cabal build all`, `cabal test all`, `hlint src test app`, `nix flake check`).
