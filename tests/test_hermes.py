"""Run the SSH payload in memory against a fake Agent DJ music session."""
from contextlib import asynccontextmanager, redirect_stdout
import io
import json
from pathlib import Path
import runpy
import sys
import types
import unittest
from unittest.mock import patch


BRIDGE = Path(__file__).resolve().parents[1] / "src/cloud/agent_dj.py"


class MusicError(Exception):
    pass


class AgentDJ(unittest.TestCase):
    def exercise(self, request, *, reject=False, malformed=False):
        calls = []

        class Ace:
            async def account(self):
                calls.append(("account", {}))
                return "Connected"

            async def call(self, name, /, **args):
                calls.append((name, args))
                if name == "get_skill":
                    return "For instrumental songs use section tags"
                if name == "create_song":
                    if reject:
                        raise MusicError("insufficient credits and private response text")
                    return {"ids": ["bad/path"] if malformed else ["song-A", "song-B"]}
                if name == "get_song":
                    return {"songs": [
                        {"status": "ready", "id": "unrelated", "duration_sec": 60},
                        {"status": "ready", "id": "song-A", "duration_sec": 44},
                        {"status": "ready", "id": "song-B", "duration_sec": 61},
                    ]}
                if name == "download_song":
                    return {"download_url": "https://example.org/render.wav"}
                raise AssertionError("Unsupported method")

        @asynccontextmanager
        async def connection():
            yield Ace()

        module = types.ModuleType("backend.music_mcp")
        module.connection = connection
        module.MusicError = MusicError
        output = io.StringIO()
        with patch.dict(sys.modules, {"backend.music_mcp": module}), \
                patch.object(sys, "stdin", io.StringIO(json.dumps(request))), redirect_stdout(output):
            runpy.run_path(str(BRIDGE), run_name="__main__")
        return calls, [json.loads(line) for line in output.getvalue().splitlines()]

    def test_read_only_account(self):
        calls, events = self.exercise({"probe": True})
        self.assertEqual(calls, [("account", {})])
        self.assertEqual(events, [{"connected": True}])

    def test_submission_then_recovery(self):
        params = {"title": "One 'two' & three", "duration_sec": 60, "lyrics": "[Intro]\n[Outro]"}
        calls, events = self.exercise({"ids": [], "params": params})
        self.assertEqual([name for name, _ in calls],
                         ["account", "get_skill", "create_song", "get_song", "download_song"])
        self.assertEqual(calls[2][1], params)
        self.assertEqual(events[0], {"submitting": True})
        self.assertEqual(events[1], {"ids": ["song-A", "song-B"]})
        self.assertEqual(calls[-1][1], {"id": "song-B", "format": "wav"})
        recovered, retry = self.exercise({"ids": events[1]["ids"], "params": params})
        self.assertEqual(recovered, calls[-2:])
        self.assertEqual(retry, [events[-1]])

    def test_failures_are_sanitized_and_never_resubmitted(self):
        for options, error in [({"reject": True}, "credits"), ({"malformed": True}, "uncertain")]:
            calls, events = self.exercise({"ids": [], "params": {}}, **options)
            self.assertEqual([name for name, _ in calls].count("create_song"), 1)
            self.assertEqual(events, [{"submitting": True}, {"error": error}])


if __name__ == "__main__":
    unittest.main()
