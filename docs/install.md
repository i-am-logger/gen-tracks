# Install and uninstall Gen Tracks

[Gen Tracks](../README.md) · [User guide](help.md) · [NixOS and Nix](#nixos-and-nix) · [Build from source](#build-from-source) · [Updates](#updates) · [Uninstall](#uninstall)

The signed build targets current **Omarchy on x86_64**. Use a normal desktop account. Only the package installation step may ask for administrator access. Gen Tracks installs in your home folder. No global desktop rules, system service or model downloads are required.

## Install the signed build

The release is public. No GitHub login or API key is required. For scripted installs, use the [plain-text agent guide](install-agent.txt) with JSON verification.

### 1. Prepare Omarchy

Update Omarchy through its normal update menu, then open a terminal. This installs missing runtime packages.

```sh
omarchy pkg add git python openssl curl sqlite dbus libsecret desktop-file-utils \
  qt6-base qt6-declarative qt6-svg qt6-imageformats qt6-multimedia \
  qt6-multimedia-ffmpeg qt6-wayland ffmpeg libpipewire adwaita-fonts vulkan-icd-loader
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

### 3. Check and open

The final line should print `gen-tracks` and a version number. Press **Super + Space** and type **Gen Tracks**, or run `~/.local/bin/gen-tracks open`. The launcher expects `~/.local/bin` on your desktop PATH. For a missing launcher, see [troubleshooting](troubleshooting.md#i-cannot-find-the-app-or-the-tour).

### For agents and scripts

Append `--json` to setup, verification and removal commands for a single result on stdout. A successful install returns `ok`, `action`, `tag`, `path`, `channel` and `installedChannel`. Removal returns `data_kept` in place of the tag. On a setup failure check for a nonzero exit and an `error` message. Confirm the installed version and build with `~/.local/bin/gen-tracks --json update status`. Follow the [agent guide](install-agent.txt) for the exact sequence.

## NixOS and Nix

Use Nix on **x86_64 Linux** with `nix-command` and `flakes` enabled. To enable them for one command, replace `nix` with `nix --extra-experimental-features 'nix-command flakes'`. Run Studio from any folder without installing it into your profile.

```sh
nix run github:marcho78/gen-tracks
```

The GitHub URL uses the default branch. For a fork or a branch under review, use `github:OWNER/gen-tracks/BRANCH` wherever the guide uses `github:marcho78/gen-tracks`. Inside a checkout with `flake.nix`, use `nix run .`.

The first run downloads build dependencies and compiles Gen Tracks. Later runs reuse the Nix store. The package includes Qt, FFmpeg and the built-in CPU and Vulkan engines. Your desktop supplies audio, graphics drivers and an optional Secret Service keyring. Choose a model in **Local models** to download and verify its weights. To check hardware compatibility offline after the build, run `nix run github:marcho78/gen-tracks -- models list --compatible`.

### Install for your user

```sh
nix profile add github:marcho78/gen-tracks#gen-tracks
gen-tracks
```

From a checkout, use `nix profile add .#gen-tracks`. Older Nix versions call [`nix profile add`](https://nix.dev/manual/nix/stable/command-ref/new-cli/nix3-profile-add.html) `nix profile install`.

Use `nix profile upgrade gen-tracks` to update or `nix profile remove gen-tracks` to uninstall. For a checkout, pull new changes first. The in-app updater stays disabled for Nix packages. Removing the package keeps your library, recordings and downloaded models.

### Add to a NixOS configuration

Add this input to your system flake and include `gen-tracks` in the arguments to `outputs`.

```nix
inputs.gen-tracks.url = "github:marcho78/gen-tracks";
```

Add the following module to your `nixpkgs.lib.nixosSystem` modules list. If you use Home Manager, the same package expression works in `home.packages`.

```nix
({ pkgs, ... }: {
  environment.systemPackages = [
    gen-tracks.packages.${pkgs.stdenv.hostPlatform.system}.default
  ];
})
```

Rebuild your configuration as usual. To update, run `nix flake update gen-tracks` in your configuration repository and rebuild. To uninstall, remove the package and input and rebuild.

## Your first session

![Setup tour with three starting paths](welcome.png)

A new library opens a seven-step tour. Pick any step, use the left and right arrows, or skip it. The tour remembers which chapter you last visited, including across upgrades. Existing libraries keep their usual startup screen. Replay with **Ctrl+Shift+F1** or **Settings → General → Setup and tour**.

- **Bring your own music** with **Ctrl+O** for files or **Ctrl+Shift+O** for a folder. Imported audio stays in its original location. Keep the folder available when listening.
- **Generate locally** with **Ctrl+Alt+M**. Check the model directory, hardware requirements, disk space and license first. Enable an existing model or approve a download. See [Local models](local-models.md) for the different runtimes.
- **Try the prompt writer** in Studio. Choose a music model, type an idea and press **Ctrl+J**. Review the suggestion before applying it. [Title writer and Prompt writer](writer-settings.png) are in **Settings → General**.
- **Use a cloud service** with **Ctrl+Alt+K**. Open your desktop keyring, save your own key for the provider and test the connection. Review the [account and usage guide](cloud.md) before generating. **Ctrl+Alt+U** opens API usage.
- **Create a podcast** in the third chapter. Open the [script writer](podcasts.md#local-script-writers), check model sizes and choose a context. Set up speech separately or use recordings you already have. **Finish and open Podcast** takes you to the editor. **Ctrl+0** opens it later.

![Podcast setup in the first-run tour](welcome-podcast.png)

Press **F1** to search the guides offline or **?** for shortcuts. The tour itself never starts a render, purchase or broadcast.

### Desktop integration

Use Omarchy’s normal PipeWire session for playback. Broadcast uses PipeWire and WirePlumber to list microphones and playing apps when you open Inputs. Each source starts off. The file picker and Wayland screen selection use desktop portals. The Hyprland ScreenCast portal is needed for sharing a screen or area. Saving API and stream credentials requires `secret-tool` from `libsecret` and an unlocked Secret Service keyring. For a session-only broadcast, turn off **Save in desktop keyring**. You can retry a failed lookup without losing destinations you already configured. The optional Hermes connection needs `openssh`. The model installer checks for additional tools when you choose a model.

## Updates

A tested push to `main` publishes a signed build. By default, Gen Tracks checks at launch and hourly while the window is active. Once Gen Tracks verifies the release information, **Update available** appears in the sidebar above Help and Settings. Follow the download there. The notice changes to **Update ready** when the file has been verified. In a narrow window, look for the highlighted arrow with a dot. Click the notice to open **Settings → About**.

- Choose **Restart to update** and confirm, or keep working and let Gen Tracks install the update the next time you open it. Pause playback, finish any active jobs, end your broadcast, save your settings and close other Gen Tracks windows before restarting. Gen Tracks saves your draft. Playback positions and temporary broadcast inputs reset.
- To check manually, open **Settings → About → Check now**. If automatic updates are off, choose **Download update** when you see **Update available**. Gen Tracks checks the release signature and the download before offering a restart.
- **Discard update** removes the downloaded copy. Automatic checks can download it again. Switch off **Automatic updates** to discard the download and stop background checks.
- If you see **View releases**, update using your original installation method. For example, follow the [Nix instructions](#nixos-and-nix) for a Nix installation.

| Command | Effect |
| --- | --- |
| `gen-tracks update status` | Show the local version, build, preference and any staged update without contacting GitHub. |
| `gen-tracks update channel beta` | Opt in to early builds. This changes the preference locally. |
| `gen-tracks update channel stable` | Stop receiving betas. This changes the preference locally. |
| `gen-tracks update check` | Check the signed release information for your channel. |
| `gen-tracks update download` | Download and verify a newer build for the next desktop launch. |
| `gen-tracks update discard` | Remove the staged build. Automatic checks may download it again. |
| `gen-tracks update disable` | Stop automatic checks and discard any staged update. |
| `gen-tracks update enable` | Turn automatic checks back on. |

Only the regular user-owned file `~/.local/bin/gen-tracks` is eligible. Development builds in the checkout, symbolic links and system package paths are managed separately. Set `GEN_TRACKS_NO_UPDATES=1` to bypass checks and activation for one launch. The switch and staged files live in `~/.local/state/gen-tracks/updates` and apply across libraries for this user.

### Update channels

Open **Settings → About → Update channel** on a standard user installation. The banner shows what’s running. The highlighted button chooses future updates.

- **Stable** is the default. It follows regular signed releases.
- **Beta** includes tested prereleases and newer Stable releases. Choose **Beta → Join Beta** to opt in. If no newer beta is available, you can stay on Stable while enrolled. Early builds may be unstable. [Back up your library and recordings](manual.md#library-backups) before testing.

![About panel showing the installed beta version, channel selector and independent Automatic updates switch](update-channel.png)

Changing channels discards a pending download and keeps your automatic update preference. With **Automatic updates** on, the app checks the new channel immediately. Otherwise choose **Check now**. The terminal commands change only the preference. Run `gen-tracks update check` or `gen-tracks update download` separately.

**To leave Beta**, select **Stable → Switch to Stable**. Gen Tracks never automatically downgrades a newer beta. To return immediately, back up first, close Gen Tracks and run `python tools/setup.py --channel stable` from a current trusted checkout. Older software may need an older library backup.

**To install directly on Beta**, use `python tools/setup.py --channel beta` in [step 2](#2-get-the-app). Omitting `--channel` installs Stable. For bug reports, click the copy icon beside the installed version in About. Include the whole tag, such as `v0.15.1-beta.42+g1a2b3c4`. The number after `beta.` is the build and the seven characters after `+g` identify the Git commit.

### Verify an offline copy

Download all three files from the same release on a machine with access. Copy the folder to the target computer. With the trusted checkout available, run the following commands.

```sh
python tools/setup.py --verify /path/to/release
python tools/setup.py --from-dir /path/to/release
```

For a beta release, add `--channel beta` to the install command. Verification alone works for both channels.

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

### Nix development

From the repository root, `nix run .` opens Studio and `nix run . -- --version` checks the version. Use `nix develop` or `devenv shell` for the development tools. The flake and devenv share [one package definition](../nix/package.nix). Both commands below build the same store path for the same source and locked inputs.

```sh
nix build --no-link --print-out-paths .
devenv build outputs.gen-tracks
```

`nix flake check` checks the locked nixpkgs pins, the installed command, CPU backend and an offscreen Studio launch. `devenv test` also compares the package paths. Run `nix build --rebuild --no-link .` after the first build to compare a fresh build with the stored result.

When updating dependencies, run `nix flake update nixpkgs` and `devenv update nixpkgs` together and commit both lockfiles.

### Arch and Omarchy

Install the runtime packages above and clone the repository. Add a C++17 compiler, CMake 3.21 or later, current Rust (at least 1.89), and the audio test tools. If rustup already supplies Rust, omit `rust` from the package command.

```sh
omarchy pkg add base-devel cmake rust openssh ttf-dejavu libpulse pipewire pipewire-pulse wireplumber shaderc spirv-headers vulkan-headers
bin/build
bin/test -j1
./build/gen-tracks open
```

Run these commands from the checkout in your desktop session. CMake verifies the pinned ggml, minimaxmusic.cpp, acestep.cpp, sa3.cpp and stable-diffusion.cpp source archives by SHA-256 and links their inference code into the app. For a CPU-only build, pass `-DGGML_VULKAN=OFF` to `bin/build`. This skips the Vulkan shader tools and loader dependency for the built-in engines. Qt 6.8 or newer with private GUI headers is required. Use FFmpeg with x264, AAC and LAME. Rebuild after changes to Qt or FFmpeg.

To include broadcast input and output tests, run `dbus-run-session --config-file="$PWD/tests/session.conf" -- tests/ci-audio bin/test -j1`. This creates an isolated PipeWire session with virtual devices. The tests send synthetic signals to local receivers and leave your desktop audio alone.

To install a tested source build, quit the app first.

```sh
cmake --install build --prefix "$HOME/.local"
update-desktop-database "$HOME/.local/share/applications"
~/.local/bin/gen-tracks check --json
```

The standard built-in inference kernels use SSE4.2, AVX, AVX2, BMI2, FMA and F16C on x86_64. If a model reports a missing CPU instruction, run `bin/build -DGT_PORTABLE_CPU=ON` for baseline x86_64 kernels. You can combine that with `-DGGML_VULKAN=OFF` to skip Vulkan. These options persist in the CMake build directory. Set them back to their defaults with `bin/build -DGT_PORTABLE_CPU=OFF -DGGML_VULKAN=ON`.

A source build installed at the standard user path can receive official releases. Run `~/.local/bin/gen-tracks update disable` before opening it if you want to manage your own builds. The [development guide](manual.md#development) describes additional checks.

## Uninstall

For a [Nix installation](#nixos-and-nix), remove the package from your profile or configuration. The following steps apply to the signed Omarchy installer.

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
| GGUF music, artwork, speech and Hybrid Demucs downloads | `~/.cache/gen-tracks/models/` or `$XDG_CACHE_HOME/gen-tracks/models/` |
| Other managed runtimes, custom folders and older installations | `~/Models/Gen-Tracks/` or the selected models folder |
| Managed script writers and their private runtimes | `~/Models/Gen-Tracks/writers/` |
| Original imports, references and exported files | Folders you selected |

Custom folders may differ. Verify them in Settings before removal. A database backup does not contain the music files. Keep a separate copy of audio, references and exports.
