# Contributing to Gen Tracks

The project welcomes **functional bug reports and fixes**, **private security reports** and **proposals for new capabilities**. The maintainer owns the interface and visual direction. Please leave layout, styling, themes, artwork and interface redesigns out of issues and pull requests.

## Report a functional bug

Search existing [issues](https://github.com/marcho78/gen-tracks/issues) first. Use the functional bug form and describe one failure. Include the app version and build from **Settings → About**, Omarchy version, hardware or provider if relevant, shortest steps to reproduce, expected result and actual result. Explain any risk to a recording, library or live session. When testing [Beta](docs/install.md#update-channels), include the full installed tag from About, including the short Git revision.

A button failing to save the selected playlist is a functional issue. A request to restyle that button is outside the project’s contribution scope. Use test recordings you own and redact account details, file paths, prompts, server addresses and personal data.

## Report a security problem

Follow [SECURITY.md](SECURITY.md) before disclosing any details. Keep security reports, code changes and reproductions in a private channel agreed with the maintainer.

## Propose a new capability

Use the [proposal form](https://github.com/marcho78/gen-tracks/issues/new/choose). Describe the user problem, a concrete workflow, constraints, expected result and how to test it. Call out GPU or disk needs, external services, data sent and possible costs. Check the [roadmap](ROADMAP.md) and wait for maintainer agreement before writing code. Proposals should cover behavior. Interface designs are out of scope.

## Submit a focused fix

1. Link the functional issue or the maintainer-approved implementation proposal. Coordinate any sensitive fix privately.
2. Work on a short-lived branch from `main`. Keep changes limited to the issue. Preserve existing workflows, data and source audio.
3. Add a reproducible regression test. Use a temporary library and local fixtures. Keep provider calls, live stream destinations and personal audio out of the regular suite.
4. Update the relevant guide and changelog. The offline guide and [keyboard reference](docs/help.md#keyboard-shortcuts) share `src/HelpContent.qml`. For approved functional changes affecting those entries, regenerate with `python tools/help.py` and keep catalog translations aligned.
5. Run the checks below and summarize results, limitations and any compatibility or rollback considerations in the pull request.

## Local checks

Follow the [Omarchy build instructions](docs/install.md#build-from-source). Run checks from the checkout in a working desktop session. Clippy and rustfmt must be available on your Rust toolchain.

```sh
bin/test -j1
cargo fmt --all -- --check
cargo clippy --locked --all-targets -- -D warnings
/usr/lib/qt6/bin/qmllint --unqualified disable src/*.qml
python tools/help.py --check
git diff --check
```

The [development guide](docs/manual.md#development) lists optional render tests. Normal test runs need no model downloads, live account, streaming credentials or provider credits. Use a test library for manual checks.

```sh
sandbox=$(mktemp -d)
GEN_TRACKS_HOME="$sandbox/library" GEN_TRACKS_AUDIO="$sandbox/music" \
  GEN_TRACKS_MODELS="$sandbox/models" ./build/gen-tracks open
```

Never commit keys, provider receipts, account configuration, model weights, copyrighted recordings, personal libraries, backups or build outputs. A merge to `main` can distribute a new [signed build](docs/releases.md) to installed copies.
