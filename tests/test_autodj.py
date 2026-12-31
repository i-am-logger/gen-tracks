"""End-to-end level, timing and pitch checks. Never opens a speaker or network socket."""
from array import array
from math import cos, hypot, sin, tau
from pathlib import Path
from subprocess import PIPE, Popen, run
from threading import Thread
import json
import os
import sys
import tempfile
import time

RATE = 48_000
DEFAULTS = dict(fade=3, sync=5, beats=4, bass=.24, vocal=.5, energy=.65,
                smart=False, level=False, trim=True, stems=True, repeat=0)


def signal(path, expression, duration, rate=RATE):
    run(["ffmpeg", "-v", "error", "-nostdin", "-threads", "1",
         "-f", "lavfi", "-i", f"aevalsrc={expression}:s={rate}:d={duration}",
         "-af", "pan=stereo|c0=c0|c1=c0", "-c:a", "flac", path], check=True, timeout=10)
    return str(path)


def render(app, songs, *, until_pass=False, stereo=False, edit_during_blend=None,
           radio=False, straight=False, offset=0, commands=(), **options):
    settings = dict(DEFAULTS, **options)
    request = dict(track=songs[0], offset=offset, queue=dict(tracks=songs, settings=settings))
    if radio:
        request.update(radio=True, straight=straight)
    channels = 5 if radio else 2
    process = Popen([app, "--auto-dj-worker"], stdin=PIPE, stdout=PIPE, stderr=PIPE)
    events, body = [], array("f")

    def log():
        for line in process.stderr:
            events.append(json.loads(line))

    reader = Thread(target=log, daemon=True)
    reader.start()
    try:
        process.stdin.write(json.dumps(request).encode() + b"\n")
        for command in commands:
            process.stdin.write(json.dumps(command).encode() + b"\n")
        process.stdin.flush()
        edited = False
        # Simulate the pull from Qt. Allow time for the independent cueing
        # thread even under load. No tests rely on an actual audio device.
        while packet := process.stdout.read(RATE * channels * 4 // 20):
            body.frombytes(packet)
            if edit_during_blend and not edited and events and events[-1]["fading"]:
                process.stdin.write(json.dumps(edit_during_blend).encode() + b"\n")
                process.stdin.flush()
                edited = True
            if until_pass and not process.stdin.closed:
                assert len(body) < channels * RATE * 35, "Loop did not start a new pass"
                if any(e["pass"] for e in events):
                    process.stdin.close()
            if events and events[-1]["waiting"]:
                time.sleep(.03)
            else:
                time.sleep(.001)
        assert process.wait(timeout=5) == 0
        reader.join(3)
    finally:
        if process.poll() is None:
            process.kill()
            process.wait()
        for stream in [process.stdin, process.stdout, process.stderr]:
            stream.close()
    assert events and len(body) > 0 and len(body) % channels == 0
    if not stereo:
        assert body[0::channels] == body[1::channels]
    assert max(body) <= 1 and min(body) >= -1
    print("Stream", round(len(body) / (channels * RATE), 3), "seconds",
          [(e["id"], e["next"], e["sync"]) for e in events if e["fading"]], flush=True)
    if radio:
        assert body[2::5] == body[3::5]
        return (body[0::5], body[2::5], body[4::5]), events
    return (body if stereo else body[0::2]), events


def amplitude(mono, start, hz, seconds=.1):
    samples = mono[round(RATE * start):][:round(RATE * seconds)]
    assert len(samples) == round(RATE * seconds)
    angle = tau * hz / RATE
    return 2 * hypot(sum(x * cos(i * angle) for i, x in enumerate(samples)),
                     sum(x * sin(i * angle) for i, x in enumerate(samples))) / len(samples)


def test_voices(app, folder):
    bed = signal(folder / "bed.flac", "0.08*sin(2*PI*400*t)", 6)
    tag = signal(folder / "id.flac", "0.1*sin(2*PI*1550*t)", 1, 24000)
    first = dict(id=10, path=bed, duration=6)
    second = dict(first, id=20)
    drop = dict(id=30, path=tag, duration=1, placement="intro", gain=-6, duck=12.5)
    before, intro, outro, after = [dict(drop, placement=p) for p in ("before", "intro", "outro", "after")]
    song = dict(first, voices=[before, outro, intro, after])
    (music, voice, cut), events = render(app, [song], radio=True, straight=True, trim=False)
    assert len(music) == RATE * 8
    assert not any(music[:RATE]) and not any(music[-RATE:])
    assert not any(voice[2*RATE:6*RATE])
    assert [e["offset"] for e in events if e["break"]] == [0, 6]
    assert all(e["speed"] == 0 and e["voice"] == 30 for e in events if e["break"])
    for start in [.3, 1.3, 6.3, 7.3]:
        assert abs(amplitude(voice, start, 1550) - .1 * 10**(-6/20)) < .0001
    for start in [1.3, 6.3]:
        assert abs(amplitude(music, start, 400)-.08) < .0001
        assert abs(cut[round(RATE*start)] - (1 - 10**(-12.5/20))) < 1.e-6
    assert cut[RATE] < .002 and cut[RATE*2 - 1] < .002 and cut[RATE*4] == 0
    # Seeking into an intro resumes at that point, without the opening break.
    (music, voice, _), events = render(app, [song], radio=True, straight=True, trim=False, offset=.6)
    assert len(music) == round(RATE * 6.4)
    assert amplitude(voice, .1, 1550) > .049
    assert not any(voice[round(RATE*.4):RATE])
    assert [e["offset"] for e in events if e["break"]] == [6]
    # The same clip can be used on both sides. Only occupied edges lose
    # their blend. A broken recording cannot cut off the music that follows.
    missing = dict(drop, id=40, path=str(folder / "missing.flac"))
    (music, voice, _), events = render(app, [dict(first, voices=[intro, after]),
        dict(second, voices=[missing, before, outro])], radio=True, trim=False)
    assert len(music) == 14 * RATE and not any(music[6*RATE:8*RATE])
    assert all(amplitude(voice, s, 1550) > .049 for s in [.4, 6.4, 7.4, 13.4])
    assert not any(e["fading"] for e in events) and events[-1]["skipped"] == 1
    (music, voice, _), events = render(app, [dict(first, voices=[intro]), dict(second, voices=[outro])],
                                      radio=True, sync=0, trim=False)
    assert len(music) == 10 * RATE and any(e["fading"] for e in events)
    assert all(amplitude(voice, s, 1550) > .049 for s in [.4, 9.4])
    for commands, duration in [([{"reserve": 10}], 12), ([{"reserve": 10}, {"reserve": 0}], 10)]:
        (music, voice, _), events = render(app, [first, second], radio=True, trim=False, sync=0,
                                          commands=commands)
        assert len(music) == duration * RATE and not any(voice)


def test_stems(app, folder):
    # Separate test frequencies represent a shared bass and two different
    # lead parts. Source and stem sample rates intentionally differ.
    songs = []
    for n, freq in enumerate([900, 1300], 1):
        gate = r"between(t\,0.5\,9.5)"
        low = f"0.12*sin(2*PI*80*t)*{gate}"
        high = f"0.1*sin(2*PI*{freq}*t)*{gate}"
        original = signal(folder / f"mix {n}.flac", low + "+" + high, 10)
        # Simulate a separator limiting stem peak levels before FLAC export.
        gain = .5 if n == 1 else 1
        voice = signal(folder / f"voice {n}.flac", f"{gain}*{high}", 10, 44100)
        bass = signal(folder / f"bass {n}.flac", f"{gain}*{low}", 10, 44100)
        songs.append(dict(id=n, path=original, vocal=voice, bass=bass, duration=10,
                          vocal_gain=gain, bass_gain=gain))
    data, events = render(app, songs)
    seam, = (e for e in events if e["fading"])
    assert not seam["sync"] and seam["span"] == 3
    assert seam["layers"] == seam["nextLayers"] == 2
    assert .38 < events[0]["offset"] < .51
    assert 15 < len(data) / RATE < 15.35
    cut = seam["at"] / RATE
    assert amplitude(data, cut + .05, 900) > .092
    assert amplitude(data, cut + 2.8, 1300) > .092
    for dt in [.1, .6, 1.1, 1.45, 2, 2.6]:
        # Neither lead fights the other. Bass level stays within 1 dB.
        assert min(amplitude(data, cut + dt, hz) for hz in [900, 1300]) < .004
        assert .11 < amplitude(data, cut + dt, 80) < .13
    # A damaged saved file and a two-stem song must both still play.
    invalid = folder / "damaged.flac"
    invalid.write_bytes(b"not audio")
    songs[0]["vocal"] = str(invalid)
    songs[1]["bass"] = ""
    data, events = render(app, songs, trim=False)
    seam, = (e for e in events if e["fading"])
    assert seam["layers"] == 0 and seam["nextLayers"] == 1
    assert events[0]["offset"] == 0 and len(data) == 17 * RATE


def test_tempo(app, folder):
    # Periodic impulses establish the grid. A separate test tone checks that
    # time stretching retains pitch, including when the key is a Camelot tag.
    songs = []
    for i, (tempo, hz, key) in enumerate([(120, 800, "A minor"), (92, 900, "E♭"), (124, 1120, "8B")], 1):
        pulse = rf"lt(mod(t\,{60/tempo})\,0.065)"
        level = .02 if i == 3 else .08
        expr = f"{level}*(sin(2*PI*{hz}*t)+2*sin(2*PI*100*t)*{pulse})"
        path = signal(folder / f"pulse-{i}.flac", expr, 12)
        songs.append(dict(id=i, path=path, key=key, duration=12, bpm=tempo))
    missing = dict(songs[0], id=4, path=str(folder / "missing.flac"))
    data, events = render(app, [songs[0], missing, *songs[1:]], smart=True, level=True)
    joined = [e for e in events if e["fading"]]
    assert [e["next"] for e in joined] == [3, 2], events
    first, second = joined
    assert first["sync"] and abs(first["nextSpeed"] - 120 / 124) < .003, first
    assert not second["sync"] and second["nextSpeed"] == 1
    assert any(e["skipped"] for e in events)
    assert amplitude(data, 14, 1120) > .04
    assert amplitude(data, 14, 1084) < .01
    assert all(max(abs(v) for v in data[i:i+2400]) > .001 for i in range(0, len(data)-2400, 2400))


def test_queue_recovery(app, folder):
    missing = dict(id=1, duration=5, path=str(folder / "unavailable.flac"))
    blank = dict(id=2, duration=5, path=signal(folder / "silence.flac", "0", 5))
    a = dict(id=3, duration=5, path=signal(folder / "carrier3.flac", "0.1*sin(2*PI*670*t)", 5))
    b = dict(id=4, duration=5, path=signal(folder / "carrier4.flac", "0.1*sin(2*PI*890*t)", 5))
    data, events = render(app, [missing, blank, a, b], repeat=1, until_pass=True)
    assert events[0]["id"] == 3 and events[0]["skipped"] == 2
    assert [e["next"] for e in events if e["fading"]][:2] == [4, 3]
    again = next(e for e in events if e["pass"])
    assert again["id"] == 3 and again["skipped"] == 2
    assert amplitude(data, .1, 670) > .095 and amplitude(data, 5, 890) > .095
    # Silence can be an intentional playlist entry. Turning skip off preserves it.
    data, events = render(app, [blank, a, missing], trim=False)
    assert events[0]["id"] == 2 and events[-1]["skipped"] == 1
    assert not any(data[:RATE]) and amplitude(data, 6, 670) > .095


def test_live_edit(app, folder):
    # The first blend must finish even if both the source and settings
    # change while its two decoder pipes are contributing to the output.
    songs = [dict(id=i, duration=10, path=signal(folder / f"edit-{i}.flac",
                  f"0.09*sin(2*PI*{hz}*t)", 10))
             for i, hz in enumerate([660, 850, 1020, 1210], 1)]
    replacement = dict(queue=dict(tracks=[songs[1], songs[3]], settings=dict(DEFAULTS, fade=2)))
    data, events = render(app, songs[:3], edit_during_blend=replacement)
    seams = [(e["id"], e["next"], e["span"]) for e in events if e["fading"]]
    assert seams == [(1, 2, 3), (2, 4, 2)], seams
    assert len(data) == 25 * RATE
    assert amplitude(data, 13, 850) > .085
    assert amplitude(data, 21, 1210) > .085 and amplitude(data, 21, 1020) < .001


def test_long_file(app, folder):
    # Three analysis seeks must still give edge times in source coordinates.
    expr = r"0.03*sin(2*PI*1160*t)*between(t\,1.5\,76)"
    full = dict(id=1, duration=78, path=signal(folder / "long.flac", expr, 78))
    data, events = render(app, [full])
    assert 1.4 < events[0]["offset"] < 1.5
    assert 74.5 < len(data) / RATE < 74.75
    assert amplitude(data, 72, 1160) > .029


def test_stereo(app, folder):
    # Opposite channel polarities disappear in mono, but this is not silence.
    path = folder / "stereo.flac"
    tone = "0.1*sin(2*PI*610*t)"
    run(["ffmpeg", "-v", "error", "-nostdin", "-f", "lavfi", "-i",
         f"aevalsrc={tone}|-{tone}:s=48000:d=3", path], check=True)
    data, events = render(app, [dict(id=1, path=str(path), duration=3)], stereo=True)
    assert events[0]["skipped"] == 0 and len(data) == 6 * RATE
    assert amplitude(data[0::2], .3, 610) > .095
    assert max(abs(l + r) for l, r in zip(data[0::2], data[1::2])) < 1e-5


def test_local_separator(app, folder):
    """Optional CPU test with installed Hybrid Demucs weights and a fresh library."""
    env = dict(os.environ, GEN_TRACKS_HOME=str(folder / "library"),
               GEN_TRACKS_AUDIO=str(folder / "music"), CUDA_VISIBLE_DEVICES="",
               HF_HUB_OFFLINE="1", TRANSFORMERS_OFFLINE="1")

    def command(*args):
        result = run([app, *map(str, args), "--json"], env=env, stdout=PIPE,
                     timeout=150, check=True)
        return json.loads(result.stdout)

    assert command("check")["status"]["stems"]["ready"], "Install the local separator first"
    songs = []
    for count in [2, 4]:
        path = folder / f"noise-{count}.flac"
        run(["ffmpeg", "-nostdin", "-v", "error", "-f", "lavfi", "-i",
             f"anoisesrc=color=pink:seed={count}:r=48000:d=7:a=.6",
             "-ac", "2", path], check=True)
        parent, = command("import", path)["ids"]
        ids = command("stems", parent, "--count", count)["ids"]
        assert len(ids) == count
        song = dict(id=parent, path=str(path), duration=7)
        for index in ids:
            part = command("show", index)
            assert part["recipe"]["parent"] == parent and part["source"] == "stem"
            assert 0 < part["stem_gain"] <= 1
            if part["stem"] in ("vocals", "bass"):
                role = "vocal" if part["stem"] == "vocals" else "bass"
                song[role] = part["path"]
                song[role + "_gain"] = part["stem_gain"]
        songs.append(song)
    data, events = render(app, songs, sync=0, stereo=True)
    overlap, = (e for e in events if e["fading"])
    assert overlap["layers"] == 1 and overlap["nextLayers"] == 2
    # The neural separator can produce different left/right estimates even
    # from mono noise. Check each channel independently over the transition.
    for channel in [data[0::2], data[1::2]]:
        for i in range(0, len(channel) - 4800, 4800):
            assert max(abs(x) for x in channel[i:i+4800]) > .005


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as directory:
        test_voices(sys.argv[1], Path(directory))
        test_stems(sys.argv[1], Path(directory))
        test_tempo(sys.argv[1], Path(directory))
        test_queue_recovery(sys.argv[1], Path(directory))
        test_live_edit(sys.argv[1], Path(directory))
        test_long_file(sys.argv[1], Path(directory))
        test_stereo(sys.argv[1], Path(directory))
        if "--separate" in sys.argv[2:]:
            test_local_separator(sys.argv[1], Path(directory))
