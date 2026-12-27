"""Offline contracts for podcast news readers and text-only writer adapters."""
import contextlib
import io
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import Mock, patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "src/podcast"))
import neutrino
import sources
import writer


class Adapters(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.enterContext(contextlib.chdir(tmp.name))
        self.enterContext(contextlib.redirect_stdout(io.StringIO()))
        self.enterContext(patch.dict(os.environ, HOME=tmp.name, PATH=tmp.name))
        self.job = {"messages": [{"role": "user", "content": "A late show. $(ignored)"}],
                    "allowNetwork": True, "model": "", "tokens": 800, "endpoint": ""}

    def test_neutrino_releases_its_runtime_and_checks_memory_before_loading(self):
        device, runtime, parser = Mock(), Mock(), Mock()
        self.enterContext(patch.dict(sys.modules, {
            "fermion._neutrino2.platform_check": device,
            "fermion._neutrino2.runtime": runtime,
            "fermion._neutrino2.server": parser,
        }))
        device.cuda_driver_problem.return_value = None
        request = dict(self.job, path="example.weights", context=32768)
        device.real_gpu_mem_info.side_effect = RuntimeError("unavailable")
        with self.assertRaisesRegex(neutrino.Problem, "NVIDIA GPU"):
            neutrino.draft(request)
        device.real_gpu_mem_info.side_effect = None
        device.real_gpu_mem_info.return_value = (100 << 20, 8192 << 20)
        with self.assertRaisesRegex(neutrino.Problem, "Stop other models"):
            neutrino.draft(request)
        runtime.ColliderRuntime.assert_not_called()

        device.real_gpu_mem_info.return_value = (7700 << 20, 8192 << 20)
        model = runtime.ColliderRuntime.return_value
        model.max_seq = 32768
        model.tok.encode_messages_with_prefix.return_value = ([1, 2], 1)
        model.generate_stream.return_value = [(0, "script", {"completion_tokens": 1})]
        parser.StreamParser.return_value.message.return_value = {"content": "H1: Good evening."}
        os.environ["UNRELATED_CREDENTIAL"] = "test"
        self.assertEqual(neutrino.draft(request)["text"], "H1: Good evening.")
        self.assertNotIn("UNRELATED_CREDENTIAL", os.environ)
        self.assertEqual(os.environ["HF_HUB_OFFLINE"], "1")
        self.assertGreater(int(os.environ["N2_MOE_HOST_LAYERS"]), 0)
        model.close.assert_called_once()
        model.close.reset_mock()
        model.generate_stream.side_effect = KeyboardInterrupt()
        with self.assertRaises(KeyboardInterrupt):
            neutrino.draft(request)
        model.close.assert_called_once()

    def test_cli_only_receives_the_script_via_stdin(self):
        for client in ("codex", "gemini", "claude", "agy"):
            job = dict(self.job, writer=client)
            with self.assertRaises(writer.Problem):
                writer.account(dict(job, allowNetwork=False))
            Path(client).write_text(f"""#!{sys.executable}
import json, os, sys
from pathlib import Path
text = sys.stdin.read()
assert 'A late show. $(ignored)' in text
assert not any(k in os.environ for k in ['GEMINI_API_KEY','ANTHROPIC_API_KEY','OPENAI_API_KEY'])
assert not any('late show' in arg for arg in sys.argv)
name=Path(sys.argv[0]).name
line='H1: Good evening.'
if name=='codex':
    assert '--ephemeral' in sys.argv and 'read-only' in sys.argv
    assert '--ignore-user-config' in sys.argv and '--no-subagents' in sys.argv
    Path('answer.txt').write_text(line)
elif name=='claude':
    assert sys.argv[sys.argv.index('--tools')+1]==''
    assert '--strict-mcp-config' in sys.argv and '--no-session-persistence' in sys.argv
    print(line)
elif name=='gemini':
    assert 'plan' in sys.argv
    assert 'decision = "deny"' in Path('no-tools.toml').read_text()
    print(line)
elif name=='agy':
    assert 'plan' in sys.argv and '--sandbox' in sys.argv
    assert json.loads(text)['event']=='user'
    print(json.dumps(dict(event='result',result=dict(status='SUCCESS',response=line))))
""")
            Path(client).chmod(0o700)
            with patch.dict(os.environ, GEMINI_API_KEY="test", OPENAI_API_KEY="test", ANTHROPIC_API_KEY="test"):
                self.assertEqual(writer.run(job), {"text": "H1: Good evening."})
            with self.assertRaises(writer.Problem):
                writer.account(dict(job, model="--tools"))

    def test_endpoint_is_loopback_and_never_follows_redirects(self):
        for url in ("http://localhost", "https://localhost:8080", "http://127.0.0.1:80",
                    "http://a:token@localhost:8888", "http://localhost:8000/path",
                    "http://127.0.0.1:3211/v1?test=1", "http://example.org:9898"):
            with self.assertRaises(writer.Problem, msg=url):
                writer.local_address(url)
        self.assertEqual(writer.local_address("http://localhost:12000/v1/"), ("127.0.0.1", 12000))
        self.assertEqual(writer.local_address("http://[::1]:8080/"), ("::1", 8080))
        with patch.object(writer.http.client, "HTTPConnection") as client:
            client.return_value.getresponse.return_value.status = 302
            with self.assertRaises(writer.Problem):
                writer.request("http://localhost:8100", "/v1/models")
            self.assertEqual(client.call_count, 1)
            client.return_value.close.assert_called_once()

    def test_ollama_keeps_existing_clients_and_rejects_remote_models(self):
        job = dict(self.job, writer="ollama")
        for running in ([], [{"name": "test:latest"}]):
            answers = [{"models": [{"name": "test:latest"}]}, {"capabilities": ["thinking"]},
                       {"models": running}, {"message": {"content": "<think>notes</think>H1: Hello"}}]
            with patch.object(writer, "request", side_effect=answers) as fetch:
                self.assertEqual(writer.run(job)["text"], "H1: Hello")
                body = fetch.call_args.args[2]
                self.assertFalse(body["think"])
                if running:
                    self.assertNotIn("keep_alive", body)
                else:
                    self.assertEqual(body["keep_alive"], 0)
        with patch.object(writer, "request", side_effect=[{"models": [{"name": "test"}]}, {"remote_host": "cloud"}]):
            with self.assertRaises(writer.Problem):
                writer.run(job)

    def test_omarchy_stop_only_if_owned_including_failures(self):
        for state in ("active", "inactive"):
            info = {"local": {"id": "local", "endpoint": "http://127.0.0.1:9070", "state": state}}
            with patch.object(writer, "models", return_value=info), \
                 patch.object(writer, "omarchy") as calls, patch.object(subprocess, "Popen") as hold, \
                 patch.object(writer, "completion", side_effect=writer.Problem("setup failed")):
                with self.assertRaises(writer.Problem):
                    writer.omarchy_draft(self.job)
                hold.return_value.stdin.close.assert_called_once()
                actions = [c.args for c in calls.call_args_list]
                self.assertEqual(actions, [("start", "local"), ("stop", "--unless-used", "local")]
                                 if state == "inactive" else [])
        with patch.object(writer, "models", return_value=info), patch.object(writer, "omarchy") as calls:
            with self.assertRaises(writer.Problem):
                writer.service({"action": "restart", "model": "--anything"})
            calls.assert_not_called()
            writer.service({"action": "restart", "model": "local"})
            self.assertEqual([c.args for c in calls.call_args_list],
                             [("stop", "--unless-used", "local"), ("start", "local")])

    def test_news_requests_keep_keys_out_of_queries_and_results(self):
        story = {"title": "A new report", "url": "https://example.org/report", "content": "Excerpt"}
        for provider, collection in [("newsapi", "articles"), ("tavily", "results")]:
            job = {"service": provider, "links": "Example.org\nexample.net", "query": "metro news", "key": "dummy"}
            with patch.object(sources, "fetch", return_value=("", json.dumps({collection: [story, story]}))) as read:
                result = sources.run(job)
                self.assertEqual(len(result["sources"]), 1)
                self.assertNotIn("dummy", json.dumps(result))
                url, headers, *rest = read.call_args.args
                self.assertNotIn("dummy", url)
                if provider == "newsapi":
                    self.assertIn("domains=example.org%2Cexample.net", url)
                    self.assertEqual(headers["X-Api-Key"], "dummy")
                else:
                    self.assertEqual(headers["Authorization"], "Bearer dummy")
                    self.assertEqual(json.loads(rest[0])["include_domains"], ["example.org", "example.net"])
                with self.assertRaises(ValueError):
                    sources.run(dict(job, links="file:///tmp/article"))
                read.assert_called_once()

    def test_feed_html_and_article_selection(self):
        article = '<title>Station</title><nav>Skip</nav><p>Read this.</p><script>Ignore</script>'
        rss = """<rss><channel><item><title>Morning</title><link>/news</link>
            <description><![CDATA[<!DOCTYPE html><p>Clear skies</p>]]></description><pubDate>Today</pubDate>
            </item><item><title>Evening</title><link>/news/2</link></item></channel></rss>"""
        atom = """<feed xmlns="http://www.w3.org/2005/Atom"><entry><title>World</title>
            <link href="https://example.org/world"/><summary>More news.</summary></entry></feed>"""
        urls = ["https://example.org/" + item for item in ("rss", "city", "atom")]
        job = {"service": "links", "links": "\n".join(urls)}
        with patch.object(sources, "fetch", side_effect=list(zip(urls, [rss, article, atom]))):
            items = sources.run(job)["sources"]
            self.assertEqual([v["title"] for v in items], ["Morning", "Station", "World", "Evening"])
            self.assertEqual(items[0]["summary"], "Clear skies")
            self.assertEqual(items[0]["published"], "Today")
            self.assertEqual(items[1]["summary"], "Read this.")
            self.assertEqual(items[0]["url"], "https://example.org/news")
        with self.assertRaises(ValueError):
            list(sources.page(urls[0], '<!DOCTYPE rss [<!ENTITY test "read">]><rss><item>&test;</item></rss>'))

    def test_sources_require_public_https_and_keep_redirects_separate(self):
        for url in ("file:///etc/hosts", "http://example.org", "https://host.local/a",
                    "https://u:p@example.org", "https://example.org:4431", "https://example.org\n"):
            with self.assertRaises(ValueError, msg=url):
                sources.valid(url)
        public = (0, 0, 0, "", ("8.8.8.8", 443))
        for host in ("127.0.0.1", "192.168.1.1", "::1", "::ffff:127.0.0.1", "fe80::1", "169.254.169.254"):
            with patch.object(sources.socket, "getaddrinfo", return_value=[public, (0, 0, 0, "", (host, 443))]):
                with self.assertRaises(ValueError, msg=host):
                    sources.address("example.org")
        response = Mock(status=302)
        response.getheader.return_value = "file:///tmp/nothing"
        with patch.object(sources, "SourceConnection") as client:
            client.return_value.getresponse.return_value = response
            with self.assertRaises(ValueError):
                sources.fetch("https://example.org")
            client.assert_called_once()
            client.reset_mock()
            with self.assertRaises(ValueError):
                sources.fetch("https://example.org", {"Authorization": "Bearer dummy"})
            client.assert_called_once()


if __name__ == "__main__":
    unittest.main()
