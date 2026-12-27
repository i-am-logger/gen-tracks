"""One text request, one process. All client commands and HTTP routes are fixed."""
import http.client
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
from urllib.parse import urlsplit

os.umask(0o077)


class Problem(Exception):
    pass


def emit(**value):
    print("GT:" + json.dumps(value), flush=True)


def local_address(endpoint):
    try:
        addr = urlsplit(endpoint.strip())
        port = addr.port
    except ValueError:
        raise Problem("Choose a valid loopback server and port.") from None
    if (addr.scheme != "http" or addr.hostname not in ("localhost", "127.0.0.1", "::1")
            or addr.username is not None or not port or port < 1024
            or addr.query or addr.fragment or addr.path.rstrip("/") not in ("", "/v1")):
        raise Problem("Choose a loopback writer such as http://127.0.0.1:11434/v1 with a port above 1023.")
    return ("::1" if addr.hostname == "::1" else "127.0.0.1"), addr.port


def request(endpoint, route, data=None, token=None):
    host, port = local_address(endpoint)
    client = http.client.HTTPConnection(host, port, timeout=480 if data else 6)
    headers = {"Content-Type": "application/json"}
    if token:
        headers["Authorization"] = "Bearer " + token
    try:
        client.request("POST" if data else "GET", route, body=json.dumps(data) if data else None, headers=headers)
        response = client.getresponse()
        if response.status != 200:
            raise Problem(f"The local writer returned HTTP {response.status}. Check its model name and service status.")
        raw = response.read(2_000_001)
        if len(raw) > 2_000_000:
            raise Problem("The local writer returned too much text. Shorten the brief.")
        return json.loads(raw)
    except (OSError, http.client.HTTPException) as exc:
        raise Problem("Cannot reach the local writer. Start the model and check the port.") from exc
    finally:
        client.close()


def omarchy(*args):
    result = subprocess.run(["omarchy", "models", *args], stdin=subprocess.DEVNULL,
                            stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, timeout=360)
    if result.returncode:
        raise Problem("Omarchy could not complete this model request. Check memory and run omarchy models status.")
    return result.stdout


def models():
    info = json.loads(omarchy("status", "--json"))["models"]
    return {key: {"id": key, "name": m["name"], "endpoint": m["endpoint"], "state": m["unit"]}
            for key, m in info.items() if m.get("kind") == "text"
            and re.fullmatch(r"[a-zA-Z0-9][a-zA-Z0-9._-]{0,119}", key)}


def select(choices, model):
    if model:
        if model not in choices:
            raise Problem("This Omarchy text model is unavailable. Refresh the list and choose an installed model.")
        return choices[model]
    if not choices:
        raise Problem("Set up a text model in Omarchy, or choose another writer.")
    return next((m for m in choices.values() if m["state"] == "active"), next(iter(choices.values())))


def service(job):
    choices = models()
    action = job["action"]
    if action != "list":
        if not job["model"] or action not in ("start", "stop", "restart"):
            raise Problem("Choose an installed text model.")
        rid = select(choices, job["model"])["id"]
        if action in ("stop", "restart"):
            omarchy("stop", "--unless-used", rid)
            if models()[rid]["state"] not in ("inactive", "failed"):
                raise Problem("Another application is using this model. Try again when it finishes.")
        if action in ("start", "restart"):
            omarchy("start", rid)
        choices = models()
    return {"models": list(choices.values())}


def completion(endpoint, model, job, token=None):
    payload = {"model": model, "messages": job["messages"], "temperature": 0.58, "stream": False,
               "max_tokens": job["tokens"], "chat_template_kwargs": {"enable_thinking": False}}
    reply = request(endpoint, "/v1/chat/completions", payload, token)
    result = reply["choices"][0]
    if result.get("finish_reason") == "length":
        raise Problem("The writer ran out of space. Choose fewer minutes or a larger context.")
    return result["message"]["content"]


