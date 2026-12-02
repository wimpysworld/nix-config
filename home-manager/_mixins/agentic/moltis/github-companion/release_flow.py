"""Security release flow: release tag validation, the operator version override, the version bump pull request, the Nix hash pull request, and the Done gate."""

from __future__ import annotations

import base64
import binascii
import json
import re
import subprocess
import sys

GH_BOT_MERGE_BIN = "gh-bot-merge"
NIX_HASH_PR_AUTHORS = ("app/github-actions", "github-actions[bot]")

_RELEASE_TAG_RE = re.compile(r"(v?)([0-9]+)\.([0-9]+)\.([0-9]+)")
_RELEASE_VERSION_LINE_RE = re.compile(r"^[ \t]*release-version:[ \t]*(.*?)[ \t\r]*$", re.MULTILINE)
_NIX_HASH_PATH_RE = re.compile(r"nix/[^/]+\.nix")


def is_release_tag(tag: str) -> bool:
    return bool(_RELEASE_TAG_RE.fullmatch(tag or ""))


def find_nix_hash_pr(gh_client, repo: str, tag: str) -> dict | None:
    """Return the newest `ci/nix-hash-<tag>` pull request that `github-actions` opened in `repo` itself, in any state, or None."""
    branch = f"ci/nix-hash-{tag}"
    owner = repo.split("/", 1)[0]
    for pr in gh_client.fetch_json_items(f"repos/{repo}/pulls?state=all&head={owner}:{branch}&per_page=100", paginate=True):
        head = pr.get("head") if isinstance(pr.get("head"), dict) else {}
        base = pr.get("base") if isinstance(pr.get("base"), dict) else {}
        head_repo = str((head.get("repo") or {}).get("full_name") or "").lower()
        base_repo = str((base.get("repo") or {}).get("full_name") or "").lower()
        author = str((pr.get("user") or {}).get("login") or "")
        number = pr.get("number")
        if (
            head.get("ref") == branch
            and author in NIX_HASH_PR_AUTHORS
            and head_repo == base_repo == repo.lower()
            and isinstance(number, int)
            and number > 0
        ):
            return {
                "number": number,
                "url": f"https://github.com/{repo}/pull/{number}",
                "merged": bool(pr.get("merged_at")),
                "closed": pr.get("state") == "closed",
                "head_sha": str(head.get("sha") or ""),
                "base_sha": str(base.get("sha") or ""),
            }
    return None


def advance_nix_hash_pr(gh_client, repo: str, tag: str) -> dict | None:
    """Merge the Nix hash pull request with `gh-bot-merge`. A failed or timed-out merge leaves `merged` false for a retry next cycle.

    Set `hold` to a reason when the pull request was closed without a merge, or changes more than Nix hashes.
    """
    pr = find_nix_hash_pr(gh_client, repo, tag)
    if pr is None or pr["merged"]:
        return pr
    if pr["closed"]:
        return {**pr, "hold": f"Nix hash pull request {pr['url']} was closed without a merge."}
    # The merge skips CI, so accept only `nix/*.nix` changes from `github-actions[bot]` commits, and merge only the checked head.
    head_sha, base_sha = pr["head_sha"], pr["base_sha"]
    compare = gh_client.fetch_json_object(f"repos/{repo}/compare/{base_sha}...{head_sha}")
    files = compare.get("files") or []
    commits = compare.get("commits") or []
    # A compare response lists at most 300 files, and a commit list shorter than `total_commits` is truncated.
    if len(files) >= 300 or compare.get("total_commits") != len(commits):
        return {**pr, "hold": f"Nix hash pull request {pr['url']} is too large to check in one compare response."}
    paths = [
        str(f.get(key) or "")
        for f in files
        for key in ("filename", "previous_filename")
        if key == "filename" or f.get(key)
    ]
    if not all(_NIX_HASH_PATH_RE.fullmatch(path) for path in paths):
        return {**pr, "hold": f"Nix hash pull request {pr['url']} changes files outside `nix/*.nix`."}
    if not all(str((c.get("author") or {}).get("login") or "") == "github-actions[bot]" for c in commits):
        return {**pr, "hold": f"Nix hash pull request {pr['url']} has commits not authored by `github-actions[bot]`."}
    return {**pr, "merged": _bot_merge(gh_client, pr["url"], "nix-hash-pr", head_sha)}


def _bot_merge(gh_client, pr_url: str, label: str, head_sha: str | None = None) -> bool:
    """Run `gh-bot-merge` as a dry run, then for real, pinned to `head_sha` when set. A non-zero exit or a timeout means "not yet", not an error."""
    pin = ["--match-head-commit", head_sha] if head_sha is not None else []
    for args in (["--dry-run", *pin, pr_url], [*pin, pr_url]):
        try:
            proc = gh_client.runner([GH_BOT_MERGE_BIN, *args], capture_output=True, text=True, timeout=gh_client.timeout, check=False)
        except subprocess.TimeoutExpired as exc:
            sys.stderr.write(f"moltis-github-companion {label} warning ({pr_url}): {exc}\n")
            return False
        if proc.returncode != 0:
            sys.stderr.write(
                f"moltis-github-companion {label} ({pr_url}): gh-bot-merge exited {proc.returncode}: "
                f"{(proc.stderr or proc.stdout or '').strip()}\n"
            )
            return False
    return True


