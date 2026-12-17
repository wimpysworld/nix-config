"""GitHub, Telegram, state, and health alerts shared by the companions."""

import base64
import http.client
import json
import os
import re
import socket
import subprocess
import tempfile
import time
import urllib.error
import urllib.request
from pathlib import Path

API = "https://api.github.com"
TELEGRAM_API = "https://api.telegram.org"
OWNERS = ("wimpysworld", "linuxmatters", "quickemu-project", "noughtylinux", "oval-tutu", "flexiondotorg")
# The accounts that the companions run as on Skrye, Zannah, and Traya. The Moltis agents
# share them, so the merge companion checks what a release bump changes.
COMPANION_ACCOUNTS = ("sith-skrye", "sith-traya", "sith-zannah")
# Friends, long-term maintainers, and their agents, in lower case. The tombstone companion never acts on
# their items. They get no other privilege.
FRIENDS = ("lj3954", "lukewh", "popey", "minnielove2026", "marxjohnson", "stuartlangridge")
MODEL = "qwen4-35b-a3b"
CONNECT_TIMEOUT = 3
# Covers a model load and the preamble prefill. A longer wait means a busy session.
FIRST_EVENT_TIMEOUT = 30
# The most silence allowed between two events of a stream.
IDLE_TIMEOUT = 60
# Qwen's recommended samplers. No max_tokens: the 393,216 token context holds the
# 262,144 token reasoning budget plus a 131,072 token answer.
THINKING = {
    "temperature": 1.0,
    "top_p": 0.95,
    "top_k": 20,
    "min_p": 0.0,
    "presence_penalty": 0.0,
    "repeat_penalty": 1.0,
    "reasoning_budget_tokens": 262144,
}
NON_THINKING = {
    "temperature": 0.7,
    "top_p": 0.8,
    "top_k": 20,
    "min_p": 0.0,
    "presence_penalty": 1.5,
    "repeat_penalty": 1.0,
}
# Below the 10 minutes between two hosts' runs.
CODEX_TIMEOUT = 540
# An allowlist, so no token or secret path from the companion's environment reaches Codex.
CODEX_ENV = ("HOME", "PATH", "USER", "LOGNAME", "LANG", "TMPDIR", "SSL_CERT_FILE")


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

    def pages(self, path, key=None, size=100):
        """Return every item, with `size` set to the endpoint's largest page."""
        items, page = [], 1
        while True:
            separator = "&" if "?" in path else "?"
            data = self.get(f"{path}{separator}per_page={size}&page={page}")
            batch = data[key] if key else data
            items.extend(batch)
            if len(batch) < size:
                return items
            page += 1


def infer(instructions, data, schema, effort="low"):
    """Return the local model's JSON answer as Python data, or None.

    `data` is the contributor text, and the preamble tells the model to treat it
    as data. `effort` is off, low, high, or xhigh. Each endpoint in
    COMPANION_MODEL_ENDPOINTS gets one attempt, in order. An endpoint that answers
    with invalid JSON ends the call, because every endpoint serves the same model.
    """
    system = read_secret("COMPANION_MODEL_PREAMBLE_FILE") + "\n\n" + instructions
    body = json.dumps(
        {
            "model": MODEL,
            "messages": [{"role": "system", "content": system}, {"role": "user", "content": data}],
            "stream": True,
            "return_progress": True,
            "reasoning_effort": effort,
            "response_format": {"type": "json_schema", "json_schema": {"name": "answer", "strict": True, "schema": schema}},
            **(NON_THINKING if effort == "off" else THINKING),
        }
    )
    for endpoint in os.environ["COMPANION_MODEL_ENDPOINTS"].split(","):
        connection = http.client.HTTPConnection(endpoint, timeout=CONNECT_TIMEOUT)
        content = []
        try:
            connection.connect()
            # getresponse() drops connection.sock when the server closes after the stream.
            sock = connection.sock
            sock.settimeout(FIRST_EVENT_TIMEOUT)
            connection.request("POST", "/v1/chat/completions", body, {"Content-Type": "application/json"})
            response = connection.getresponse()
            if response.status != 200:
                raise HttpError(response.status, endpoint)
            # Each data event, including reasoning and progress, resets the idle timeout.
            # A keepalive comment does not, so a queued request still fails over.
            for line in response:
                if not line.startswith(b"data: "):
                    continue
                sock.settimeout(IDLE_TIMEOUT)
                payload = line[6:].strip()
                if payload == b"[DONE]":
                    break
                event = json.loads(payload)
                if "error" in event:
                    raise ConnectionError("error event")
                delta = (event.get("choices") or [{}])[0].get("delta") or {}
                content.append(delta.get("content") or "")
            else:
                raise ConnectionError("stream ended without [DONE]")
        except (OSError, ValueError, http.client.HTTPException, HttpError) as error:
            print(f"model: {endpoint} failed: {type(error).__name__} {getattr(error, 'status', '')}".rstrip(), flush=True)
            continue
        finally:
            connection.close()
        try:
            return json.loads("".join(content))
        except ValueError:
            return None
    return None


