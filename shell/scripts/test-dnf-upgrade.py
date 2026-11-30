#!/usr/bin/env python3
"""Unit tests for paithosh-dnf-upgrade.py stale-mirror detection and retry logic."""

import hashlib
import importlib.util
import os
import tempfile
import time
import unittest
from unittest import mock

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
MOD_PATH = os.path.join(SCRIPT_DIR, "paithosh-dnf-upgrade.py")


def load_module():
    spec = importlib.util.spec_from_file_location("paithosh_dnf_upgrade", MOD_PATH)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def make_metalink(primary_sha, alt_sha, urls):
    url_lines = "\n".join(
        f'    <url protocol="{proto}" type="{proto}" preference="{100 - i}">{u}</url>'
        for i, (proto, u) in enumerate(urls)
    )
    return f"""<?xml version="1.0" encoding="utf-8"?>
<metalink version="3.0" xmlns="http://www.metalinker.org/" type="dynamic" xmlns:mm0="http://fedorahosted.org/mirrormanager">
 <files>
  <file name="repomd.xml">
   <verification>
    <hash type="sha256">{primary_sha}</hash>
   </verification>
   <mm0:alternates>
    <mm0:alternate>
     <verification>
      <hash type="sha256">{alt_sha}</hash>
     </verification>
    </mm0:alternate>
   </mm0:alternates>
   <resources maxconnections="1">
{url_lines}
   </resources>
  </file>
 </files>
</metalink>
"""


def write_repo_cache(base_dir, dir_name, metalink_xml, repomd_bytes, mtime_offset=0):
    repo_dir = os.path.join(base_dir, dir_name)
    repodata = os.path.join(repo_dir, "repodata")
    os.makedirs(repodata, exist_ok=True)
    ml_path = os.path.join(repo_dir, "metalink.xml")
    rm_path = os.path.join(repodata, "repomd.xml")
    with open(ml_path, "w", encoding="utf-8") as f:
        f.write(metalink_xml)
    with open(rm_path, "wb") as f:
        f.write(repomd_bytes)
    if mtime_offset != 0:
        t = time.time() + mtime_offset
        os.utime(ml_path, (t, t))
        os.utime(rm_path, (t, t))


