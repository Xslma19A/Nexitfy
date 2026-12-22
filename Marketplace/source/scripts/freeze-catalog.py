#!/usr/bin/env python3
"""Create an immutable Marketplace catalog snapshot from the current GitHub topic results.

This runs only in the one-time freeze workflow. The Marketplace runtime never calls
GitHub repository search or fetches manifests after this snapshot has been generated.
"""
from __future__ import annotations

import concurrent.futures
import datetime as dt
import json
import os
import re
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path
from threading import Lock

ROOT = Path(__file__).resolve().parents[1]
OUTPUT = ROOT / "resources" / "frozen-catalog.json"
PER_PAGE = 100
MAX_SEARCH_RESULTS = 1000
API = "https://api.github.com"
TOKEN = os.environ.get("GITHUB_TOKEN", "")
USER_AGENT = "Nexitfy-Marketplace-Freeze/1.0"
HEADERS = {
    "Accept": "application/vnd.github+json",
    "User-Agent": USER_AGENT,
    "X-GitHub-Api-Version": "2022-11-28",
}
if TOKEN:
    HEADERS["Authorization"] = f"Bearer {TOKEN}"

TOPICS = ("spicetify-extensions", "spicetify-themes", "spicetify-apps")
BRANCH_CACHE: dict[tuple[str, str], str | None] = {}
BRANCH_LOCK = Lock()


def request_bytes(url: str, *, api: bool = False, attempts: int = 5) -> bytes | None:
    headers = dict(HEADERS) if api else {"User-Agent": USER_AGENT}
    for attempt in range(attempts):
        req = urllib.request.Request(url, headers=headers)
        try:
            with urllib.request.urlopen(req, timeout=30) as response:
                return response.read()
        except urllib.error.HTTPError as exc:
            if exc.code == 404:
                return None
            if exc.code in (403, 429, 500, 502, 503, 504) and attempt < attempts - 1:
                reset = exc.headers.get("X-RateLimit-Reset")
                delay = min(60, max(2, int(reset) - int(time.time()))) if reset and exc.headers.get("X-RateLimit-Remaining") == "0" else 2 ** attempt
                print(f"Retrying {url} after HTTP {exc.code} in {delay}s", file=sys.stderr)
                time.sleep(delay)
                continue
            raise
        except (urllib.error.URLError, TimeoutError):
            if attempt >= attempts - 1:
                raise
            time.sleep(2 ** attempt)
    return None


def api_json(url: str):
    body = request_bytes(url, api=True)
    return json.loads(body.decode("utf-8")) if body is not None else None


def branch_sha(full_name: str, ref: str) -> str | None:
    key = (full_name.lower(), ref)
    with BRANCH_LOCK:
        if key in BRANCH_CACHE:
            return BRANCH_CACHE[key]
    owner_repo = urllib.parse.quote(full_name, safe="/")
    encoded_ref = urllib.parse.quote(ref, safe="")
    data = api_json(f"{API}/repos/{owner_repo}/commits/{encoded_ref}")
    sha = data.get("sha") if isinstance(data, dict) else None
    with BRANCH_LOCK:
        BRANCH_CACHE[key] = sha
    return sha


def search_topic(topic: str) -> list[dict]:
    results: list[dict] = []
    page = 1
    total = None
    while True:
        query = urllib.parse.urlencode({
            "q": f"topic:{topic}",
            "per_page": PER_PAGE,
            "page": page,
            "sort": "stars",
            "order": "desc",
        })
        data = api_json(f"{API}/search/repositories?{query}")
        if not isinstance(data, dict) or not isinstance(data.get("items"), list):
            raise RuntimeError(f"GitHub search returned an invalid result for {topic}")
        if total is None:
            total = int(data.get("total_count", 0))
            print(f"{topic}: GitHub reports {total} repositories")
        items = data["items"]
        results.extend(items)
        if not items or page * PER_PAGE >= min(total, MAX_SEARCH_RESULTS):
            break
        page += 1
    return results