def codex(prompt, checkout, schema):
    """Return Codex's JSON answer about `checkout` as Python data, or None.

    The session gets an allowlisted environment with no token, no user configuration, no
    MCP server, no web search and no project instructions. Its commands can read only the
    checkout, the Nix store, system paths and the Codex binary, so the token files stay out
    of reach, and they cannot write or use the network.
    """
    env = {key: os.environ[key] for key in CODEX_ENV if key in os.environ}
    readable = (":minimal", "/nix/store", os.environ["COMPANION_CODEX_BIN_DIR"], os.path.realpath(checkout))
    profile = "permissions.verdict={filesystem={" + ",".join(f'{json.dumps(p)}="read"' for p in readable) + "},network={enabled=false}}"
    with tempfile.TemporaryDirectory() as temp:
        schema_file, output = Path(temp) / "schema.json", Path(temp) / "answer.json"
        schema_file.write_text(json.dumps(schema), encoding="utf-8")
        args = [
            *(os.environ["COMPANION_CODEX"], "exec", "--ignore-user-config", "--ignore-rules", "--ephemeral"),
            *("-c", 'default_permissions="verdict"', "-c", profile),
            *("-c", "features.apps=false", "-c", "project_doc_max_bytes=0", "-c", 'web_search="disabled"'),
            *("-C", checkout, "--output-schema", str(schema_file), "-o", str(output), "-"),
        ]
        try:
            subprocess.run(args, input=prompt, env=env, capture_output=True, text=True, check=True, timeout=CODEX_TIMEOUT)
            return json.loads(output.read_text(encoding="utf-8"))
        except (OSError, ValueError, subprocess.SubprocessError) as error:
            print(f"codex: failed: {type(error).__name__}", flush=True)
            return None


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


def command(args, cwd, env):
    """Run a command without a terminal and return its output; print the end of a failure's output."""
    try:
        return subprocess.run(
            args, cwd=cwd, env=env, stdin=subprocess.DEVNULL, capture_output=True, text=True, check=True
        ).stdout.strip()
    except subprocess.CalledProcessError as error:
        print((error.stdout + error.stderr)[-2000:], flush=True)
        raise


def isolated(extra=None):
    """Return an environment without the companion's secrets or the user's Git configuration."""
    env = {key: value for key, value in os.environ.items() if not key.startswith(("COMPANION_", "GIT_"))}
    env.update(GIT_CONFIG_GLOBAL="/dev/null", GIT_CONFIG_NOSYSTEM="1", GIT_TERMINAL_PROMPT="0")
    env.update(extra or {})
    return env


def git(cwd, *args, token=None):
    """Run git, authenticated by `token` through the environment so that the token never reaches a file or argv."""
    extra = {}
    if token:
        basic = base64.b64encode(f"x-access-token:{token}".encode()).decode()
        extra = {
            "GIT_CONFIG_COUNT": "1",
            "GIT_CONFIG_KEY_0": "http.https://github.com/.extraheader",
            "GIT_CONFIG_VALUE_0": f"AUTHORIZATION: basic {basic}",
        }
    return command(["git", *args], cwd, isolated(extra))


def checkout(token, repo, branch, oid, dest):
    """Clone `repo` into `dest` with `branch` at `oid`, so a recipe sees the commit whose CI was checked."""
    git(None, "clone", "--quiet", "--filter=blob:none", "--branch", branch, f"https://github.com/{repo}.git", dest, token=token)
    git(dest, "checkout", "--quiet", "-B", branch, oid)


def pr_checkout(token, repo, number, oid, dest):
    """Clone `repo` into `dest` with pull request `number` checked out at `oid`.

    The clone holds every blob, because a reader in a sandbox has no network to fetch one.
    """
    git(None, "clone", "--quiet", f"https://github.com/{repo}.git", dest, token=token)
    git(dest, "fetch", "--quiet", "origin", f"pull/{number}/head", token=token)
    git(dest, "checkout", "--quiet", "--detach", oid)


def identity(gh):
    """Return the Git author and committer variables for the companion account."""
    user = gh.get("/user")
    name, email = user["login"], f"{user['id']}+{user['login']}@users.noreply.github.com"
    return {"GIT_AUTHOR_NAME": name, "GIT_AUTHOR_EMAIL": email, "GIT_COMMITTER_NAME": name, "GIT_COMMITTER_EMAIL": email}


def release_recipe(dest, version, author):
    """Run the project's `just release <version>` in `dest`, and return False when it has no such recipe.

    Every project names its release recipe the same and bumps and tags in its
    own way, so the companions never edit a manifest themselves. The recipe gets
    no token, so it can only change the clone.
    """
    env = isolated(author)
    try:
        recipes = command(["just", "--summary"], dest, env).split()
    except subprocess.CalledProcessError:
        return False
    if "release" not in recipes:
        return False
    args = ["just", "release", version]
    if (Path(dest) / "flake.nix").exists():
        args = ["nix", "--extra-experimental-features", "nix-command flakes", "develop", "--no-write-lock-file", "--command", *args]
    command(args, dest, env)
    return True


def github(name):
    return GitHub(read_secret("COMPANION_GITHUB_TOKEN_FILE"), name)


def state_dir(name):
    base = os.environ.get("XDG_STATE_HOME") or str(Path.home() / ".local/state")
    return Path(base) / name


class Notified:
    """Keys that already sent a ✋🏻 line, so a held item reports once."""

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
        self.save()

    def forget(self, prefix):
        """Drop the keys that start with prefix."""
        kept = {key for key in self.keys if not key.startswith(prefix)}
        if kept != self.keys:
            self.keys = kept
            self.save()

    def save(self):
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
        message = None if was_failing else f"👇🏻 {name} on {host}: {type(error).__name__}: {error}"
        return message, True
    return (f"👆🏻 {name} on {host}: recovered" if was_failing else None), False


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
