"""Publish a private test recording to three receivers bound to loopback only."""
import base64
import json
import os
from pathlib import Path
import socket
import subprocess as sp
import sys
import tempfile
from array import array
from math import cos, hypot, sin, sqrt, tau
from statistics import median
from threading import Thread

HOST = "127.0.0.1"
TOKEN = "test-broadcast-token"


def listen():
    sock = socket.socket()
    sock.bind((HOST, 0))
    return sock


def icecast(server, directory):
    with server:
        server.settimeout(15)
        conn, _ = server.accept()
        with conn, conn.makefile("rb") as stream:
            conn.settimeout(15)
            headers = []
            while line := stream.readline(4096):
                if line == b"\r\n":
                    break
                headers.append(line.decode("latin-1").strip())
            (directory / "headers").write_text("\n".join(headers))
            conn.sendall(b"HTTP/1.1 100 Continue\r\n\r\n")
            with (directory / "radio.mp3").open("wb") as file:
                while packet := stream.read1(65536):
                    file.write(packet)


def icecast_stop(directory, app, env):
    # A real Icecast mount can wait for a TCP disconnect before finishing
    # the request. The worker must close without a final HTTP response.
    with listen() as server:
        server.listen()
        server.settimeout(4)
        url = f"http://{HOST}:{server.getsockname()[1]}/stop"
        account = dict(service="icecast", endpoint=url, user="source", secret=TOKEN)
        request = json.dumps(dict(op="publish", account=account)) + "\n"
        proc = sp.Popen([app, "--broadcast-worker"], stdin=sp.PIPE, stdout=sp.PIPE,
                        stderr=sp.PIPE, cwd=directory, env=env, text=True)
        try:
            proc.stdin.write(request)
            proc.stdin.flush()
            conn, _ = server.accept()
            with conn, conn.makefile("rb") as stream:
                conn.settimeout(4)
                while (line := stream.readline(4096)) and line != b"\r\n":
                    pass
                conn.sendall(b"HTTP/1.1 100 Continue\r\n\r\n")
                out, err = proc.communicate(timeout=4)
                assert proc.returncode == 0 and json.loads(out) == {"state": "ready"}, (out, err)
                assert TOKEN not in out + err
                assert stream.read(1) == b""
        finally:
            if proc.poll() is None:
                proc.kill()
            proc.wait()


def check_mix(pcm):
    # The three receivers join at different times. Find the fader changes
    # in each decoded signal independently, in 100 ms stereo windows.
    samples = array("h", pcm)
    stride = 4800 * 2
    rms = [sqrt(sum(v*v for v in samples[i:i+stride]) / stride) / 32768
           for i in range(0, len(samples)-stride, stride)]
    # Do not count the half-full window at unmute as a second fader move.
    muted = next((i for i in range(5, len(rms)-5)
                  if max(rms[i:i+5]) < .0001 and max(rms[:i]) > .05), None)
    assert muted is not None, ("Missing stream mute", rms)
    start = next(i for i, level in enumerate(rms) if level > .05)
    quiet = [i for i in range(start, muted) if .004 < rms[i] < .035]
    assert len(quiet) >= 5, ("Missing reduced stream level", rms)
    baseline = [v for v in rms[:quiet[0]] if v > .05]
    assert baseline, ("Missing untrimmed signal", rms)
    ratio = median(rms[i] for i in quiet) / median(baseline)
    assert .085 < ratio < .18, ("Expected -18 dB trim", ratio)
    assert median(rms[-5:]) > .05, ("Muted monitor silenced the stream", rms)


def carriers(path, frequencies):
    """Measure the synthetic test sources separately after decoding."""
    samples = array("f", sp.check_output(["ffmpeg", "-v", "error", "-i", path, "-vn",
        "-ac", "1", "-ar", "8000", "-f", "f32le", "-"]))
    size = 800
    def basis(f):
        return [(cos(i*tau*f/8000), sin(i*tau*f/8000)) for i in range(size)]
    bank = [basis(f) for f in frequencies]
    def tone(block, ref):
        return 2 * hypot(sum(x*c for x,(c,_) in zip(block, ref)),
                         sum(x*s for x,(_,s) in zip(block, ref))) / size
    return [tuple(tone(samples[i:i+size], ref) for ref in bank)
            for i in range(0, len(samples)-size, size)]