def is_safe_resource(value) -> bool:
    if not isinstance(value, str) or not value.strip():
        return False
    value = value.strip()
    parsed = urllib.parse.urlsplit(value)
    if parsed.scheme or parsed.netloc:
        return parsed.scheme == "https" and not parsed.username and not parsed.password

    # Marketplace manifests commonly use ./relative/path. Allow those while
    # rejecting absolute paths, parent traversal, and ambiguous backslash paths.
    if value.startswith(("/", "\\\\", "//")):
        return False
    path = value.split("?", 1)[0].split("#", 1)[0].replace("\\\\", "/")
    while path.startswith("./"):
        path = path[2:]
    parts = path.split("/")
    return bool(path) and all(part not in ("", ".", "..") for part in parts)


def default_branch_sha(full_name: str) -> str | None:
    owner_repo = urllib.parse.quote(full_name, safe="/")
    data = api_json(f"{API}/repos/{owner_repo}")
    branch = data.get("default_branch") if isinstance(data, dict) else None
    return branch_sha(full_name, branch) if isinstance(branch, str) and branch else None


def pin_absolute_raw_url(value: str, fallback_owner: str, fallback_repo: str, fallback_sha: str) -> str:
    """Pin URLs that map unambiguously to a GitHub repository path and ref."""
    try:
        parsed = urllib.parse.urlsplit(value)
        if parsed.scheme != "https" or parsed.username or parsed.password:
            return value

        host = (parsed.hostname or "").lower()
        parts = [urllib.parse.unquote(part) for part in parsed.path.lstrip("/").split("/")]

        owner = repo = ref = None
        resource_path: list[str] = []

        if host == "raw.githubusercontent.com":
            if len(parts) < 4:
                return value
            owner, repo, ref = parts[:3]
            resource_path = parts[3:]
        elif host == "github.com" and len(parts) >= 5 and parts[2] in ("blob", "raw"):
            owner, repo, _, ref = parts[:4]
            resource_path = parts[4:]
        elif host == "cdn.jsdelivr.net" and len(parts) >= 4 and parts[0] == "gh":
            owner = parts[1]
            repo_ref = parts[2]
            if "@" in repo_ref:
                repo, ref = repo_ref.rsplit("@", 1)
                rest = parts[3:]
                if ref == "refs" and len(rest) >= 2 and rest[0] in ("heads", "tags"):
                    ref = rest[1]
                    rest = rest[2:]
                elif ref == "refs" and rest and rest[0] in ("heads", "tags"):
                    return value
                resource_path = rest
            else:
                repo = repo_ref
                ref = None
                resource_path = parts[3:]
        elif host in ("rawcdn.githack.com", "raw.githack.com", "glcdn.githack.com"):
            # Common forms: /owner/repo/ref/file and /owner/repo/-/raw/ref/file
            if len(parts) >= 5 and parts[2:4] == ["-", "raw"]:
                owner, repo, _, _, ref = parts[:5]
                resource_path = parts[5:]
            elif len(parts) >= 4:
                owner, repo, ref = parts[:3]
                resource_path = parts[3:]
            else:
                return value
        else:
            return value

        if not owner or not repo or not resource_path:
            return value

        full_name = f"{owner}/{repo}"
        if ref in ("refs/heads", "refs/tags"):
            return value
        if ref is None:
            sha = default_branch_sha(full_name)
        elif full_name.lower() == f"{fallback_owner}/{fallback_repo}".lower() and ref == fallback_repo:
            sha = fallback_sha
        else:
            sha = branch_sha(full_name, ref)
        if not sha:
            return value

        new_path = "/" + "/".join([owner, repo, sha, *resource_path])
        return urllib.parse.urlunsplit(("https", "raw.githubusercontent.com", new_path, parsed.query, parsed.fragment))
    except Exception:
        return value


def collect_external_code_resources(repositories: dict) -> list[dict]:
    external: dict[str, dict] = {}
    for repo_record in repositories.values():
        full_name = repo_record.get("full_name", "")
        for manifest in repo_record.get("manifests", []):
            for field in ("main", "usercss", "schemes"):
                value = manifest.get(field)
                if isinstance(value, str) and value.startswith("https://") and "raw.githubusercontent.com" not in value:
                    external.setdefault(value, {"repository": full_name, "field": field, "url": value})
            includes = manifest.get("include")
            if isinstance(includes, list):
                for value in includes:
                    if isinstance(value, str) and value.startswith("https://") and "raw.githubusercontent.com" not in value:
                        external.setdefault(value, {"repository": full_name, "field": "include", "url": value})
    return list(external.values())