def omarchy_draft(job):
    model = select(models(), job["model"])
    rid = model["id"]
    # Take the endpoint exclusively from Omarchy. Never send this local
    # service's bearer token to a custom endpoint or follow a redirect.
    endpoint = model["endpoint"]
    local_address(endpoint)
    owned = model["state"] in ("inactive", "failed")
    hold = None
    try:
        if owned:
            emit(stage="startingWriter", progress=0.33)
            omarchy("start", rid)
        hold = subprocess.Popen(["omarchy", "models", "hold", rid], stdin=subprocess.PIPE,
                                stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        auth = Path.home() / ".config/omarchy/agent-local/key"
        key = auth.read_text().strip() if auth.exists() else None
        emit(stage="writingShow", progress=0.44)
        return completion(endpoint, rid, job, key)
    finally:
        if hold:
            hold.stdin.close()
            try:
                hold.wait(timeout=4)
            except subprocess.TimeoutExpired:
                hold.terminate()
                hold.wait(timeout=2)
        if owned:
            omarchy("stop", "--unless-used", rid)


def ollama(job):
    endpoint = job["endpoint"].strip() or "http://127.0.0.1:11434"
    names = [m["name"] for m in request(endpoint, "/api/tags").get("models", [])]
    model = job["model"] or next((n for n in names if "embed" not in n.lower() and "cloud" not in n.lower()), "")
    if not model or (model not in names and model + ":latest" not in names):
        raise Problem("Choose an installed Ollama model. Check the list with ollama list.")
    info = request(endpoint, "/api/show", {"model": model})
    if "cloud" in model.lower() or info.get("remote_model") or info.get("remote_host"):
        raise Problem("Choose a local Ollama model. Cloud models require a separate writer.")
    # A running model might be shared with another application.
    active = [m.get("name") for m in request(endpoint, "/api/ps").get("models", [])]
    data = {"model": model, "messages": job["messages"], "stream": False,
            "options": {"temperature": 0.58, "num_predict": job["tokens"]}}
    if "thinking" in info.get("capabilities", []):
        data["think"] = False
    if model not in active and model + ":latest" not in active:
        data["keep_alive"] = 0
    result = request(endpoint, "/api/chat", data)
    if result.get("done_reason") == "length":
        raise Problem("Ollama reached its context limit. Choose fewer minutes or shorten the notes.")
    return result["message"]["content"]


def account(job):
    name = job["writer"]
    if not job.get("allowNetwork") or name not in ("codex", "claude", "gemini", "agy"):
        raise Problem("Confirm the selected account before requesting a draft.")
    if not shutil.which(name):
        raise Problem("Install the selected CLI and sign in on this desktop first.")
    model = job.get("model", "").strip()
    if model and not re.fullmatch(r"[a-zA-Z0-9][a-zA-Z0-9_./:+-]{0,149}", model):
        raise Problem("Choose a valid model ID for this account.")
    target = ["--model", model] if model else []
    prompt = "\n\n".join(m["content"] for m in job["messages"])
    env = os.environ.copy()
    # Do not turn a user's account selection into an API key request.
    for key in ("OPENAI_API_KEY", "CODEX_API_KEY", "ANTHROPIC_API_KEY", "ANTHROPIC_AUTH_TOKEN",
                "GEMINI_API_KEY", "GOOGLE_API_KEY", "CLAUDECODE", "CODEX_THREAD_ID",
                "CLAUDE_CODE_USE_BEDROCK", "CLAUDE_CODE_USE_VERTEX", "GOOGLE_GENAI_USE_VERTEXAI"):
        env.pop(key, None)
    if name == "codex":
        cmd = ["codex", "exec", "--ephemeral", "--skip-git-repo-check", "--ignore-user-config",
               "--ignore-rules", "--sandbox", "read-only", "--no-subagents",
               "-c", "features.shell_tool=false", "-c", "features.unified_exec=false",
               "-c", 'web_search="disabled"', "--output-last-message", "answer.txt", *target, "-"]
    elif name == "claude":
        cmd = ["claude", "-p", "--tools", "", "--disable-slash-commands", "--strict-mcp-config",
               "--mcp-config", '{"mcpServers":{}}', "--setting-sources", "", "--no-session-persistence",
               "--output-format", "text", *target]
    elif name == "gemini":
        policy = Path.cwd() / "no-tools.toml"
        policy.write_text('[[rule]]\ntoolName = "*"\ndecision = "deny"\npriority = 999\n')
        cmd = ["gemini", "--policy", str(policy), "--approval-mode", "plan",
               "--output-format", "text", *target, "-p", "Write the requested script using only the supplied text."]
    else:
        cmd = ["agy", "--input-format", "stream-json", "--output-format", "stream-json", "--mode", "plan",
               "--disable-slash-commands", "--no-server", "--sandbox", "--print-timeout", "480s", *target]
        prompt = json.dumps({"event": "user", "message": {"content": prompt}}) + "\n"
    result = subprocess.run(cmd, input=prompt.encode(), stdout=subprocess.PIPE,
                            stderr=subprocess.DEVNULL, timeout=540, env=env)
    if result.returncode:
        raise Problem(f"{name} could not draft the episode. Check CLI sign-in, account limits and model selection.")
    if name == "codex":
        return Path("answer.txt").read_text()
    if name == "agy":
        for line in result.stdout.splitlines():
            item = json.loads(line)
            if item.get("event") == "result" and item["result"]["status"] == "SUCCESS":
                return item["result"]["response"]
        raise Problem("Antigravity returned no script. Check sign-in and select an available Gemini model.")
    return result.stdout.decode()


def run(job):
    if job.get("mode") == "service":
        return service(job)
    name = job["writer"]
    if name == "omarchy":
        text = omarchy_draft(job)
    elif name == "ollama":
        text = ollama(job)
    elif name == "local":
        endpoint = job["endpoint"]
        model = job["model"] or request(endpoint, "/v1/models")["data"][0]["id"]
        text = completion(endpoint, model, job)
    else:
        text = account(job)
    if not text or len(text.encode()) > 100000 or "\0" in text:
        raise Problem("The writer returned no usable script. Try a shorter brief or another model.")
    text = re.sub(r"^.*?</think>\s*", "", text.strip(), flags=re.S)
    return {"text": text.strip()}


if __name__ == "__main__":
    try:
        emit(done=True, value=run(json.load(sys.stdin)))
    except Problem as exc:
        emit(error=str(exc))
        sys.exit(1)
    except subprocess.TimeoutExpired:
        emit(error="The writer timed out. Try a shorter script or a different model.")
        sys.exit(1)
    except Exception:
        emit(error="Could not read the writer response. Check the model, endpoint and sign-in.")
        sys.exit(1)