class TestDnfUpgrade(unittest.TestCase):
    def setUp(self):
        self.mod = load_module()
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.fresh_bytes = b"<repomd><revision>1795999369</revision></repomd>"
        self.stale_bytes = b"<repomd><revision>1795828658</revision></repomd>"
        self.fresh_sha = hashlib.sha256(self.fresh_bytes).hexdigest()
        self.stale_sha = hashlib.sha256(self.stale_bytes).hexdigest()

    def test_fresh_cache_needs_no_overrides(self):
        ml = make_metalink(
            self.fresh_sha,
            self.stale_sha,
            [("https", "https://mirror.good.example/updates/repodata/repomd.xml")],
        )
        write_repo_cache(self.tmp.name, "updates-6f655cd2c39e9765", ml, self.fresh_bytes)
        with mock.patch.object(self.mod, "fetch_url") as m_fetch:
            overrides = self.mod.find_fresh_mirror_overrides(self.tmp.name)
            self.assertEqual(overrides, [])
            m_fetch.assert_not_called()

    def test_stale_alternate_triggers_probe_and_dedups_host(self):
        ml = make_metalink(
            self.fresh_sha,
            self.stale_sha,
            [
                ("https", "https://stale.example/updates/repodata/repomd.xml"),
                ("http", "http://stale.example/updates/repodata/repomd.xml"),
                ("rsync", "rsync://ignored.example/updates/repodata/repomd.xml"),
                ("https", "https://down.example/updates/repodata/repomd.xml"),
                ("https", "https://fresh.example/updates/repodata/repomd.xml"),
            ],
        )
        write_repo_cache(self.tmp.name, "updates-6f655cd2c39e9765", ml, self.stale_bytes)

        called_urls = []

        def fake_fetch(url, timeout=5.0):
            called_urls.append(url)
            if "stale.example" in url:
                return self.stale_bytes
            if "down.example" in url:
                raise OSError("network unreachable")
            if "fresh.example" in url:
                return self.fresh_bytes
            raise AssertionError(f"Unexpected url: {url}")

        with mock.patch.object(self.mod, "fetch_url", side_effect=fake_fetch):
            overrides = self.mod.find_fresh_mirror_overrides(self.tmp.name)

        self.assertEqual(
            overrides,
            [
                "--setopt=updates.baseurl=https://fresh.example/updates",
                "--setopt=updates.metalink=",
            ],
        )
        # http://stale.example must be skipped because https://stale.example already probed that host
        self.assertEqual(
            called_urls,
            [
                "https://stale.example/updates/repodata/repomd.xml",
                "https://down.example/updates/repodata/repomd.xml",
                "https://fresh.example/updates/repodata/repomd.xml",
            ],
        )

    def test_ignores_old_leftover_repo_cache_dirs(self):
        old_ml = make_metalink(
            self.fresh_sha,
            self.stale_sha,
            [("https", "https://old.example/updates/repodata/repomd.xml")],
        )
        new_ml = make_metalink(
            self.fresh_sha,
            self.stale_sha,
            [("https", "https://new.example/updates/repodata/repomd.xml")],
        )
        # Old Fedora release cache (modified 2 days ago) has stale repomd
        write_repo_cache(self.tmp.name, "updates-3cc07c89a20302f2", old_ml, self.stale_bytes, mtime_offset=-172800)
        # Current Fedora release cache (modified just now) has fresh repomd
        write_repo_cache(self.tmp.name, "updates-6f655cd2c39e9765", new_ml, self.fresh_bytes, mtime_offset=0)

        with mock.patch.object(self.mod, "fetch_url") as m_fetch:
            overrides = self.mod.find_fresh_mirror_overrides(self.tmp.name)
            self.assertEqual(overrides, [])
            m_fetch.assert_not_called()

    def test_run_upgrade_retries_with_fresh_mirror_when_stale(self):
        calls = []

        def fake_run(cmd):
            calls.append(cmd)
            return mock.Mock(returncode=0)

        with mock.patch.object(self.mod, "run_cmd", side_effect=fake_run), \
             mock.patch.object(
                 self.mod,
                 "find_fresh_mirror_overrides",
                 return_value=[
                     "--setopt=updates.baseurl=https://fresh.example/updates",
                     "--setopt=updates.metalink=",
                 ],
             ):
            rc = self.mod.run_upgrade("dnf5", upgrade_all=True, use_beta=False, pkgs=[], cache_dir=self.tmp.name)

        self.assertEqual(rc, 0)
        self.assertEqual(len(calls), 2)
        self.assertEqual(calls[0], ["dnf5", "upgrade", "-y", "--refresh"])
        self.assertEqual(
            calls[1],
            [
                "dnf5",
                "upgrade",
                "-y",
                "--refresh",
                "--setopt=updates.baseurl=https://fresh.example/updates",
                "--setopt=updates.metalink=",
            ],
        )

    def test_run_upgrade_stops_immediately_on_pass1_failure(self):
        calls = []

        def fake_run(cmd):
            calls.append(cmd)
            return mock.Mock(returncode=1)

        with mock.patch.object(self.mod, "run_cmd", side_effect=fake_run), \
             mock.patch.object(self.mod, "find_fresh_mirror_overrides") as m_find:
            rc = self.mod.run_upgrade("dnf5", upgrade_all=False, use_beta=True, pkgs=["fish.x86_64"], cache_dir=self.tmp.name)

        self.assertEqual(rc, 1)
        self.assertEqual(calls, [["dnf5", "upgrade", "-y", "--refresh", "--enablerepo=updates-testing", "--", "fish.x86_64"]])
        m_find.assert_not_called()


if __name__ == "__main__":
    unittest.main()
