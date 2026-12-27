# Install and uninstall on Omarchy

[Gen Tracks](../README.md) · [User guide](help.md) · [Build from source](#build-from-source) · [Updates](#updates) · [Uninstall](#uninstall)

The signed build targets current **Omarchy on x86_64**. Use a normal desktop account. Only the package installation step may ask for administrator access. Gen Tracks installs in your home folder. No global desktop rules, system service or model downloads are required.

## Install the signed build

1. Update Omarchy through its normal update menu. Install the runtime packages that are missing.

   ```sh
   omarchy pkg add github-cli git python openssl curl sqlite dbus libsecret desktop-file-utils \
     qt6-base qt6-declarative qt6-svg qt6-imageformats qt6-multimedia \
     qt6-multimedia-ffmpeg qt6-wayland ffmpeg adwaita-fonts
   ```

2. The repository is private. Use a GitHub account with read access. If you already signed in, check `gh auth status` and skip the login command. Keep your token in the GitHub CLI credential store.

   ```sh
   gh auth login --hostname github.com
   gh repo clone marcho78/gen-tracks
   cd gen-tracks
   ```

3. Close any older Gen Tracks windows, let renders finish, then run the installer from this checkout. Keep the checkout for removal or repair.

   ```sh
   python tools/setup.py
   ~/.local/bin/gen-tracks --version
   ~/.local/bin/gen-tracks update status
   ```

4. Press **Super + Space** and type **Gen Tracks**, or run `~/.local/bin/gen-tracks open`. The launcher expects `~/.local/bin` on your desktop PATH.

The installer downloads the executable, manifest and signature from the [latest release](https://github.com/marcho78/gen-tracks/releases/latest). It verifies the signature, size and SHA-256 and checks that the program starts far enough to report the expected version. It also installs the desktop entry, icon and license files. Only run the installer from a checkout you trust.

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

Install the runtime packages above and clone the repository. Add a C++17 compiler, CMake 3.21 or later, current Rust (at least 1.89), and the audio test tools. If rustup already supplies Rust, omit `rust` from the package command.

```sh
omarchy pkg add base-devel cmake rust openssh ttf-dejavu libpulse
bin/build
bin/test -j1
./build/gen-tracks open
```

Run these commands from the checkout in your desktop session. Qt 6.8 or newer with private GUI headers is required. Use FFmpeg with x264, AAC and LAME. Rebuild after changes to Qt or FFmpeg. To install a tested source build, quit the app first.

```sh
cmake --install build --prefix "$HOME/.local"
update-desktop-database "$HOME/.local/share/applications"
~/.local/bin/gen-tracks check --json
```

A source build installed at the standard user path can receive official releases. Run `~/.local/bin/gen-tracks update disable` before opening it if you want to manage your own builds. The [development guide](manual.md#development) describes additional checks.

## Uninstall

If you want to remove saved provider credentials, clear them in **Settings → Cloud** before removing the application. Remove saved broadcast credentials from the destination settings as well. Close all Gen Tracks windows and finish any renders. In the project checkout, run the following as the same desktop user.

```sh
python tools/setup.py --uninstall
```

This removes the user executable, saved previous executable, staged download, launcher, icon and installed license files. It keeps the checkout, shared packages, update preference, keyring entries and user data. Reinstalling at the same location can reuse your library.

| Kept by default | Typical location |
| --- | --- |
| Library database, settings, artwork and snapshots | `~/.local/share/gen-tracks/` or `$XDG_DATA_HOME/gen-tracks/` |
| Generated recordings and mixes | `~/Music/Gen Tracks/` |
| Managed model runtimes and weights | `~/Models/Gen-Tracks/` |
| Managed script writers and their private runtimes | `~/Models/Gen-Tracks/writers/` |
| Original imports, references and exported files | Folders you selected |

Custom folders may differ. Verify them in Settings before removal. A database backup does not contain the music files. Keep a separate copy of audio, references and exports.
