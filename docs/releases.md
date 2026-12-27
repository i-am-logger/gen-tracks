# Releasing Gen Tracks

[Install or roll back](install.md) · [Changelog](../CHANGELOG.md) · [Workflow](../.github/workflows/test.yml) · [Build history](https://github.com/marcho78/gen-tracks/actions)

## What triggers a release

Every push to `main` in `marcho78/gen-tracks` starts the build and test workflow. Pull requests run the test job. Publishing requires an upstream push to `main` and a successful test job. There is no separate manual tagging step.

1. An Arch Linux container builds the application as a normal user. A temporary D-Bus session and PipeWire sink isolate the audio and desktop tests. The workflow runs `bin/test -j1`, formatting and QML checks.
2. The executable embeds the version from `Cargo.toml` and the GitHub run number. `tools/release.py prepare` checks the tested executable’s identity before creating the release manifest and uploading both files as one workflow artifact.
3. A separate job with write access to releases downloads that artifact. Only its signing step receives the dedicated `GEN_TRACKS_RELEASE_KEY` repository secret. OpenSSL signs the exact manifest bytes with Ed25519.
4. The publisher verifies the signature and executable against `share/update-signing.pub`, checks the run and commit and uploads the files to a draft. A successful upload publishes the release. The highest completed version and build receives the latest label.

The format is `vMAJOR.MINOR.PATCH-build.N`. Keep the workflow identity stable so run numbers continue increasing. Repeated pushes at one product version have distinct builds. Update `Cargo.toml`, `Cargo.lock` and [CHANGELOG.md](../CHANGELOG.md) for a new product version.

## What ships

| File | Purpose |
| --- | --- |
| `gen-tracks-linux-x86_64` | Tested executable containing the Rust application, Qt shell, resources, translations and model bridges |
| `release.json` | Schema, repository, tag, version, build, commit, binary name, byte size and SHA-256 |
| `release.sig` | Detached signature of the manifest |

The desktop updater reads the latest regular release. For a private repository, it uses an authenticated GitHub CLI session if anonymous access is unavailable. It accepts only the expected asset name, repository, version, size, digest and signature. Pending files are checked again before activation. Only the standard user executable is replaced. Run the installer again if a future build also changes the desktop launcher, icon or license files.

## Check a published build

From a trusted checkout, with GitHub CLI signed in, use a new temporary directory.

```sh
gh run list --repo marcho78/gen-tracks --branch main --limit 5
gh release view --repo marcho78/gen-tracks
folder=$(mktemp -d)
gh release download --repo marcho78/gen-tracks --dir "$folder" \
  -p release.json -p release.sig -p gen-tracks-linux-x86_64
python tools/setup.py --verify "$folder"
```

Compare the commit in `release.json` with the tested commit. An installed older build should show the newer one with `gen-tracks update check`. Confirm that `gen-tracks update download` stages it and a later desktop launch activates it. Check the build under **Settings → About**. Use a disposable library for upgrade tests.

## Maintainer responsibilities

- Restrict write access to `main` and review changes to build code, workflows, checkout permissions and signing before merge. These changes can reach every installation.
- Keep an encrypted backup of the dedicated Ed25519 private key outside the checkout. Store its PEM in the GitHub Actions secret `GEN_TRACKS_RELEASE_KEY`. Never include it in a release, a log or a Git commit. The public verification key is shipped with the app.
- To replace a lost Actions secret with the same backed-up key, send it through standard input using `gh secret set GEN_TRACKS_RELEASE_KEY --repo marcho78/gen-tracks < /path/to/private-key.pem` from a trusted machine.
- Plan key rotation before changing the pinned key. Existing installations trust the embedded key. An unplanned change requires a trusted manual reinstall. If compromise is suspected, stop publication and follow the [security process](../SECURITY.md).
- Model weights, private configuration, API keys, stream keys and personal music stay outside release assets. CI uses simulated providers and local test receivers.

## Failed or out-of-order builds

A failed test job prevents publication. Inspect the first failing step. Retry a transient runner or network failure from Actions. For a code fix, push a new commit through the same workflow. A partial upload stays in draft and can be retried. A published tag keeps its original assets. Verify the latest label and the build’s commit after concurrent runs.

For a regression, revert the defective change in a new tested commit without lowering the product version. This gives users a higher build number containing the fix. The client refuses automatic downgrades. See [local recovery](install.md#recover-a-previous-version) for individual machines.
