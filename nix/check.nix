{
  runCommand,
  gen-tracks,
  dbus,
  jq,
  makeFontsConf,
  dejavu_fonts,
}:
runCommand "gen-tracks-studio-check"
  {
    nativeBuildInputs = [
      gen-tracks
      dbus
      jq
    ];
    FONTCONFIG_FILE = makeFontsConf { fontDirectories = [ dejavu_fonts ]; };
  }
  ''
    export HOME="$TMPDIR/home" XDG_RUNTIME_DIR="$TMPDIR/runtime" LC_ALL=C.UTF-8
    mkdir -m 700 "$HOME" "$XDG_RUNTIME_DIR"
    export GEN_TRACKS_BACKEND=cpu
    gen-tracks check --json | jq -e '.status | .ffmpeg and .ffprobe'
    gen-tracks models list --device cpu --json | jq -e 'length > 0 and all(.[]; .requires == [])'
    gen-tracks update status --json | jq -e '.managed == false'
    gen-tracks --gguf-worker --probe CPU | grep '^CPU[[:space:]]'

    # Exercise the installed Qt wrapper and the no-argument launch used by nix run.
    export QT_QPA_PLATFORM=offscreen QT_QUICK_BACKEND=software
    export OMARCHY_LOOK_SCREENSHOT="$TMPDIR/studio.png" OMARCHY_LOOK_SIZE=920x640
    timeout 45 dbus-run-session --config-file=${../tests/session.conf} -- gen-tracks
    test -s "$OMARCHY_LOOK_SCREENSHOT"
    touch "$out"
  ''
