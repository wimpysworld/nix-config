"""GitHub, Telegram, state, and health alerts shared by the companions."""

import base64
import json
import os
import re
import socket
import time
import urllib.error
import urllib.request
from pathlib import Path

API = "https://api.github.com"
TELEGRAM_API = "https://api.telegram.org"
OWNERS = ("wimpysworld", "linuxmatters", "quickemu-project", "noughtylinux", "oval-tutu", "flexiondotorg")
# The accounts that the companions run as on Skrye and Zannah. The Moltis agents
# share them, so the merge companion checks what a release bump changes.
COMPANION_ACCOUNTS = ("sith-skrye", "sith-zannah")


class HttpError(Exception):
    def __init__(self, status, what):
        super().__init__(f"HTTP {status} for {what}")
        self.status = status


def read_secret(variable):
    return Path(os.environ[variable]).read_text(encoding="utf-8").strip()


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args):
        return None


# A redirect then surfaces as an HTTPError, so the token never follows it.
OPENER = urllib.request.build_opener(NoRedirect)


class GitHub:
    def __init__(self, token, agent):
        self.token = token
        self.agent = agent

    def request(self, method, path, body=None, accept=(200, 201, 204)):
        url = path if path.startswith("https://") else API + path
        data = None if body is None else json.dumps(body).encode("utf-8")
        request = urllib.request.Request(url, data=data, method=method)
        request.add_header("Authorization", f"Bearer {self.token}")
        request.add_header("Accept", "application/vnd.github+json")
        request.add_header("X-GitHub-Api-Version", "2022-11-28")
        request.add_header("User-Agent", self.agent)
        if data is not None:
            request.add_header("Content-Type", "application/json")
        try:
            with OPENER.open(request, timeout=30) as response:
                status, raw = response.status, response.read()
        except urllib.error.HTTPError as error:
            status, raw = error.code, error.read()
        if status not in accept:
            raise HttpError(status, f"{method} {path.split('?')[0]}")
        return status, json.loads(raw) if raw.strip() else None

    def get(self, path):
        return self.request("GET", path)[1]

    def graphql(self, query, variables):
        _, data = self.request("POST", "/graphql", {"query": query, "variables": variables})
        if data.get("errors"):
            raise RuntimeError("GraphQL errors: " + "; ".join(e.get("message", "") for e in data["errors"]))
        return data["data"]

    def pages(self, path, key=None):
        items, page = [], 1
        while True:
            separator = "&" if "?" in path else "?"
            data = self.get(f"{path}{separator}per_page=100&page={page}")
            batch = data[key] if key else data
            items.extend(batch)
            if len(batch) < 100:
                return items
            page += 1


def send(text):
    """Send one Telegram line, with one retry, and return whether it arrived.

    A failure never stops the run.
    """
    for attempt in (1, 2):
        try:
            bot = read_secret("COMPANION_TELEGRAM_BOT_TOKEN_FILE")
            raw_ids = read_secret("COMPANION_TELEGRAM_CHAT_ID_FILE")
            chat_id = next(part for part in re.split(r"[\s,]+", raw_ids) if part)
            body = {"chat_id": chat_id, "text": text, "link_preview_options": {"is_disabled": True}}
            request = urllib.request.Request(
                f"{TELEGRAM_API}/bot{bot}/sendMessage",
                data=json.dumps(body, ensure_ascii=False).encode("utf-8"),
                headers={"Content-Type": "application/json"},
                method="POST",
            )
            with OPENER.open(request, timeout=20):
                return True
        except Exception as error:  # noqa: BLE001 - never stop the run.
            status = getattr(error, "code", "")
            print(f"telegram: send attempt {attempt} failed: {type(error).__name__} {status}".rstrip(), flush=True)
            if attempt == 1:
                time.sleep(1)
    return False


def file_text(gh, repo, path, ref):
    """Return the text of `path` at `ref`, or None when it does not exist."""
    status, meta = gh.request("GET", f"/repos/{repo}/contents/{path}?ref={ref}", accept=(200, 404))
    if status == 404 or not isinstance(meta, dict):
        return None
    # The contents API leaves `content` empty above 1 MB, and a lock file can be larger.
    content = meta.get("content") if meta.get("encoding") == "base64" else None
    if not content:
        content = gh.get(f"/repos/{repo}/git/blobs/{meta['sha']}")["content"]
    return base64.b64decode(content).decode("utf-8")


def with_version(data, version, lock):
    """Return a copy of a parsed package file with its own version set, as `npm version` sets it, or None."""
    data = json.loads(json.dumps(data))
    if not isinstance(data, dict) or not isinstance(data.get("version"), str):
        return None
    data["version"] = version
    packages = data.get("packages")
    root = packages.get("") if lock and isinstance(packages, dict) else None
    if isinstance(root, dict) and "version" in root:
        root["version"] = version
    return data


def github(name):
    return GitHub(read_secret("COMPANION_GITHUB_TOKEN_FILE"), name)


def state_dir(name):
    base = os.environ.get("XDG_STATE_HOME") or str(Path.home() / ".local/state")
    return Path(base) / name


class Notified:
    """Keys that already sent a ⚠️ line, so a held item reports once."""

    def __init__(self, name):
        self.path = state_dir(name) / "notified.json"
        try:
            self.keys = set(json.loads(self.path.read_text(encoding="utf-8")))
        except (OSError, ValueError):
            self.keys = set()

    def once(self, key, text):
        # A line that never arrived is sent again next run.
        if key in self.keys or not send(text):
            return
        self.keys.add(key)
        self.path.parent.mkdir(parents=True, exist_ok=True)
        temp = self.path.with_suffix(".tmp")
        temp.write_text(json.dumps(sorted(self.keys)), encoding="utf-8")
        temp.replace(self.path)


def health_transition(was_failing, error, name, host):
    """Return the Telegram line for this run's outcome, or None, and whether runs now fail.

    One failure streak sends one alert, and the first success after it sends one
    recovery line. The message carries the exception type and text only, never a
    traceback.
    """
    if error is not None:
        message = None if was_failing else f"🚨 {name} on {host}: {type(error).__name__}: {error}"
        return message, True
    return (f"✅ {name} on {host}: recovered" if was_failing else None), False


def run_with_health(name, run):
    """Run once, alert on the first failure of a streak and on recovery, and return the exit code."""
    marker = state_dir(name) / "failing"
    error = None
    try:
        run()
    except Exception as caught:  # noqa: BLE001 - report the failure, then exit non-zero.
        error = caught
        print(f"run failed: {type(error).__name__}: {error}", flush=True)
    message, failing = health_transition(marker.exists(), error, name, socket.gethostname())
    # The streak advances only when the line arrived, so a lost alert is sent again next run.
    if message is None or send(message):
        if failing:
            marker.parent.mkdir(parents=True, exist_ok=True)
            marker.touch()
        else:
            marker.unlink(missing_ok=True)
    return 1 if error else 0
