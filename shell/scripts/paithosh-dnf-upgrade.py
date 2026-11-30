#!/usr/bin/env python3
"""Run dnf5/dnf upgrade with stale-mirror (<mm0:alternate>) detection and retry.

Fedora MirrorManager includes older <mm0:alternate> repomd.xml hashes so lagging
mirrors pass librepo verification. If non-root `check-upgrade` hit a fresh mirror
(primary hash) while root `upgrade --refresh` hits a lagging mirror (alternate hash),
root sees "Nothing to do" and exits 0 while packages remain un-upgraded.

After pass 1, this helper inspects active metalink repos in the root dnf cache.
If any repo's downloaded repomd.xml does not match its metalink primary sha256,
it probes candidate HTTPS/HTTP mirrors from that same metalink.xml for one serving
the primary repomd.xml and retries the upgrade with `--setopt=<repo>.baseurl=...`.
"""

import glob
import hashlib
import os
import re
import subprocess
import sys
import time
import urllib.parse
import urllib.request
import xml.etree.ElementTree as ET

REPO_ID_RE = re.compile(r"^[A-Za-z0-9_.:-]+$")
CACHE_HASH_SUFFIX_RE = re.compile(r"-[0-9a-f]{16}$")
METALINK_NS = {"m": "http://www.metalinker.org/"}


def default_cache_dir(tool):
    if tool == "dnf5" and os.path.isdir("/var/cache/libdnf5"):
        return "/var/cache/libdnf5"
    if os.path.isdir("/var/cache/dnf"):
        return "/var/cache/dnf"
    return "/var/cache/libdnf5" if tool == "dnf5" else "/var/cache/dnf"


def fetch_url(url, timeout=5.0):
    req = urllib.request.Request(url, headers={"User-Agent": "libdnf5"})
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        return resp.read()


def run_cmd(cmd):
    return subprocess.run(cmd)


def _extract_primary_sha256(root):
    for xpath in (".//m:file/m:verification/m:hash", ".//file/verification/hash"):
        for node in root.findall(xpath, METALINK_NS):
            if node.attrib.get("type") == "sha256" and node.text:
                return node.text.strip().lower()
    return ""


def _extract_mirror_urls(root):
    raw_urls = []
    for xpath in (".//m:resources/m:url", ".//resources/url"):
        nodes = root.findall(xpath, METALINK_NS)
        if nodes:
            for node in nodes:
                proto = (node.attrib.get("protocol") or "").lower()
                url = (node.text or "").strip()
                if proto in ("https", "http") and url.endswith("/repodata/repomd.xml"):
                    raw_urls.append((proto, url))
            break

    # Deduplicate by hostname, preferring https over http while preserving mirror order.
    by_host = {}
    order = []
    for proto, url in raw_urls:
        host = (urllib.parse.urlparse(url).hostname or "").lower()
        if not host:
            continue
        if host not in by_host:
            by_host[host] = (proto, url)
            order.append(host)
        elif by_host[host][0] != "https" and proto == "https":
            by_host[host] = (proto, url)
    return [by_host[h][1] for h in order]


def find_fresh_mirror_overrides(cache_dir, max_age_sec=3600, max_probes=12):
    if not cache_dir or not os.path.isdir(cache_dir):
        return []

    now = time.time()
    latest_by_repo = {}
    for ml_path in glob.glob(os.path.join(cache_dir, "*", "metalink.xml")):
        repo_dir = os.path.dirname(ml_path)
        repomd_path = os.path.join(repo_dir, "repodata", "repomd.xml")
        if not os.path.isfile(repomd_path):
            continue
        try:
            mtime = os.path.getmtime(ml_path)
        except OSError:
            continue
        if max_age_sec > 0 and (now - mtime) > max_age_sec:
            continue
        repo_id = CACHE_HASH_SUFFIX_RE.sub("", os.path.basename(repo_dir))
        if not REPO_ID_RE.match(repo_id):
            continue
        prev = latest_by_repo.get(repo_id)
        if prev is None or mtime > prev[0]:
            latest_by_repo[repo_id] = (mtime, ml_path, repomd_path)

    overrides = []
    for repo_id in sorted(latest_by_repo):
        _, ml_path, repomd_path = latest_by_repo[repo_id]
        try:
            tree = ET.parse(ml_path)
            root = tree.getroot()
        except Exception:
            continue
        primary_sha = _extract_primary_sha256(root)
        if not primary_sha:
            continue
        try:
            with open(repomd_path, "rb") as f:
                local_sha = hashlib.sha256(f.read()).hexdigest().lower()
        except OSError:
            continue
        if local_sha == primary_sha:
            continue

        candidates = _extract_mirror_urls(root)[:max_probes]
        for url in candidates:
            try:
                data = fetch_url(url, timeout=5.0)
            except Exception:
                continue
            if hashlib.sha256(data).hexdigest().lower() == primary_sha:
                baseurl = url[: -len("/repodata/repomd.xml")]
                if baseurl.startswith(("https://", "http://")) and not any(c.isspace() for c in baseurl):
                    overrides.extend([
                        f"--setopt={repo_id}.baseurl={baseurl}",
                        f"--setopt={repo_id}.metalink=",
                    ])
                    print(
                        f"paithosh-dnf-upgrade: repo '{repo_id}' had stale mirror metadata; retrying with {baseurl}",
                        file=sys.stderr,
                        flush=True,
                    )
                    break
    return overrides


def build_upgrade_cmd(tool, upgrade_all, use_beta, pkgs, extra_flags=None):
    cmd = [tool, "upgrade", "-y", "--refresh"]
    if use_beta:
        cmd.append("--enablerepo=updates-testing")
    if extra_flags:
        cmd.extend(extra_flags)
    if not upgrade_all and pkgs:
        cmd.append("--")
        cmd.extend(pkgs)
    return cmd


def run_upgrade(tool, upgrade_all, use_beta, pkgs, cache_dir=None):
    if tool not in ("dnf5", "dnf"):
        print(f"Unsupported dnf tool: {tool}", file=sys.stderr)
        return 1
    if not upgrade_all and not pkgs:
        print("No packages specified for partial upgrade", file=sys.stderr)
        return 1

    pass1 = run_cmd(build_upgrade_cmd(tool, upgrade_all, use_beta, pkgs))
    if pass1.returncode != 0:
        return pass1.returncode

    cdir = cache_dir if cache_dir is not None else default_cache_dir(tool)
    overrides = find_fresh_mirror_overrides(cdir)
    if not overrides:
        return 0

    pass2 = run_cmd(build_upgrade_cmd(tool, upgrade_all, use_beta, pkgs, extra_flags=overrides))
    return pass2.returncode


def main(argv):
    tool = ""
    upgrade_all = True
    use_beta = False
    pkgs = []

    i = 0
    while i < len(argv):
        arg = argv[i]
        if arg == "--tool" and i + 1 < len(argv):
            tool = argv[i + 1]
            i += 2
        elif arg == "--all" and i + 1 < len(argv):
            upgrade_all = argv[i + 1] == "1"
            i += 2
        elif arg == "--beta" and i + 1 < len(argv):
            use_beta = argv[i + 1] == "1"
            i += 2
        elif arg == "--":
            pkgs = argv[i + 1 :]
            break
        else:
            print(f"Unknown argument: {arg}", file=sys.stderr)
            return 2

    return run_upgrade(tool, upgrade_all, use_beta, pkgs)


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
