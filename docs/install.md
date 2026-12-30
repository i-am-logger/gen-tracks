# Install and uninstall on Omarchy

[Gen Tracks](../README.md) · [User guide](help.md) · [Build from source](#build-from-source) · [Updates](#updates) · [Uninstall](#uninstall)

The signed build targets current **Omarchy on x86_64**. Use a normal desktop account. Only the package installation step may ask for administrator access. Gen Tracks installs in your home folder. No global desktop rules, system service or model downloads are required.

## Install the signed build

Use these steps for public releases. **While the repository is private, use [Private access](#private-access) for the checkout.** If someone else is installing for you, give them the [plain-text agent guide](install-agent.txt). It includes verification steps and JSON results.

### 1. Prepare Omarchy

Update Omarchy through its normal update menu, then open a terminal. This installs missing runtime packages.

```sh
omarchy pkg add git python openssl curl sqlite dbus libsecret desktop-file-utils \
  qt6-base qt6-declarative qt6-svg qt6-imageformats qt6-multimedia \
  qt6-multimedia-ffmpeg qt6-wayland ffmpeg adwaita-fonts vulkan-icd-loader
```

### 2. Get the app

Close all Gen Tracks windows, including the mini player, after active work finishes. Run this as your normal desktop user. Git saves a small checkout under `~/.local/src/gen-tracks`. Keep it for repair and uninstall.

```sh
git clone --depth 1 https://github.com/marcho78/gen-tracks.git "$HOME/.local/src/gen-tracks" &&
  python "$HOME/.local/src/gen-tracks/tools/setup.py" &&
  "$HOME/.local/bin/gen-tracks" --version
```

Already have a trusted checkout? Skip the clone and run `python tools/setup.py` from its root. Do not replace a folder containing your own changes. If you moved or deleted the checkout, use its current path or clone a fresh copy.

The installer downloads the executable, manifest and signature from the [latest release](https://github.com/marcho78/gen-tracks/releases/latest). It checks the signature, file size, SHA-256 and reported version, then installs the desktop entry, icon and licenses. The public download works without a GitHub login. A failed verification stops the install.

### Private access

Invited testers only. Complete step 1, then use this block **instead of step 2**. Skip the login line if `gh auth status` already shows the right account. If the repository is unavailable to you, wait for the public release.

```sh
omarchy pkg add github-cli
gh auth login --hostname github.com
gh repo clone marcho78/gen-tracks "$HOME/.local/src/gen-tracks" -- --depth 1 &&
  python "$HOME/.local/src/gen-tracks/tools/setup.py" &&
  "$HOME/.local/bin/gen-tracks" --version
```

### 3. Check and open

The final line should print `gen-tracks` and a version number. Press **Super + Space** and type **Gen Tracks**, or run `~/.local/bin/gen-tracks open`. The launcher expects `~/.local/bin` on your desktop PATH. For a missing launcher, see [troubleshooting](troubleshooting.md#i-cannot-find-the-app-or-the-tour).

### For agents and scripts

Append `--json` to setup, verification and removal commands for a single result on stdout. A successful install returns `ok`, `action`, `tag` and `path`. Removal returns `data_kept` in place of the tag. On a setup failure check for a nonzero exit and an `error` message. Confirm the installed version and build with `~/.local/bin/gen-tracks --json update status`. Follow the [agent guide](install-agent.txt) for the exact sequence.

## Your first session

![Setup tour with three starting paths](welcome.png)

A new library opens a seven-step tour. Pick any step, use the left and right arrows, or skip it. The tour remembers which chapter you last visited, including across upgrades. Existing libraries keep their usual startup screen. Replay with **Ctrl+Shift+F1** or **Settings → General → Setup and tour**.

- **Bring your own music** with **Ctrl+O** for files or **Ctrl+Shift+O** for a folder. Imported audio stays in its original location. Keep the folder available when listening.
- **Generate locally** with **Ctrl+Alt+M**. Check the model directory, hardware requirements, disk space and license first. Enable an existing model or approve a download. See [Local models](local-models.md) for the different runtimes.
- **Use a cloud service** with **Ctrl+Alt+K**. Open your desktop keyring, save your own key for the provider and test the connection. Review the [account and usage guide](cloud.md) before generating. **Ctrl+Alt+U** opens API usage.
- **Create a podcast** in the third chapter. Open the [script writer](podcasts.md#local-script-writers), check model sizes and choose a context. Set up speech separately or use recordings you already have. **Finish and open Podcast** takes you to the editor. **Ctrl+0** opens it later.

![Podcast setup in the first-run tour](welcome-podcast.png)

Press **F1** to search the guides offline or **?** for shortcuts. The tour itself never starts a render, purchase or broadcast.

### Desktop integration

Use Omarchy’s normal PipeWire session for playback. The file picker and Wayland screen selection use desktop portals. The Hyprland ScreenCast portal is needed for sharing a screen or area. Saving API and stream credentials requires `secret-tool` from `libsecret` and an unlocked Secret Service keyring. The optional Hermes connection needs `openssh`. The model installer checks for additional tools when you choose a model.

## Updates

**Settings → About** shows the app version, build number, last check and update controls. A successful push to `main` creates a signed release after tests pass. An eligible install checks at launch and hourly while active. A pending update waits for the next launch after all Gen Tracks desktop sessions finish. A signed update never restarts a running set. Keep GitHub CLI signed in while the repository is private.

| Command | Effect |
| --- | --- |
| `gen-tracks update status` | Show the local version, build, preference and any staged update without contacting GitHub. |
| `gen-tracks update check` | Check the signed release information. |
| `gen-tracks update download` | Download and verify a newer build for the next desktop launch. |
| `gen-tracks update discard` | Remove the staged build. Automatic checks may download it again. |
| `gen-tracks update disable` | Stop automatic checks and discard any staged update. |
| `gen-tracks update enable` | Turn automatic checks back on. |

Only the regular user-owned file `~/.local/bin/gen-tracks` is eligible. Development builds in the checkout, symbolic links and system package paths are managed separately. Set `GEN_TRACKS_NO_UPDATES=1` to bypass checks and activation for one launch. The switch and staged files live in `~/.local/state/gen-tracks/updates` and apply across libraries for this user.

### Verify an offline copy

Download all three files from the same release on a machine with access. Copy the folder to the target computer. With the trusted checkout available, run the following commands.

```sh
python tools/setup.py --verify /path/to/release
python tools/setup.py --from-dir /path/to/release
```

### Recover a previous version

After an automatic replacement, the previous executable is saved at `~/.local/bin/.gen-tracks.previous`. Close all windows and wait for jobs to finish. Check that this file exists and is a version you trust. Disable updates first, then restore the previous executable. This only changes the program. Keep separate [library and recording backups](manual.md#library-backups) in case an older version needs them.

```sh
(
  set -eu
  cd "$HOME/.local/bin"
  test -x .gen-tracks.previous
  ./.gen-tracks.previous --version
  ./gen-tracks update disable
  replacement=$(mktemp .gen-tracks-restore.XXXXXXXX)
  install -m755 .gen-tracks.previous "$replacement"
  mv -T "$replacement" gen-tracks
  ./gen-tracks --version
)
```

If the installed app cannot run at all, use the installer with a known good [release folder](#verify-an-offline-copy). Start once with `GEN_TRACKS_NO_UPDATES=1 gen-tracks open`. For a lasting pause use `gen-tracks update disable`. Enable updates again when the problem is resolved.

## Build from source

### Nix with devenv

From the checkout, run the following commands. The first build fetches the pinned engine sources and compiles the Vulkan shaders. It leaves the model cache untouched.

```sh
devenv shell -- build-gen-tracks
devenv shell -- gen-tracks open
devenv shell -- test-gen-tracks -j1
```

The build enables CPU optimizations for the local machine. Use `devenv shell -- build-gen-tracks -DGGML_NATIVE=OFF` for a portable build. The test command runs the project’s suites with a temporary audio server and an isolated session bus. The environment supplies Qt, FFmpeg, llama.cpp and the tools for managed downloads. To use Vulkan, the host needs a compatible graphics driver. Run `devenv shell -- gen-tracks models list --compatible` for an offline check. See [Local models](local-models.md) for setup.

The Nix build includes the `secret-tool` client. Saving credentials across launches also requires a desktop service that provides `org.freedesktop.secrets` on the user session bus. If you use GPG and `pass` without that service, leave **Save in desktop keyring** off in [Broadcast setup](broadcast.md). You can still broadcast and enter the key again the next time you open Gen Tracks.

For [stem separation](manual.md#separate-vocals-and-instruments), devenv supplies a separate CPU Python environment with NumPy, PyTorch and TorchAudio. Select a song, press **Ctrl+Shift+S** and choose **Download 335 MB**, or run `devenv shell -- gen-tracks models install htdemucs`. The app verifies the weights and reuses them offline.

### Arch and Omarchy

Install the runtime packages above and clone the repository. Add a C++17 compiler, CMake 3.21 or later, current Rust (at least 1.89), and the audio test tools. If rustup already supplies Rust, omit `rust` from the package command.

```sh
omarchy pkg add base-devel cmake rust openssh ttf-dejavu libpulse shaderc spirv-headers vulkan-headers
bin/build
bin/test -j1
./build/gen-tracks open
```

Run these commands from the checkout in your desktop session. CMake verifies the pinned ggml, minimaxmusic.cpp, acestep.cpp, sa3.cpp and stable-diffusion.cpp source archives by SHA-256 and links their inference code into the app. For a CPU-only build, pass `-DGGML_VULKAN=OFF` to `bin/build`. This skips the Vulkan shader tools and loader dependency for the built-in engines. Qt 6.8 or newer with private GUI headers is required. Use FFmpeg with x264, AAC and LAME. Rebuild after changes to Qt or FFmpeg. To install a tested source build, quit the app first.

```sh
cmake --install build --prefix "$HOME/.local"
update-desktop-database "$HOME/.local/share/applications"
~/.local/bin/gen-tracks check --json
```

A source build installed at the standard user path can receive official releases. Run `~/.local/bin/gen-tracks update disable` before opening it if you want to manage your own builds. The [development guide](manual.md#development) describes additional checks.

## Uninstall

If you want to remove saved provider credentials, clear them in **Settings → Cloud** before removing the application. Remove saved broadcast credentials from the destination settings as well. Finish any renders or broadcasts and quit the app, including the mini player. Run the following as the same desktop user.

```sh
python "$HOME/.local/src/gen-tracks/tools/setup.py" --uninstall
```

If you chose another folder, run `python tools/setup.py --uninstall` in that checkout. To confirm removal, run `test ! -e "$HOME/.local/bin/gen-tracks" && echo "Removed"`.

This removes the user executable, saved previous executable, staged download, launcher, icon and installed license files. It keeps the checkout, shared packages, update preference, keyring entries and user data. Reinstalling at the same location can reuse your library.

| Kept by default | Typical location |
| --- | --- |
| Library database, settings, artwork and snapshots | `~/.local/share/gen-tracks/` or `$XDG_DATA_HOME/gen-tracks/` |
| Generated recordings and mixes | `~/Music/Gen Tracks/` |
| GGUF music, artwork and speech downloads | `~/.cache/gen-tracks/models/` or `$XDG_CACHE_HOME/gen-tracks/models/` |
| Other managed runtimes, custom folders and older installations | `~/Models/Gen-Tracks/` or the selected models folder |
| Managed script writers and their private runtimes | `~/Models/Gen-Tracks/writers/` |
| Original imports, references and exported files | Folders you selected |

Custom folders may differ. Verify them in Settings before removal. A database backup does not contain the music files. Keep a separate copy of audio, references and exports.