def normalize_manifest(manifest, full_name: str, default_branch: str, default_sha: str):
    if not isinstance(manifest, dict):
        return None
    name = manifest.get("name")
    description = manifest.get("description")
    if not isinstance(name, str) or not name.strip() or not isinstance(description, str) or not description.strip():
        return None

    has_extension = isinstance(manifest.get("main"), str) and bool(manifest["main"].strip())
    has_theme = isinstance(manifest.get("usercss"), str) and bool(manifest["usercss"].strip())
    kind = "extension" if has_extension else "theme" if has_theme else "app"
    if has_extension and not is_safe_resource(manifest["main"]):
        return None
    if has_theme and not is_safe_resource(manifest["usercss"]):
        return None

    # These fields are nullable strings in the Marketplace manifest schema.
    for key in ("preview", "readme"):
        value = manifest.get(key)
        if value is not None and not isinstance(value, str):
            return None
        if isinstance(value, str) and value and not is_safe_resource(value):
            return None

    if "branch" in manifest and (
        not isinstance(manifest["branch"], str) or not manifest["branch"].strip()
    ):
        return None

    for key in ("schemes",):
        if manifest.get(key) is not None and not is_safe_resource(manifest[key]):
            return None

    includes = manifest.get("include")
    if includes is not None:
        if not isinstance(includes, list) or any(not is_safe_resource(item) for item in includes):
            manifest.pop("include", None)

    authors = manifest.get("authors")
    if not isinstance(authors, list):
        manifest["authors"] = []
    else:
        manifest["authors"] = [
            author for author in authors
            if isinstance(author, dict)
            and isinstance(author.get("name"), str)
            and author["name"].strip()
            and (author.get("url") is None or (isinstance(author.get("url"), str) and is_safe_resource(author["url"])))
        ]

    tags = manifest.get("tags")
    if isinstance(tags, str):
        manifest["tags"] = [tags]
    elif tags is not None and (not isinstance(tags, list) or any(not isinstance(tag, str) for tag in tags)):
        manifest["tags"] = []

    selected_ref = manifest.get("branch") if isinstance(manifest.get("branch"), str) and manifest["branch"].strip() else default_branch
    resource_sha = default_sha if selected_ref == default_branch else branch_sha(full_name, selected_ref)
    if not resource_sha:
        print(f"Skipping {full_name}/{name}: unable to resolve manifest branch {selected_ref}", file=sys.stderr)
        return None

    # The Marketplace resolver uses manifest.branch for all relative paths.
    # Store the resolved commit SHA there instead of a mutable branch name.
    manifest["branch"] = resource_sha

    for key in ("main", "usercss", "schemes", "preview", "readme"):
        value = manifest.get(key)
        if isinstance(value, str) and value.startswith("https://"):
            manifest[key] = pin_absolute_raw_url(value, *full_name.split("/", 1), resource_sha)

    if isinstance(manifest.get("include"), list):
        manifest["include"] = [
            pin_absolute_raw_url(item, *full_name.split("/", 1), resource_sha)
            if item.startswith("https://") else item
            for item in manifest["include"]
        ]

    return kind, manifest


