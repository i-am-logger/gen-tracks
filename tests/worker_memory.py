"""Observations for optional live model tests. Never signal a process."""
from pathlib import Path
import json
import os
import shutil
import subprocess
import sys
import tempfile
import time


def identity(pid):
    try:
        fields = Path(f"/proc/{pid}/stat").read_bytes().rsplit(b")", 1)[1].split()
        if fields[0] not in (b"Z", b"X"):
            return int(fields[3]), int(fields[19])  # session, start time
    except (FileNotFoundError, ProcessLookupError):
        return None


def compute_pids():
    if not shutil.which("nvidia-smi"):
        return set()
    raw = subprocess.check_output(
        ["nvidia-smi", "--query-compute-apps=pid", "--format=csv,noheader,nounits"],
        timeout=5, text=True)
    return {int(n) for n in raw.split() if n.isdecimal()}


class WorkerProbe:
    def __init__(self, command, model):
        self.command, self.model = command, model
        self.leaders, self.seen = set(), {}
        self.ram, self.vram = 0, 0
        initial = command("resources")
        assert initial["workers"] == []
        self.available = initial["available"]

    def sample(self):
        snapshot = self.command("resources")
        for worker in snapshot["workers"]:
            assert worker["model"] == self.model, worker
            pid = worker["pid"]
            if pid not in self.leaders:
                print("Worker", pid, self.model, worker["language_model"] or "",
                      worker["architecture"] or "", flush=True)
                self.leaders.add(pid)
            for process in worker["processes"]:
                member = process["pid"]
                info = identity(member)
                if info:
                    assert info[0] == pid
                    if member not in self.seen:
                        print("Process", member, process["name"], flush=True)
                    self.seen[member] = info
            self.ram = max(self.ram, worker["ram"] or 0)
            self.vram = max(self.vram, worker["vram"] or 0)
        return snapshot

    def run(self, binary, env, *args):
        with tempfile.TemporaryFile() as result:
            cmd = [binary, "--json", *map(str, args)]
            with subprocess.Popen(cmd, env=env, stdout=result) as proc:
                while proc.poll() is None:
                    try:
                        proc.wait(timeout=1)
                    except subprocess.TimeoutExpired:
                        self.sample()
            if proc.returncode:
                raise subprocess.CalledProcessError(proc.returncode, cmd)
            self.released()
            result.seek(0)
            return json.load(result)

    def released(self):
        assert self.leaders and self.seen and self.ram, "No active model sample"
        # Check procfs and the driver independently of the app's own registry.
        for _ in range(25):
            live = [pid for pid, saved in self.seen.items() if identity(pid) == saved]
            allocated = compute_pids().intersection(self.seen)
            if not live and not allocated:
                break
            time.sleep(0.2)
        assert not live and not allocated, (live, allocated)
        final = self.command("resources")
        assert final["workers"] == []
        print(f"PASS · {self.model} PIDs {sorted(self.seen)} released. Sampled peaks "
              f"{self.ram/2**30:.2f} GiB RAM (PSS), {self.vram/2**20:.0f} MiB VRAM. "
              f"Available RAM {self.available/2**30:.2f} → {final['available']/2**30:.2f} GiB.",
              flush=True)


if __name__ == "__main__":
    # Exercise the text models independently of the audio generation stack.
    binary = Path(sys.argv[1]).resolve(strict=True)
    with tempfile.TemporaryDirectory(prefix="gen-tracks-writing-") as tmp:
        env = dict(os.environ, GEN_TRACKS_HOME=tmp, GEN_TRACKS_AUDIO=str(Path(tmp) / "audio"))

        def command(*args):
            return json.loads(subprocess.check_output([binary, "--json", *args], env=env))

        for size, flags in [("0.6B", []), ("1.7B", ["--large"])]:
            probe = WorkerProbe(command, f"acestep-5Hz-lm-{size}")
            result = probe.run(binary, env, "assist", "Gentle ambient instrumental with warm pads", *flags)
            assert result["caption"].strip()
        assert command("cloud", "usage")["models"] == []
