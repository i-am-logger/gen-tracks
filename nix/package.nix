{
  lib,
  stdenv,
  fetchurl,
  runCommandLocal,
  rustPlatform,
  cargo,
  rustc,
  cmake,
  pkg-config,
  patch,
  shaderc,
  spirv-headers,
  vulkan-headers,
  vulkan-loader,
  qt6,
  dbus,
  sqlite,
  curl,
  openssl,
  ffmpeg,
  pipewire,
  coreutils,
  libsecret,
  openssh,
  llama-cpp,
  libnotify,
  xdg-utils,
  gitMinimal,
  uv,
  python312,
  python313,
  libsndfile,
  zlib,
}:
let
  manifest = builtins.fromTOML (builtins.readFile ../Cargo.toml);

  # Keep CMake's FetchContent URLs and SHA-256s as the only engine pins.
  # Nix downloads the archives before entering the offline build sandbox.
  localArchives =
    file:
    let
      matches = builtins.split "URL ([^[:space:]]+)[[:space:]]+URL_HASH SHA256=([0-9a-f]{64})" (
        builtins.readFile (../. + "/${file}")
      );
    in
    lib.concatMapStrings (
      match:
      let
        url = builtins.head match;
        archive = fetchurl {
          inherit url;
          name = "${baseNameOf url}.tar.gz";
          sha256 = builtins.elemAt match 1;
        };
      in
      ''
        substituteInPlace ${file} --replace-fail ${lib.escapeShellArg url} ${archive}
      ''
    ) (builtins.filter builtins.isList matches);

  # Keep the evaluation cache scoped to the inputs we actually compile.
  # A single filtered path rooted at the checkout also makes devenv hash
  # ignored build directories, local models and recordings on each launch.
  tracked = lib.fileset.gitTracked ../.;
  directory =
    path:
    lib.fileset.toSource {
      root = path;
      fileset = lib.fileset.intersection tracked path;
    };

  runtime = [
    coreutils
    curl
    ffmpeg
    gitMinimal
    libnotify
    python312
    python313
    uv
    xdg-utils
  ];
in
stdenv.mkDerivation {
  pname = manifest.package.name;
  inherit (manifest.package) version;

  src = runCommandLocal "source" { } ''
    mkdir -p "$out"/{docs,tests}
    cp ${../CMakeLists.txt} "$out/CMakeLists.txt"
    cp ${../Cargo.lock} "$out/Cargo.lock"
    cp ${../Cargo.toml} "$out/Cargo.toml"
    cp ${../LICENSE} "$out/LICENSE"
    cp ${../build.rs} "$out/build.rs"
    cp ${../docs/agent.md} "$out/docs/agent.md"
    cp -r ${directory ../native} "$out/native"
    cp -r ${directory ../share} "$out/share"
    cp -r ${directory ../src} "$out/src"
    cp ${directory ../tests}/*.cpp "$out/tests/"
  '';
  cargoDeps = rustPlatform.importCargoLock { lockFile = ../Cargo.lock; };

  nativeBuildInputs = [
    cargo
    rustc
    rustPlatform.cargoSetupHook
    cmake
    pkg-config
    patch
    shaderc
    qt6.wrapQtAppsHook
    dbus
    python312
  ];
  buildInputs = [
    curl
    ffmpeg
    pipewire
    openssl
    sqlite
    qt6.qtbase
    qt6.qtdeclarative
    qt6.qtimageformats
    qt6.qtmultimedia
    qt6.qtsvg
    qt6.qtwayland
    spirv-headers
    vulkan-headers
    vulkan-loader
  ];

  # Keep the app's absolute paths to trusted helpers on NixOS.
  postPatch =
    localArchives "native/CMakeLists.txt"
    + localArchives "native/ace.cmake"
    + ''
      substituteInPlace src/broadcast.rs src/cloud/credentials.rs \
        --replace-fail /usr/bin/timeout ${coreutils}/bin/timeout
      substituteInPlace src/broadcast.rs src/cloud/{credentials,mod}.rs \
        --replace-fail /usr/bin/secret-tool ${libsecret}/bin/secret-tool
      substituteInPlace src/cloud/hermes.rs --replace-fail /usr/bin/ssh ${openssh}/bin/ssh
      substituteInPlace src/stems.rs src/podcast/{managed,voice,writer}.rs \
        --replace-fail '"/usr/bin/python"' '"${python312}/bin/python3"'
      substituteInPlace src/podcast/managed.rs \
        --replace-fail /usr/bin/llama-server ${llama-cpp}/bin/llama-server
    '';

  cmakeBuildType = "Release";
  cmakeFlags = [
    "-DGT_PORTABLE_CPU=ON"
    "-DGGML_VULKAN=ON"
  ];
  env.CARGO_NET_OFFLINE = "true";
  buildPhase = ''
    runHook preBuild
    # Match bin/build's memory limit on many-core hosts.
    jobs=$NIX_BUILD_CORES
    if (( jobs > 12 )); then jobs=12; fi
    export CARGO_BUILD_JOBS=$jobs
    cmake --build . --target studio_app --parallel "$jobs"
    runHook postBuild
  '';
  installPhase = ''
    runHook preInstall
    cmake --install .
    runHook postInstall
  '';

  qtWrapperArgs = [
    "--prefix PATH : ${lib.makeBinPath runtime}"
    "--set GEN_TRACKS_NO_UPDATES 1"
    # The optional speech and stem runtimes use binary Python wheels.
    "--suffix LD_LIBRARY_PATH : ${
      lib.makeLibraryPath [
        stdenv.cc.cc
        zlib
        libsndfile
      ]
    }"
  ];

  doInstallCheck = true;
  installCheckPhase = ''
    runHook preInstallCheck
    "$out/bin/gen-tracks" --version | grep -Fx "gen-tracks $version"
    test -s "$out/share/applications/gen-tracks.desktop"
    test -s "$out/share/icons/hicolor/scalable/apps/gen-tracks.svg"
    runHook postInstallCheck
  '';

  meta = {
    inherit (manifest.package) description;
    homepage = "https://github.com/marcho78/gen-tracks";
    license = lib.licenses.mit;
    mainProgram = manifest.package.name;
    platforms = [ "x86_64-linux" ];
  };
}