def process_repo(repo: dict) -> dict | None:
    full_name = repo.get("full_name")
    default_branch = repo.get("default_branch")
    if not isinstance(full_name, str) or not isinstance(default_branch, str) or not default_branch:
        return None

    sha = branch_sha(full_name, default_branch)
    if not sha:
        print(f"Skipping {full_name}: no accessible default-branch commit", file=sys.stderr)
        return None

    owner, name = full_name.split("/", 1)
    manifest_url = f"https://raw.githubusercontent.com/{owner}/{name}/{sha}/manifest.json"
    body = request_bytes(manifest_url)
    if body is None:
        return None
    try:
        raw = json.loads(body.decode("utf-8"))
    except (UnicodeDecodeError, json.JSONDecodeError):
        print(f"Skipping invalid manifest JSON in {full_name}", file=sys.stderr)
        return None

    manifests = raw if isinstance(raw, list) else [raw]
    normalized = []
    for manifest in manifests:
        if not isinstance(manifest, dict):
            continue
        result = normalize_manifest(dict(manifest), full_name, default_branch, sha)
        if result:
            normalized.append(result[1])
    if not normalized:
        return None

    contents_url = f"https://api.github.com/repos/{full_name}/contents/{{+path}}"
    return {
        "full_name": full_name,
        "description": repo.get("description"),
        "html_url": repo.get("html_url") or f"https://github.com/{full_name}",
        "contents_url": contents_url,
        "default_branch": default_branch,
        "stargazers_count": int(repo.get("stargazers_count") or 0),
        "archived": bool(repo.get("archived")),
        "created_at": repo.get("created_at") or "",
        "pushed_at": repo.get("pushed_at") or "",
        "updated_at": repo.get("updated_at") or "",
        "snapshot_commit": sha,
        "manifests": normalized,
    }


def main() -> None:
    if not TOKEN:
        raise RuntimeError("GITHUB_TOKEN is required to create a complete authenticated snapshot")

    topic_results = {topic: search_topic(topic) for topic in TOPICS}
    unique_repos: dict[str, dict] = {}
    for topic, repos in topic_results.items():
        for repo in repos:
            full_name = repo.get("full_name")
            if full_name:
                unique_repos.setdefault(full_name.lower(), repo)

    print(f"Resolving manifests for {len(unique_repos)} unique repositories...")
    completed: dict[str, dict] = {}
    with concurrent.futures.ThreadPoolExecutor(max_workers=10) as pool:
        futures = {pool.submit(process_repo, repo): repo.get("full_name") for repo in unique_repos.values()}
        for future in concurrent.futures.as_completed(futures):
            full_name = futures[future]
            try:
                record = future.result()
                if record:
                    completed[record["full_name"].lower()] = record
            except Exception as exc:
                print(f"Could not snapshot {full_name}: {exc}", file=sys.stderr)

    topics = {}
    for topic, repos in topic_results.items():
        topic_names = []
        for repo in repos:
            key = str(repo.get("full_name", "")).lower()
            record = completed.get(key)
            if not record:
                continue
            kind_ok = {
                "spicetify-extensions": lambda m: bool(m.get("main")),
                "spicetify-themes": lambda m: bool(m.get("usercss")),
                "spicetify-apps": lambda m: not m.get("main") and not m.get("usercss"),
            }[topic]
            if any(kind_ok(m) for m in record["manifests"]):
                topic_names.append(record["full_name"])
        topics[topic] = topic_names
        print(f"{topic}: frozen {len(topic_names)} manifest-bearing repositories")

    # Keep the repo's current blacklist and snippets local to this commit.
    blacklist_path = ROOT / "resources" / "blacklist.json"
    snippets_path = ROOT / "resources" / "snippets.json"
    blacklist = json.loads(blacklist_path.read_text(encoding="utf-8"))
    snippets = json.loads(snippets_path.read_text(encoding="utf-8"))

    source_commit = os.environ.get("GITHUB_SHA", "unknown")
    external_code_resources = collect_external_code_resources(completed)
    snapshot = {
        "schema_version": 1,
        "snapshot_at": dt.datetime.now(dt.timezone.utc).replace(microsecond=0).isoformat().replace("+00:00", "Z"),
        "snapshot_source_commit": source_commit,
        "topics": topics,
        "repositories": completed,
        "blacklist": blacklist.get("repos", []),
        "snippets": snippets,
        "external_code_resources": external_code_resources,
    }
    OUTPUT.parent.mkdir(parents=True, exist_ok=True)
    OUTPUT.write_text(json.dumps(snapshot, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(f"Wrote {OUTPUT} ({OUTPUT.stat().st_size:,} bytes, {len(completed)} repositories)")
    print(f"Left {len(external_code_resources)} code/style URLs on their original HTTPS hosts; see external_code_resources in the snapshot")


if __name__ == "__main__":
    main()
