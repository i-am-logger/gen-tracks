{
  lib,
  pkgs,
  ...
}:
let
  # Demucs is independent of the music models and their Python environments.
  # Keep these packages out of the interpreter used by uv and speech engines.
  demucsPython = pkgs.python3.withPackages (ps: [
    ps.numpy
    ps.torch
    ps.torchaudio
  ]);
  qtPackages = with pkgs.qt6; [
    qtbase
    qtdeclarative
    qtimageformats
    qtmultimedia
    qtsvg
    qtwayland
  ];
  fonts = pkgs.writeText "gen-tracks-fonts.conf" ''
    <?xml version="1.0"?>
    <!DOCTYPE fontconfig SYSTEM "urn:fontconfig:fonts.dtd">
    <fontconfig>
      <include ignore_missing="yes">/etc/fonts/fonts.conf</include>
      <dir>${pkgs.adwaita-fonts}/share/fonts</dir>
      <dir>${pkgs.dejavu_fonts}/share/fonts</dir>
      <cachedir prefix="xdg">fontconfig</cachedir>
    </fontconfig>
  '';
  # Pin tools that can handle secrets or execute model setup code to a
  # read-only directory. NixOS has no /usr/bin copies of these programs.
  systemTools = pkgs.linkFarm "gen-tracks-tools" {
    python = "${pkgs.python312}/bin/python3";
    demucs = "${demucsPython}/bin/python3";
    timeout = "${pkgs.coreutils}/bin/timeout";
    secret-tool = "${pkgs.libsecret}/bin/secret-tool";
    ssh = "${pkgs.openssh}/bin/ssh";
    gh = "${pkgs.gh}/bin/gh";
    llama-server = "${pkgs.llama-cpp}/bin/llama-server";
  };
in
{
  imports = [
    ./nix/codex.nix
  ];

  languages.rust.enable = true;
  env.GEN_TRACKS_SYSTEM_BIN = "${systemTools}";

  packages =
    with pkgs;
    [
      git
      gh
      coreutils
      bash
      jq
      unzip
      file
      binutils
      inotify-tools
      # Managed speech environments use CPython 3.12. Keep uv from fetching
      # an interpreter for a non-Nix distribution.
      python312
      uv
      sox
      nixfmt

      cmake
      patch
      pkg-config
      curl
      openssl
      sqlite
      ffmpeg
      dbus
      libsecret
      libnotify
      openssh
      mpv
      xdg-utils
      libpulseaudio
      pulseaudio
      pipewire
      wireplumber
      shaderc
      spirv-headers
      vulkan-headers
      vulkan-loader
      vulkan-tools
    ]
    ++ qtPackages;

  # The locally built executable doesn't have a Nix Qt wrapper.
  enterShell = ''
    export FONTCONFIG_FILE="${fonts}"
    export GEN_TRACKS_DEMUCS_PYTHON="''${GEN_TRACKS_DEMUCS_PYTHON:-${demucsPython}/bin/python3}"
    export GEN_TRACKS_PYTHON_LIBS="${
      lib.makeLibraryPath [
        pkgs.stdenv.cc.cc
        pkgs.zlib
        pkgs.libsndfile
      ]
    }"
    export QT_PLUGIN_PATH="${lib.makeSearchPath pkgs.qt6.qtbase.qtPluginPrefix qtPackages}''${QT_PLUGIN_PATH:+:$QT_PLUGIN_PATH}"
    export QML_IMPORT_PATH="${lib.makeSearchPath pkgs.qt6.qtbase.qtQmlPrefix qtPackages}''${QML_IMPORT_PATH:+:$QML_IMPORT_PATH}"
  '';

  # NixOS doesn't provide the /bin/bash used by bin/build's shebang.
  # Optimize the CPU kernels for this machine when building for local use.
  scripts.build-gen-tracks.exec = ''
    export NIX_ENFORCE_NO_NATIVE=0
    exec bash "$DEVENV_ROOT/bin/build" -DGGML_NATIVE=ON "$@"
  '';
  scripts.gen-tracks.exec = ''
    if [[ ! -x "$DEVENV_ROOT/build/gen-tracks" ]]; then
      build-gen-tracks >&2 || exit $?
    fi
    exec "$DEVENV_ROOT/build/gen-tracks" "$@"
  '';
  scripts.test-gen-tracks.exec = ''
    set -e
    cd "$DEVENV_ROOT"
    build-gen-tracks
    export QT_QPA_PLATFORM=offscreen RUST_TEST_THREADS=2
    exec dbus-run-session --config-file="$PWD/tests/session.conf" -- \
      tests/ci-audio ctest --test-dir build --output-on-failure --no-tests=error "$@"
  '';
}
