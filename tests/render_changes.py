"""Run two real Turbo edits on an owned 15–590 second 48 kHz recording."""
from pathlib import Path
import json
import os
import subprocess
import sys
import tempfile


def pcm(path):
    return subprocess.check_output(["ffmpeg", "-nostdin", "-v", "error", "-i", path,
                                    "-vn", "-ar", "48000", "-ac", "2", "-f", "s24le", "-"])


def verify(before, extended, revised):
    rate = 48000 * 2 * 3
    a = pcm(before)
    b = pcm(extended)
    c = pcm(revised)
    assert len(b) == len(a) + 10 * rate
    assert b[:len(a)-rate//25] == a[:-rate//25]
    assert len(set(b[len(a)+rate:])) > 64
    assert len(c) == len(a)
    assert c[:7*rate] == a[:7*rate]
    assert c[13*rate:] == a[13*rate:]
    assert c[7*rate:13*rate] != a[7*rate:13*rate]
    assert len(set(c[7*rate:13*rate])) > 64
    print("PASS · extension duration and 40 ms join, 6 s replacement, original samples outside edits")


def check(binary, path):
    with tempfile.TemporaryDirectory() as temp:
        env = dict(os.environ, GEN_TRACKS_HOME=temp+"/library", GEN_TRACKS_AUDIO=temp+"/music")

        def command(*args):
            return json.loads(subprocess.check_output([binary, *map(str, args), "--json"], env=env))

        parent = command("import", path)["ids"][0]
        prompt = "Original instrumental with bright felt piano, gently brushed drums and a warm bass."
        for option in (["--extend",10], ["--replace",7,13]):
            command("generate", prompt, "--model", "turbo", "--parent", parent,
                    *option, "--seed", 4203, "--enqueue")
        command("resume")
        jobs = sorted(command("queue")["jobs"], key=lambda j: j["id"])
        for job in jobs:
            assert job["state"] == "complete", job["error"]
            assert job["recipe"]["parent"] == parent and not job["recipe"]["settings"]["thinking"]
        verify(path, *[command("show", j["track"])["path"] for j in jobs])


if __name__ == "__main__":
    check(*sys.argv[1:])