def check_inputs(path):
    # The queue sends 700 Hz, the private player 3700 Hz, a virtual
    # microphone 1400 Hz and a browser 2100 Hz. A second app stays private.
    measured = carriers(path, (700, 1400, 2100, 2800, 3400, 3100, 2500, 3700))
    levels = [row[:4] for row in measured]
    assert max(row[7] for row in measured) < .008, "Private player audio reached a listener"
    assert max(row[5] for row in measured) < .008, "A private voice preview was broadcast"
    assert max(other for *_,other in levels) < .008, "An unselected app was broadcast"
    with_voice = [music for music,mic,app,_ in levels if mic > .05 and app > .05 and music > .01]
    restored = [music for music,mic,app,_ in levels if mic < .003 and app > .05 and music > .06]
    assert len(with_voice) >= 5 and len(restored) >= 4, ("Missing live inputs", levels)
    ratio = median(with_voice) / median(restored)
    assert .20 < ratio < .31, ("Expected a 12 dB music dip", ratio)
    assert sum(music < .001 and mic > .05 and app > .05 for music,mic,app,_ in levels) >= 3, \
        "Pausing music stopped mic or desktop audio"
    # Mono decoding changes absolute amplitude. Compare the manual dip to
    # the same receiver's unducked carrier, exactly as for automatic dipping.
    baseline = median(restored)
    drops = [music for music, mic, app, _, clip, *_ in measured
             if mic > .05 and app > .05 and clip > .05]
    assert len(drops) >= 5, "Missing voice drop over microphone and app audio"
    assert .20 < median(drops) / baseline < .31, "Mic and voice reductions stacked"
    assert all(row[4] < .002 for row in measured[-5:]), "Stop left a voice drop on air"
    assert sum(.20 < music / baseline < .31 and mic < .002 and app < .002
               for music,mic,app,_ in levels) >= 3, "Manual music dip missing"
    assert all(mic < .002 and app < .002 for _,mic,app,_ in levels[-5:]), "Mute leaked audio"
    # A 44.1 kHz mono AAC test signal enters the MP4 during the live source
    # switch. It should join the music only for the enabled second.
    film = [i for i, row in enumerate(measured) if row[6] > .035]
    assert 6 <= len(film) <= 17, ("Unexpected MP4 audio duration", film)
    assert all(measured[i][0] > .05 for i in film), "The MP4 silenced the music"
    assert all(row[6] < .008 for row in measured[-5:]), "Muted MP4 audio leaked"


def check_movie(path):
    # The moving MP4 carries known corner markers. Decode the received
    # picture so a frozen preview, cropped source or desk UI fails the test.
    data = sp.check_output(["ffmpeg", "-v", "error", "-i", path, "-an",
        "-vf", "fps=8,scale=24:14:flags=area", "-pix_fmt", "rgb24", "-f", "rawvideo", "-"])
    stride = 24 * 14 * 3
    def near(pixel, color):
        return all(abs(x-y) < 16 for x,y in zip(pixel, color))
    images = [data[i:i+stride] for i in range(0, len(data), stride)]
    clip = [im for im in images if near(im[:3], (59, 212, 195)) and near(im[-3:], (236, 109, 168))]
    assert len(clip) >= 11 and len(set(clip)) >= 6, ("Missing moving MP4", path.name, len(clip))


def check_video_sync(path, pcm, audio_start):
    """The solo MP4 flashes and sounds together, including after a loop."""
    times = sp.check_output(["ffprobe", "-v", "error", "-select_streams", "v:0",
        "-show_entries", "packet=pts_time", "-of", "csv=p=0", path]).splitlines()
    pixels = sp.check_output(["ffmpeg", "-v", "error", "-i", path, "-an",
        "-vf", "crop=4:4,scale=1:1:flags=area", "-fps_mode", "passthrough",
        "-pix_fmt", "gray", "-f", "rawvideo", "-"])
    assert len(pixels) == len(times)
    flashes = [float(times[i]) for i in range(1, len(pixels)) if pixels[i-1] < 180 <= pixels[i]]
    # Decoded stereo at 48 kHz. Compare presentation times, since AAC and
    # H.264 may start on different packet boundaries when the target joins.
    samples = array("h", pcm)
    stride = 480 * 2
    audible = [max(map(abs, samples[i:i+stride])) > 500 for i in range(0, len(samples), stride)]
    pulses = [audio_start+i*.01 for i in range(1, len(audible)) if audible[i] and not audible[i-1]]
    assert len(flashes) >= 2 and len(pulses) >= 2, (flashes, pulses)
    offsets = [min(abs(t-a) for a in pulses) for t in flashes
               if audio_start+.1 < t < audio_start+len(audible)*.01-.1]
    assert len(offsets) >= 2 and median(offsets) < .067, ("MP4 lip sync", flashes, pulses)
    assert sum(audible) < len(audible)*.32, "Music leaked into the film-only mix"
    print("MP4 median offset", round(median(offsets)*1000), "ms", flush=True)


