"""Runs on Hermes over SSH. The existing Agent DJ login stays on that machine."""

import asyncio
import json
import re
import sys

from backend.music_mcp import MusicError, connection


def send(**data):
    print(json.dumps(data, separators=(",", ":")), flush=True)


async def run():
    request = json.load(sys.stdin)
    async with connection() as ace:
        if request.get("probe"):
            await ace.account()
            send(connected=True)
            return
        ids = request["ids"]
        if not ids:
            await ace.account()
            skill = await ace.call("get_skill", name="lyrics")
            if not isinstance(skill, str) or "instrumental" not in skill.lower():
                send(error="skill")
                return
            # Never retry a creation call, including on a transport exception.
            send(submitting=True)
            response = await ace.call("create_song", **request["params"])
            ids = (response.get("ids") or response.get("song_ids")
                   or [s.get("id") for s in response.get("songs", [])])
            if (not isinstance(ids, list) or not 1 <= len(ids) <= 8
                    or not all(isinstance(i, str) and re.fullmatch(r"[a-zA-Z0-9_-]{1,160}", i) for i in ids)):
                send(error="uncertain")
                return
            send(ids=ids)
        for _ in range(80):
            data = await ace.call("get_song", ids=ids)
            songs = [s for s in data.get("songs", []) if s.get("id") in ids]
            ready = [s for s in songs if s.get("status") == "ready"]
            if ready:
                target = request["params"]["duration_sec"]
                choice = min(ready, key=lambda s: abs((s.get("duration_sec") or 0) - target))
                for fmt in ("wav", "mp3"):
                    try:
                        result = await ace.call("download_song", id=choice["id"], format=fmt)
                        if result.get("download_url"):
                            send(url=result["download_url"])
                            return
                    except MusicError:
                        if fmt == "mp3":
                            raise
                send(error="download")
                return
            if len(songs) == len(ids) and all(s.get("status") == "failed" for s in songs):
                send(error="failed")
                return
            send(waiting=True)
            await asyncio.sleep(15)
        send(error="timeout")


try:
    asyncio.run(run())
except MusicError as exc:
    message = str(exc).lower()
    send(error="credits" if "insufficient" in message else
         "plan" if "paid plan" in message else "login")
except Exception:
    send(error="connection")