def parse_release_version_override(verified_comments, latest_tag: str) -> str | None:
    """Return the tag from the newest `release-version: X.Y.Z` line in verified operator comments, or None without one.

    Accept only the next patch or the next minor of `latest_tag`, and apply its prefix. A `v` is accepted only
    when `latest_tag` has one. Raise ValueError for any other value, so the caller holds the release.
    """
    match = _RELEASE_TAG_RE.fullmatch(latest_tag or "")
    if match is None:
        return None
    prefix = match.group(1)
    major, minor, patch = (int(part) for part in match.groups()[1:])
    allowed = {f"{major}.{minor}.{patch + 1}", f"{major}.{minor + 1}.0"}
    for comment in reversed(list(verified_comments or ())):
        values = _RELEASE_VERSION_LINE_RE.findall(str((comment or {}).get("body") or ""))
        if values:
            value = values[-1]
            version = value.removeprefix(prefix) if prefix else value
            if version not in allowed:
                raise ValueError(
                    f"`release-version: {value}` is not the next patch or next minor of `{latest_tag}`."
                )
            return f"{prefix}{version}"
    return None


def package_json_version(gh_client, repo: str, ref: str) -> str | None:
    """Return the `version` in `package.json` at `ref`, or None when the file or the field is absent."""
    proc = gh_client.invoke([f"repos/{repo}/contents/package.json?ref={ref}"])
    if proc.returncode != 0:
        if "404" in (proc.stderr or proc.stdout or ""):
            return None
        raise RuntimeError(f"gh-api-safe {repo} package.json exited {proc.returncode}: {(proc.stderr or proc.stdout or '').strip()}")
    payload = json.loads(proc.stdout or "null")
    if not isinstance(payload, dict) or not isinstance(payload.get("content"), str):
        return None
    try:
        manifest = json.loads(base64.b64decode(payload["content"]).decode("utf-8"))
    except (binascii.Error, UnicodeDecodeError, ValueError) as exc:
        raise RuntimeError(f"{repo} package.json at {ref} is unreadable: {exc}") from exc
    version = manifest.get("version") if isinstance(manifest, dict) else None
    return version if isinstance(version, str) else None


def ensure_version_bump_pr(gh_client, repo: str, tag: str, head_oid: str, *, author: str, reviewer: str) -> dict:
    """Hold the tag until `package.json` at `head_oid` carries the release version.

    States: `ready` (tag now), `missing` (no bump pull request is open), `open` (waiting for review or CI),
    and `merged` (wait for the merge commit to become the default-branch head).
    """
    version = tag.removeprefix("v")
    current = package_json_version(gh_client, repo, head_oid)
    if current is None or current == version:
        return {"state": "ready", "version": version}
    branch = f"release/{version}"
    pr = None
    for item in gh_client.fetch_json_items(f"repos/{repo}/pulls?state=open&per_page=100", paginate=True):
        head = item.get("head") if isinstance(item.get("head"), dict) else {}
        head_repo = str((head.get("repo") or {}).get("full_name") or "").lower()
        number = item.get("number")
        if (
            head.get("ref") == branch
            and str((item.get("user") or {}).get("login") or "") == author
            and head_repo == repo.lower()
            and isinstance(number, int)
            and number > 0
        ):
            pr = item
            break
    if pr is None:
        return {"state": "missing", "version": version, "branch": branch}
    number = pr["number"]
    url = f"https://github.com/{repo}/pull/{number}"
    if _bot_merge(gh_client, url, "version-bump-pr"):
        return {"state": "merged", "version": version, "branch": branch, "number": number, "url": url}
    requested = {str((r or {}).get("login") or "") for r in (pr.get("requested_reviewers") or ())}
    reviewed = {
        str((r.get("user") or {}).get("login") or "")
        for r in gh_client.fetch_json_items(f"repos/{repo}/pulls/{number}/reviews?per_page=100", paginate=True)
    }
    if reviewer not in requested | reviewed:
        gh_client.add_pull_request_reviewer(repo, number, reviewer)
    return {"state": "open", "version": version, "branch": branch, "number": number, "url": url}


def release_done(progress: dict, nix_hash_pr: dict | None) -> bool:
    return (
        bool(progress.get("release_published"))
        and not progress.get("any_in_progress")
        and not progress.get("any_failed")
        and (nix_hash_pr is None or bool(nix_hash_pr.get("merged")))
    )