def inspect(path, audio, video=False, gop=0):
    info = json.loads(sp.check_output(["ffprobe", "-v", "error", "-show_streams",
                                       "-show_format", "-of", "json", path]))
    streams = {s["codec_type"]: s for s in info["streams"]}
    assert set(streams) == ({"video", "audio"} if video else {"audio"}), info
    assert streams["audio"]["codec_name"] == audio, info
    assert streams["audio"]["sample_rate"] == "48000", info
    assert streams["audio"]["channels"] == 2, info
    timing = (gop == 90 and not os.getenv("GEN_TRACKS_TEST_AUTODJ")
              and os.getenv("GEN_TRACKS_TEST_ISOLATED") and os.getenv("GEN_TRACKS_TEST_SERVER"))
    if video:
        picture = streams["video"]
        assert picture["codec_name"] == "h264", info
        size = (1920, 1080) if os.getenv("GEN_TRACKS_TEST_FULLHD") else (1280, 720)
        assert (picture["width"], picture["height"]) == size, info
        assert picture["pix_fmt"] == "yuv420p", info
        if gop:
            flags = sp.check_output(["ffprobe", "-v", "error", "-select_streams", "v:0",
                "-show_entries", "packet=flags", "-of", "csv=p=0", path]).splitlines()
            keyframes = [i for i, flag in enumerate(flags) if b"K" in flag]
            assert keyframes[:2] == [0, gop], (path.name, keyframes, len(flags))
        # The centered artwork has bars at the edges. In the timing clip
        # the center flashes white, so sample its solid background instead.
        crop = "crop=4:4:0:0" if timing else "crop=4:4"
        rgb = sp.check_output(["ffmpeg", "-v", "error", "-sseof", "-0.4", "-i", path,
            "-frames:v", "1", "-vf", f"{crop},scale=1:1", "-pix_fmt", "rgb24", "-f", "rawvideo", "-"])
        assert len(rgb) == 3 and max(abs(a-b) for a,b in zip(rgb, (55, 100, 146))) < 7, rgb
    duration = float(info["format"]["duration"])
    assert duration >= 1, info
    sp.run(["ffmpeg", "-v", "error", "-xerror", "-i", path,
            "-f", "null", "-"], check=True, timeout=12)
    if os.getenv("GEN_TRACKS_TEST_ISOLATED"):
        # studio_tests uses test noise only if the output is the private null device.
        pcm = sp.check_output(["ffmpeg", "-v", "error", "-i", path, "-vn", "-f", "s16le", "-"])
        assert any(pcm), "Muted speakers silenced the feed"
        if timing:
            check_video_sync(path, pcm, float(streams["audio"]["start_time"]))
        if not os.getenv("GEN_TRACKS_TEST_AUTODJ") and not gop:
            check_mix(pcm)
            if os.getenv("GEN_TRACKS_TEST_SERVER"):
                check_inputs(path)
                if video:
                    check_movie(path)
        if os.getenv("GEN_TRACKS_TEST_AUTODJ") and not gop:
            levels = carriers(path, (700, 1100))
            assert any(a > .04 and b < .01 for a,b in levels[:15]), "Missing first deck"
            assert any(a > .04 and b > .04 for a,b in levels), "Missing live overlap"
            assert any(b > .04 and a < .01 for a,b in levels[-15:]), "Missing second deck"
    print(path.name, duration, "seconds", path.stat().st_size, "bytes", flush=True)


def run(directory, executable):
    env = dict(os.environ, GEN_TRACKS_HOME=str(directory / "library"),
               NO_PROXY=HOST, no_proxy=HOST)
    icecast_stop(directory, Path(executable).absolute().with_name("gen-tracks"), env)
    with listen() as radio, listen() as youtube, listen() as x, listen() as solo_y, listen() as solo_x:
        video = (youtube, x, solo_y, solo_x)
        ports = [s.getsockname()[1] for s in (radio, *video)]
        env["GEN_TRACKS_TEST_RECEIVERS"] = ",".join(map(str, ports))
        radio.listen()
        source = Thread(target=icecast, args=(radio, directory), daemon=True)
        source.start()
        receivers = []
        try:
            for i, sock in enumerate(video, 1):
                sock.close()
                # Explicit IPv4 loopback. The client is never given any public URL.
                url = f"rtmp://{HOST}:{ports[i]}/live/{TOKEN}"
                receivers.append(sp.Popen(["ffmpeg", "-nostdin", "-v", "error", "-y",
                    "-listen", "1", "-timeout", "40", "-i", url, "-c", "copy",
                    directory / f"video{i}.flv"], stderr=sp.DEVNULL))
            sp.run([executable, "-nocrashhandler", "broadcastReceivers", "broadcastRecovery"],
                   env=env, check=True, timeout=55)
            for proc in receivers:
                proc.wait(timeout=6)
            source.join(6)
            assert not source.is_alive()
        finally:
            for proc in receivers:
                if proc.poll() is None:
                    proc.kill()
                proc.wait()
    headers = (directory / "headers").read_text().splitlines()
    auth = base64.b64encode(("source:" + TOKEN).encode()).decode()
    assert headers[0] == "PUT /test.mp3 HTTP/1.1", headers
    assert "Content-Type: audio/mpeg" in headers
    assert "Authorization: Basic " + auth in headers
    assert "Ice-Name: Gen Tracks Radio" in headers
    assert not any(h.lower().startswith("transfer-encoding:") for h in headers)
    inspect(directory / "radio.mp3", "mp3")
    for i, gop in enumerate((0, 0, 60, 90), 1):
        inspect(directory / f"video{i}.flv", "aac", video=True, gop=gop)


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as tmp:
        run(Path(tmp), sys.argv[1])
