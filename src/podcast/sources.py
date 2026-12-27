"""Fetch small, public news excerpts. Never follow local routes or forward keys."""
import datetime
from html.parser import HTMLParser
import http.client
import ipaddress
import json
import re
import socket
import ssl
import sys
import urllib.parse as url
import xml.etree.ElementTree as ET

MAX_BYTES = 2_000_000


def emit(**value):
    print("GT:" + json.dumps(value), flush=True)


def valid(link):
    if not isinstance(link, str) or len(link.encode()) > 4096 or "\\" in link or any(c.isspace() or ord(c) < 32 for c in link):
        raise ValueError("Use a public HTTPS source, one URL per line.")
    parsed = url.urlsplit(link)
    if (parsed.scheme != "https" or parsed.username is not None or not parsed.hostname
            or parsed.port not in (None, 443) or parsed.hostname.endswith((".local", ".localhost"))):
        raise ValueError("Only public HTTPS sources without credentials or custom ports are supported.")
    return parsed


def address(host):
    try:
        results = socket.getaddrinfo(host, 443, type=socket.SOCK_STREAM)
    except OSError:
        raise ValueError("Unable to find the source server. Check the URL or your connection.") from None
    addresses = [ipaddress.ip_address(row[4][0]) for row in results]
    for addr in addresses:
        if (not addr.is_global or addr.is_multicast or addr.is_reserved or addr.is_loopback
                or addr.is_link_local or addr.is_unspecified or getattr(addr, "ipv4_mapped", None)
                or getattr(addr, "sixtofour", None) or getattr(addr, "teredo", None)
                or addr.version == 6 and addr in ipaddress.ip_network("64:ff9b::/96")):
            raise ValueError("This source points to a private or reserved network. Use a public article or feed.")
    if not addresses:
        raise ValueError("Source address unavailable.")
    return str(addresses[0])


class SourceConnection(http.client.HTTPSConnection):
    def connect(self):
        # Connect to the numeric address just checked. The original hostname
        # remains the TLS identity and Host header. Do not use system proxies.
        sock = socket.create_connection((address(self.host), 443), timeout=self.timeout)
        try:
            self.sock = self._context.wrap_socket(sock, server_hostname=self.host)
        except Exception:
            sock.close()
            raise


def fetch(link, headers=None, body=None):
    for _ in range(5):
        parsed = valid(link)
        connection = SourceConnection(parsed.hostname, 443, timeout=14, context=ssl.create_default_context())
        try:
            target = url.urlunsplit(("", "", parsed.path or "/", parsed.query, ""))
            target = url.quote(target, safe="/%?&=+#:;,~()!'*@$")
            connection.request("POST" if body else "GET", target, body=body, headers={
                "User-Agent": "Gen-Tracks/1 (podcast reader)", "Accept-Encoding": "identity",
                **(headers or {})})
            response = connection.getresponse()
            if not headers and response.status in (301, 302, 303, 307, 308):
                link = url.urljoin(link, response.getheader("Location", ""))
                continue
            if response.status in (401, 403):
                raise ValueError("The provider refused this request. Check your key or choose another source.")
            if response.status == 429:
                raise ValueError("The news service has reached its request limit. Try later or choose a different source.")
            if response.status != 200:
                raise ValueError(f"Could not read this source (HTTP {response.status}). Check the link or search terms.")
            if response.getheader("Content-Encoding", "identity").lower() != "identity":
                raise ValueError("This site requires compression. Try a feed or paste the article notes.")
            data = response.read(MAX_BYTES + 1)
            if len(data) > MAX_BYTES:
                raise ValueError("This page is too large. Choose an RSS feed or paste a shorter excerpt.")
            return link, data.decode(response.headers.get_content_charset() or "utf-8", errors="replace")
        finally:
            connection.close()
    raise ValueError("Too many redirects. Use the final article address.")


def clean(text, limit=1300):
    return " ".join(str(text or "").split())[:limit]


class Article(HTMLParser):
    def __init__(self):
        super().__init__()
        self.title, self.words, self.paragraphs, self.date = [], [], [], ""
        self.skip = self.paragraph = self.in_title = 0

    def handle_starttag(self, name, attrs):
        if name in ("script", "style", "nav", "header", "footer", "aside", "noscript", "svg", "form"):
            self.skip += 1
        if name == "title":
            self.in_title += 1
        if name == "p":
            self.paragraph += 1
        info = dict(attrs)
        if name == "meta" and info.get("property", info.get("name")) in ("article:published_time", "date"):
            self.date = info.get("content", "")

    def handle_endtag(self, name):
        if name in ("script", "style", "nav", "header", "footer", "aside", "noscript", "svg", "form"):
            self.skip = max(0, self.skip-1)
        if name == "title":
            self.in_title = 0
        if name == "p":
            self.paragraph = 0

    def handle_data(self, text):
        if self.skip or not text.strip():
            return
        if self.in_title:
            self.title.append(text)
        elif self.paragraph:
            self.paragraphs.append(text)
        else:
            self.words.append(text)

    def body(self):
        return clean(" ".join(self.paragraphs or self.words))


def article(text):
    reader = Article()
    reader.feed(text or "")
    reader.close()
    return reader


def source(title, link, date, summary):
    try:
        parsed = valid(link)
        # Discard malformed and local-looking links, including feed entries.
        if parsed.hostname in ("localhost", "localhost.") or ":" in parsed.hostname:
            return None
        try:
            ip = ipaddress.ip_address(parsed.hostname)
        except ValueError:
            ip = None
        if ip and not ip.is_global:
            return None
    except (ValueError, TypeError):
        return None
    title = clean(title, 255)
    summary = clean(summary)
    if not summary and not title or title == "[Removed]":
        return None
    return {"title": title or parsed.hostname, "url": link, "published": clean(date, 40), "summary": summary}


class Feed(ET.TreeBuilder):
    # Embedded articles can contain HTML inside CDATA. Reject actual XML
    # declarations before entity expansion without rejecting quoted HTML.
    def doctype(self, name, public_id, system_id):
        raise ValueError("This XML feed uses unsupported document declarations.")


def page(link, data):
    if re.search(r"<(?:rss|feed|rdf:rdf)\b", data[:4096], re.I):
        xml = ET.fromstring(data, parser=ET.XMLParser(target=Feed()))
        for entry in xml.iter():
            if entry.tag.rsplit("}", 1)[-1].lower() not in ("item", "entry"):
                continue
            fields = {}
            for node in entry:
                key = node.tag.rsplit("}", 1)[-1].lower()
                if key == "link" and node.get("rel", "alternate") != "alternate":
                    continue
                fields[key] = node.get("href") if key == "link" and node.get("href") else "".join(node.itertext())
            target = url.urljoin(link, fields.get("link", "").strip())
            desc = fields.get("description") or fields.get("summary") or fields.get("content") or fields.get("encoded")
            yield source(fields.get("title"), target, fields.get("pubdate") or fields.get("published")
                         or fields.get("updated"), article(desc).body())
    else:
        reader = article(data)
        body = reader.body()
        if not body:
            raise ValueError("This article has no readable text. Try an RSS feed or paste your notes.")
        yield source(" ".join(reader.title), link, reader.date, body)


def lookup(job):
    method = job["service"]
    entries = [s.strip() for s in job.get("links", "").splitlines() if s.strip()]
    if method == "links":
        if not 1 <= len(entries) <= 8:
            raise ValueError("Add one to eight HTTPS articles or RSS feeds, one per line.")
        for link in entries:
            valid(link)
        # Round-robin to preserve at least one result from each requested feed.
        groups = []
        for i, link in enumerate(entries):
            emit(stage="readingSources", progress=(i+1)*0.25/len(entries))
            group = []
            for item in page(*fetch(link)):
                if item:
                    group.append(item)
                    if len(group) >= 8:
                        break
            if not group:
                raise ValueError(f"Source {i+1} had no usable articles. Remove or replace it.")
            groups.append(group)
        return [g[i] for i in range(8) for g in groups if len(g) > i]
    if method not in ("newsapi", "tavily") or not job.get("key"):
        raise ValueError("Choose a news provider and add your key first.")
    query = job.get("query", "").strip()
    if not query or len(query) > (500 if method == "newsapi" else 400):
        raise ValueError("Enter shorter search terms in Sources.")
    domains = [d.strip().lower() for line in entries for d in line.split(",") if d.strip()]
    if len(domains) > 12 or not all(re.fullmatch(r"(?:[\w-]+\.)+[a-z]{2,63}", d, re.ASCII) for d in domains):
        raise ValueError("Use up to 12 domains such as example.org, without the URL scheme or paths.")
    emit(stage="readingSources", progress=0.1)
    if method == "newsapi":
        params = {"q": query, "sortBy": "publishedAt", "pageSize": 8}
        if domains:
            params["domains"] = ",".join(domains)
        link = "https://newsapi.org/v2/everything?" + url.urlencode(params)
        _, data = fetch(link, {"X-Api-Key": job["key"]})
        return [source(a.get("title"), a.get("url"), a.get("publishedAt"), a.get("description") or a.get("content"))
                for a in json.loads(data).get("articles", [])]
    params = {"query": query, "topic": "news", "max_results": 8, "search_depth": "basic"}
    if domains:
        params["include_domains"] = domains
    _, data = fetch("https://api.tavily.com/search", {"Authorization": "Bearer " + job["key"],
                    "Content-Type": "application/json"}, json.dumps(params).encode())
    return [source(a.get("title"), a.get("url"), a.get("published_date"), a.get("content"))
            for a in json.loads(data).get("results", [])]


def run(job):
    result = {}
    for row in lookup(job):
        if row and row["url"] not in result:
            result[row["url"]] = row
    return {"sources": list(result.values())[:8], "retrieved": datetime.datetime.now(datetime.timezone.utc).isoformat()}


if __name__ == "__main__":
    try:
        emit(done=True, value=run(json.load(sys.stdin)))
    except Exception as exc:
        # Libraries and services may echo headers or URLs on failure.
        msg = str(exc) if type(exc) is ValueError and str(exc).startswith(
            ("This ", "The ", "Enter ", "Could ", "Source ", "Add ", "Use ", "Unable ", "Too many ", "Only ", "Choose ")) else \
            "Could not read the source. Check the URL, connection and service access."
        emit(error=msg[:300])
        sys.exit(1)
