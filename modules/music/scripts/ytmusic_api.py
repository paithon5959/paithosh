#!/usr/bin/env python3
"""Pure-stdlib YouTube Music (Innertube WEB_REMIX) browse/search/metadata client.

Zero third-party dependencies — uses only Python stdlib (`urllib.request`, `json`, `re`).
Produces normalized track dictionaries matching Paithosh Music's unified track schema.
"""

from __future__ import annotations

import json
import re
import threading
import time
import unicodedata
import urllib.error
import urllib.parse
import urllib.request
from typing import Any


_YTM_BASE = "https://music.youtube.com/youtubei/v1"
_YT_WEB_BASE = "https://www.youtube.com/youtubei/v1"
_USER_AGENT = (
    "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 "
    "(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"
)
# Songs filter param for YouTube Music Innertube search
_SONGS_SEARCH_PARAM = "EgWKAQIIAWoMEAMQBBAJEAoQBRAV"

_YT_ID_RE = re.compile(r"^[A-Za-z0-9_-]{11}$")
_DUR_RE = re.compile(r"^\d{1,2}(?::\d{2}){1,2}$")
_PLAYS_RE = re.compile(r"^([\d.,]+)\s*([KMB])?\s*(?:plays?|views?)?$", re.IGNORECASE)
_VIDEO_INTENT_RE = re.compile(
    r"\b(?:ost|soundtrack|bgm|full\s+album|full\s+ost|piano|cover|nightcore|remix|1\s*hour|10\s*hours?|live|op|ed|opening|ending|theme|vn|anime|touhou|genshin|nier|subahibi)\b",
    re.IGNORECASE,
)

_SUGGEST_CACHE: dict[str, tuple[float, list[str]]] = {}
_SUGGEST_CACHE_LOCK = threading.Lock()
_SUGGEST_TTL_S = 300.0
_SUGGEST_MAX_ENTRIES = 64


def _norm_fp(text: str) -> str:
    """Accent-folded lowercase alphanumeric fingerprint for cross-source deduplication."""
    s = unicodedata.normalize("NFKD", str(text or ""))
    s = "".join(ch for ch in s if not unicodedata.combining(ch))
    s = re.sub(r"[^a-z0-9]+", " ", s.lower()).strip()
    return s


def is_video_intent_query(query: str) -> bool:
    """Return True when a query strongly favors regular YouTube videos (OSTs, covers, full albums)."""
    return bool(_VIDEO_INTENT_RE.search(query or ""))


def parse_search_suggestions(data: dict[str, Any], limit: int = 8) -> list[str]:
    """Extract clean suggestion strings from Innertube `music/get_search_suggestions` response."""
    out: list[str] = []
    seen: set[str] = set()
    for sec in data.get("contents") or []:
        sr = sec.get("searchSuggestionsSectionRenderer")
        if not isinstance(sr, dict):
            continue
        for c in sr.get("contents") or []:
            r = c.get("searchSuggestionRenderer") or c.get("historySuggestionRenderer")
            if not isinstance(r, dict):
                continue
            q = str(
                r.get("navigationEndpoint", {})
                .get("searchEndpoint", {})
                .get("query", "")
            ).strip()
            if not q:
                runs = (r.get("suggestion") or {}).get("runs") or []
                q = "".join(str(x.get("text", "")) for x in runs).strip()
            if q and q.lower() not in seen:
                seen.add(q.lower())
                out.append(q)
                if len(out) >= limit:
                    return out
    return out


def get_search_suggestions(query: str, limit: int = 8, timeout_s: float = 6.0) -> list[str]:
    """Fetch live YouTube Music autocomplete suggestions with in-memory TTL cache."""
    q = (query or "").strip()
    if len(q) < 2:
        return []
    cache_key = q.lower()
    now = time.monotonic()
    with _SUGGEST_CACHE_LOCK:
        cached = _SUGGEST_CACHE.get(cache_key)
        if cached is not None and (now - cached[0]) < _SUGGEST_TTL_S:
            return cached[1][:limit]
    try:
        data = _post_innertube("music/get_search_suggestions", {"input": q}, timeout_s=timeout_s)
        suggs = parse_search_suggestions(data, limit=max(limit, 8))
    except (urllib.error.URLError, TimeoutError, OSError, ValueError):
        return []
    with _SUGGEST_CACHE_LOCK:
        if len(_SUGGEST_CACHE) >= _SUGGEST_MAX_ENTRIES:
            oldest = min(_SUGGEST_CACHE, key=lambda k: _SUGGEST_CACHE[k][0])
            _SUGGEST_CACHE.pop(oldest, None)
        _SUGGEST_CACHE[cache_key] = (time.monotonic(), suggs)
    return suggs[:limit]


def parse_youtube_video_id(raw_url: str) -> str | None:
    """Extract 11-char YouTube/YouTube Music video ID from URL, or None."""
    s = (raw_url or "").strip()
    if not s:
        return None
    if not re.match(r"^https?://", s, re.IGNORECASE):
        if re.match(r"^(?:www\.|m\.|music\.)?(?:youtube\.com|youtu\.be)/", s, re.IGNORECASE):
            s = "https://" + s
        else:
            return None
    try:
        parsed = urllib.parse.urlparse(s)
    except ValueError:
        return None

    host = (parsed.hostname or "").lower()
    if host.startswith("www."):
        host = host[4:]
    if host.startswith("m."):
        host = host[2:]

    vid = ""
    if host == "youtu.be":
        segs = [p for p in parsed.path.split("/") if p]
        if segs:
            vid = segs[0]
    elif host in ("youtube.com", "music.youtube.com"):
        qs = urllib.parse.parse_qs(parsed.query)
        if "v" in qs and qs["v"]:
            vid = qs["v"][0]
        else:
            segs = [p for p in parsed.path.split("/") if p]
            if len(segs) >= 2 and segs[0] in ("shorts", "embed", "live"):
                vid = segs[1]
    else:
        return None

    return vid if _YT_ID_RE.match(vid) else None


def is_youtube_url(raw_url: str) -> bool:
    return parse_youtube_video_id(raw_url) is not None


def upscale_yt_thumbnail(url: str, video_id: str = "", size: int = 544) -> str:
    """Upscale Google/YTM thumbnail URL to a crisp square or fallback to ytimg."""
    u = (url or "").strip()
    if u:
        if "lh3.googleusercontent.com" in u or "yt3.ggpht.com" in u:
            u = re.sub(r"=w\d+-h\d+[^&]*", f"=w{size}-h{size}-l90-rj", u)
            return u
        return u
    if video_id:
        return f"https://i.ytimg.com/vi/{video_id}/hqdefault.jpg"
    return ""


def parse_duration_text(text: str) -> int:
    """Parse 'M:SS' or 'H:MM:SS' into integer seconds."""
    s = (text or "").strip()
    if not _DUR_RE.match(s):
        return 0
    parts = [int(p) for p in s.split(":")]
    if len(parts) == 2:
        return parts[0] * 60 + parts[1]
    if len(parts) == 3:
        return parts[0] * 3600 + parts[1] * 60 + parts[2]
    return 0


def parse_plays_text(text: str) -> int:
    """Parse '479K plays', '1.2M plays', '12,345' into integer count."""
    s = (text or "").strip()
    if not s:
        return 0
    m = _PLAYS_RE.match(s)
    if not m:
        return 0
    num_str = m.group(1).replace(",", "")
    suffix = (m.group(2) or "").upper()
    try:
        val = float(num_str)
    except ValueError:
        return 0
    mult = {"K": 1_000, "M": 1_000_000, "B": 1_000_000_000}.get(suffix, 1)
    return int(round(val * mult))


def _post_innertube(
    endpoint: str,
    body: dict[str, Any],
    query_params: dict[str, str] | None = None,
    timeout_s: float = 12.0,
) -> dict[str, Any]:
    qs = {"prettyPrint": "false"}
    if query_params:
        qs.update(query_params)
    url = f"{_YTM_BASE}/{endpoint}?{urllib.parse.urlencode(qs)}"
    payload = {
        "context": {
            "client": {
                "clientName": "WEB_REMIX",
                "clientVersion": "1.20260101.01.00",
                "hl": "en",
                "gl": "US",
            }
        },
        **body,
    }
    raw = json.dumps(payload).encode("utf-8")
    req = urllib.request.Request(
        url,
        data=raw,
        headers={
            "Content-Type": "application/json",
            "User-Agent": _USER_AGENT,
            "Origin": "https://music.youtube.com",
            "Referer": "https://music.youtube.com/",
        },
    )
    with urllib.request.urlopen(req, timeout=timeout_s) as resp:
        return json.loads(resp.read().decode("utf-8"))


def _extract_runs(flex_col: dict[str, Any]) -> list[dict[str, Any]]:
    renderer = flex_col.get("musicResponsiveListItemFlexColumnRenderer", {})
    return renderer.get("text", {}).get("runs", []) or []


def parse_music_list_item(item: dict[str, Any]) -> dict[str, Any] | None:
    """Convert a YouTube Music `musicResponsiveListItemRenderer` into a unified track dict."""
    r = item.get("musicResponsiveListItemRenderer")
    if not isinstance(r, dict):
        return None

    vid = (r.get("playlistItemData") or {}).get("videoId") or ""
    if not vid:
        # Fallback: inspect playNavigationEndpoint
        overlay = r.get("overlay", {}).get("musicItemThumbnailOverlayRenderer", {})
        play_ep = (
            overlay.get("content", {})
            .get("musicPlayButtonRenderer", {})
            .get("playNavigationEndpoint", {})
            .get("watchEndpoint", {})
        )
        vid = play_ep.get("videoId") or ""
    if not vid or not _YT_ID_RE.match(str(vid)):
        return None

    flex_cols = r.get("flexColumns") or []
    title = ""
    artist = ""
    channel_id = ""
    album = ""
    duration = 0
    plays = 0

    if len(flex_cols) >= 1:
        runs0 = _extract_runs(flex_cols[0])
        title = "".join(str(x.get("text", "")) for x in runs0).strip()

    if len(flex_cols) >= 2:
        runs1 = _extract_runs(flex_cols[1])
        non_sep = [x for x in runs1 if str(x.get("text", "")).strip() not in ("", "•", "·", "-", "–")]
        for run in non_sep:
            txt = str(run.get("text", "")).strip()
            if not txt:
                continue
            if _DUR_RE.match(txt):
                duration = parse_duration_text(txt)
                continue
            if "play" in txt.lower() or "view" in txt.lower():
                p = parse_plays_text(txt)
                if p > 0:
                    plays = p
                    continue
            browse_id = (
                run.get("navigationEndpoint", {})
                .get("browseEndpoint", {})
                .get("browseId", "")
            )
            if browse_id.startswith("MPREb_") or browse_id.startswith("OLAK"):
                if not album:
                    album = txt
            elif browse_id.startswith("UC"):
                if not artist:
                    artist = txt
                    channel_id = browse_id
            else:
                # Skip explicit type labels like "Song" / "Video"
                if txt.lower() in ("song", "video", "single", "ep", "album"):
                    continue
                if not artist:
                    artist = txt
                elif not album:
                    album = txt

    if len(flex_cols) >= 3:
        runs2 = _extract_runs(flex_cols[2])
        txt2 = "".join(str(x.get("text", "")) for x in runs2).strip()
        if plays == 0:
            plays = parse_plays_text(txt2)

    # Fixed columns sometimes hold duration (e.g. on artist pages)
    if duration == 0:
        for fc in r.get("fixedColumns") or []:
            f_runs = (
                fc.get("musicResponsiveListItemFixedColumnRenderer", {})
                .get("text", {})
                .get("runs", [])
            )
            for fr in f_runs:
                d = parse_duration_text(str(fr.get("text", "")))
                if d > 0:
                    duration = d
                    break

    thumbs = (
        r.get("thumbnail", {})
        .get("musicThumbnailRenderer", {})
        .get("thumbnail", {})
        .get("thumbnails", [])
        or []
    )
    raw_small = str(thumbs[0].get("url", "")) if thumbs else ""
    raw_large = str(thumbs[-1].get("url", "")) if thumbs else ""
    art_small = upscale_yt_thumbnail(raw_small, vid, 226)
    art_large = upscale_yt_thumbnail(raw_large, vid, 544)

    tags = ["YouTube Music"]
    if album:
        tags.append(album)

    return {
        "source": "youtube",
        "key": f"yt:{vid}",
        "url": f"https://music.youtube.com/watch?v={vid}",
        "name": title or "Untitled Track",
        "artist": artist or "Unknown Artist",
        "username": channel_id,
        "album": album,
        "artSmall": art_small,
        "artLarge": art_large,
        "duration": duration,
        "plays": plays,
        "favorites": 0,
        "tags": tags,
        "createdTime": "",
    }


def _extract_continuation(shelf: dict[str, Any]) -> str:
    for cont in shelf.get("continuations") or []:
        tok = (cont.get("nextContinuationData") or {}).get("continuation", "")
        if tok:
            return str(tok)
    return ""


def search_songs(
    query: str,
    continuation: str = "",
    limit: int = 20,
    timeout_s: float = 12.0,
) -> dict[str, Any]:
    """Search YouTube Music songs (or load next page via continuation token)."""
    q = (query or "").strip()
    cont = (continuation or "").strip()
    if not q and not cont:
        return {"items": [], "continuation": "", "error": ""}

    try:
        if cont:
            data = _post_innertube(
                "search",
                {},
                query_params={"ctoken": cont, "continuation": cont, "type": "next"},
                timeout_s=timeout_s,
            )
            shelf = (
                data.get("continuationContents", {})
                .get("musicShelfContinuation", {})
            )
            raw_items = shelf.get("contents") or []
            next_cont = _extract_continuation(shelf)
        else:
            data = _post_innertube(
                "search",
                {"query": q, "params": _SONGS_SEARCH_PARAM},
                timeout_s=timeout_s,
            )
            tabs = (
                data.get("contents", {})
                .get("tabbedSearchResultsRenderer", {})
                .get("tabs", [])
            )
            sec_list = []
            if tabs:
                sec_list = (
                    tabs[0]
                    .get("tabRenderer", {})
                    .get("content", {})
                    .get("sectionListRenderer", {})
                    .get("contents", [])
                )
            raw_items = []
            next_cont = ""
            for sec in sec_list:
                shelf = sec.get("musicShelfRenderer")
                if isinstance(shelf, dict):
                    raw_items.extend(shelf.get("contents") or [])
                    if not next_cont:
                        next_cont = _extract_continuation(shelf)
    except (urllib.error.URLError, TimeoutError, OSError, ValueError) as exc:
        return {"items": [], "continuation": "", "error": f"YouTube Music search failed: {exc}"}

    items: list[dict[str, Any]] = []
    seen: set[str] = set()
    for raw_item in raw_items:
        parsed = parse_music_list_item(raw_item)
        if parsed and parsed["key"] not in seen:
            seen.add(parsed["key"])
            items.append(parsed)
            if len(items) >= limit:
                break

    return {"items": items, "continuation": next_cont, "error": ""}


def _post_yt_web(
    endpoint: str,
    body: dict[str, Any],
    timeout_s: float = 12.0,
) -> dict[str, Any]:
    url = f"{_YT_WEB_BASE}/{endpoint}?prettyPrint=false"
    payload = {
        "context": {
            "client": {
                "clientName": "WEB",
                "clientVersion": "2.20260101.00.00",
                "hl": "en",
                "gl": "US",
            }
        },
        **body,
    }
    raw = json.dumps(payload).encode("utf-8")
    req = urllib.request.Request(
        url,
        data=raw,
        headers={
            "Content-Type": "application/json",
            "User-Agent": _USER_AGENT,
            "Origin": "https://www.youtube.com",
            "Referer": "https://www.youtube.com/",
        },
    )
    with urllib.request.urlopen(req, timeout=timeout_s) as resp:
        return json.loads(resp.read().decode("utf-8"))


def parse_youtube_video_renderer(vr: dict[str, Any]) -> dict[str, Any] | None:
    """Convert a standard YouTube `videoRenderer` into a unified audio-streamable track dict."""
    if not isinstance(vr, dict):
        return None
    vid = str(vr.get("videoId") or "").strip()
    if not vid or not _YT_ID_RE.match(vid):
        return None

    dur_text = str((vr.get("lengthText") or {}).get("simpleText") or "").strip()
    duration = parse_duration_text(dur_text)
    # Skip live streams with no finite duration (yt-dlp audio-only VOD fails on live)
    if duration <= 0:
        return None

    title_runs = (vr.get("title") or {}).get("runs") or []
    title = "".join(str(x.get("text", "")) for x in title_runs).strip()
    if not title:
        title = str((vr.get("title") or {}).get("simpleText") or "").strip()

    owner_runs = (vr.get("ownerText") or {}).get("runs") or []
    artist = "".join(str(x.get("text", "")) for x in owner_runs).strip()
    channel_id = ""
    for r in owner_runs:
        bid = r.get("navigationEndpoint", {}).get("browseEndpoint", {}).get("browseId", "")
        if bid:
            channel_id = str(bid)
            break

    views_text = str((vr.get("viewCountText") or {}).get("simpleText") or "").strip()
    if not views_text:
        views_text = str((vr.get("shortViewCountText") or {}).get("simpleText") or "").strip()
    plays = parse_plays_text(views_text)

    thumbs = (vr.get("thumbnail") or {}).get("thumbnails") or []
    raw_small = str(thumbs[0].get("url", "")) if thumbs else ""
    raw_large = str(thumbs[-1].get("url", "")) if thumbs else ""
    art_small = upscale_yt_thumbnail(raw_small, vid, 226)
    art_large = upscale_yt_thumbnail(raw_large, vid, 544)

    return {
        "source": "youtube_video",
        "key": f"yt:{vid}",
        "url": f"https://www.youtube.com/watch?v={vid}",
        "name": title or "Untitled Video",
        "artist": artist or "YouTube Creator",
        "username": channel_id,
        "album": "",
        "artSmall": art_small,
        "artLarge": art_large,
        "duration": duration,
        "plays": plays,
        "favorites": 0,
        "tags": ["YouTube"],
        "createdTime": "",
    }


def search_youtube_videos(
    query: str,
    continuation: str = "",
    limit: int = 20,
    timeout_s: float = 12.0,
) -> dict[str, Any]:
    """Search standard YouTube videos (OSTs, fan uploads, full albums, live sets)."""
    q = (query or "").strip()
    cont = (continuation or "").strip()
    if not q and not cont:
        return {"items": [], "continuation": "", "error": ""}

    try:
        if cont:
            data = _post_yt_web("search", {"continuation": cont}, timeout_s=timeout_s)
            cmds = data.get("onResponseReceivedCommands") or []
            sections: list[dict[str, Any]] = []
            for c in cmds:
                app = c.get("appendContinuationItemsAction") or {}
                sections.extend(app.get("continuationItems") or [])
        else:
            data = _post_yt_web("search", {"query": q}, timeout_s=timeout_s)
            sections = (
                data.get("contents", {})
                .get("twoColumnSearchResultsRenderer", {})
                .get("primaryContents", {})
                .get("sectionListRenderer", {})
                .get("contents", [])
                or []
            )
    except (urllib.error.URLError, TimeoutError, OSError, ValueError) as exc:
        return {"items": [], "continuation": "", "error": f"YouTube search failed: {exc}"}

    items: list[dict[str, Any]] = []
    seen: set[str] = set()
    next_cont = ""
    for sec in sections:
        if "itemSectionRenderer" in sec:
            for entry in sec["itemSectionRenderer"].get("contents") or []:
                vr = entry.get("videoRenderer")
                if not vr:
                    continue
                parsed = parse_youtube_video_renderer(vr)
                if parsed and parsed["key"] not in seen:
                    seen.add(parsed["key"])
                    items.append(parsed)
                    if len(items) >= limit:
                        break
        elif "continuationItemRenderer" in sec and not next_cont:
            tok = (
                sec["continuationItemRenderer"]
                .get("continuationEndpoint", {})
                .get("continuationCommand", {})
                .get("token", "")
            )
            if tok:
                next_cont = str(tok)

    return {"items": items, "continuation": next_cont, "error": ""}


def search_youtube(
    query: str,
    mode: str = "all",
    continuation: str = "",
    limit: int = 20,
    timeout_s: float = 12.0,
) -> dict[str, Any]:
    """Search YouTube Music songs (`music`), standard YouTube videos (`video`), or both interleaved (`all`)."""
    m = (mode or "all").strip().lower()
    if m == "music":
        return search_songs(query=query, continuation=continuation, limit=limit, timeout_s=timeout_s)
    if m == "video":
        return search_youtube_videos(query=query, continuation=continuation, limit=limit, timeout_s=timeout_s)

    # Combined "all" mode: decode compound continuation token if present
    c_music = ""
    c_video = ""
    if continuation:
        try:
            tok = json.loads(continuation)
            if isinstance(tok, dict):
                c_music = str(tok.get("m") or "")
                c_video = str(tok.get("v") or "")
        except ValueError:
            c_music = continuation

    half = max(6, (limit + 1) // 2)
    res_m: dict[str, Any] = {"items": [], "continuation": "", "error": ""}
    res_v: dict[str, Any] = {"items": [], "continuation": "", "error": ""}

    def _run_m() -> None:
        if not continuation or c_music:
            res_m.update(search_songs(query=query, continuation=c_music, limit=half, timeout_s=timeout_s))

    def _run_v() -> None:
        if not continuation or c_video:
            res_v.update(search_youtube_videos(query=query, continuation=c_video, limit=half, timeout_s=timeout_s))

    t1 = threading.Thread(target=_run_m, daemon=True)
    t2 = threading.Thread(target=_run_v, daemon=True)
    t1.start()
    t2.start()
    t1.join(timeout=timeout_s + 1.0)
    t2.join(timeout=timeout_s + 1.0)

    items_m = res_m.get("items") or []
    items_v = res_v.get("items") or []
    merged: list[dict[str, Any]] = []
    seen_keys: set[str] = set()
    seen_fps: set[str] = set()

    def _try_add(it: dict[str, Any]) -> bool:
        k = it["key"]
        fp = f"{_norm_fp(it.get('name', ''))}|{_norm_fp(it.get('artist', ''))}"
        if k in seen_keys or (fp != "|" and fp in seen_fps):
            return False
        seen_keys.add(k)
        if fp != "|":
            seen_fps.add(fp)
        merged.append(it)
        return True

    video_first = is_video_intent_query(query)
    idx_m = 0
    idx_v = 0
    while len(merged) < limit and (idx_m < len(items_m) or idx_v < len(items_v)):
        if video_first:
            for _ in range(2):
                if idx_v < len(items_v) and len(merged) < limit:
                    _try_add(items_v[idx_v])
                    idx_v += 1
            if idx_m < len(items_m) and len(merged) < limit:
                _try_add(items_m[idx_m])
                idx_m += 1
        else:
            if idx_m < len(items_m) and len(merged) < limit:
                _try_add(items_m[idx_m])
                idx_m += 1
            if idx_v < len(items_v) and len(merged) < limit:
                _try_add(items_v[idx_v])
                idx_v += 1

    next_m = str(res_m.get("continuation") or "")
    next_v = str(res_v.get("continuation") or "")
    next_cont = json.dumps({"m": next_m, "v": next_v}) if (next_m or next_v) else ""
    err = "" if merged else (res_m.get("error") or res_v.get("error") or "")
    return {"items": merged[:limit], "continuation": next_cont, "error": str(err)}


def browse_artist(
    browse_id: str,
    artist_name: str = "",
    limit: int = 20,
    timeout_s: float = 12.0,
) -> dict[str, Any]:
    """Browse songs for a YouTube Music artist/channel browseId (fallback to search)."""
    bid = (browse_id or "").strip()
    items: list[dict[str, Any]] = []
    seen: set[str] = set()

    if bid:
        try:
            data = _post_innertube("browse", {"browseId": bid}, timeout_s=timeout_s)
            tabs = (
                data.get("contents", {})
                .get("singleColumnBrowseResultsRenderer", {})
                .get("tabs", [])
            )
            sec_list = []
            if tabs:
                sec_list = (
                    tabs[0]
                    .get("tabRenderer", {})
                    .get("content", {})
                    .get("sectionListRenderer", {})
                    .get("contents", [])
                )
            for sec in sec_list:
                shelf = sec.get("musicShelfRenderer")
                if not isinstance(shelf, dict):
                    continue
                for raw_item in shelf.get("contents") or []:
                    parsed = parse_music_list_item(raw_item)
                    if parsed and parsed["key"] not in seen:
                        if not parsed["username"]:
                            parsed["username"] = bid
                        seen.add(parsed["key"])
                        items.append(parsed)
                        if len(items) >= limit:
                            break
        except (urllib.error.URLError, TimeoutError, OSError, ValueError):
            pass

    if artist_name and len(items) < 8:
        res = search_youtube(artist_name, mode="all", limit=limit, timeout_s=timeout_s)
        for it in res.get("items") or []:
            if it["key"] not in seen:
                seen.add(it["key"])
                items.append(it)
                if len(items) >= limit:
                    break
        if not items and res.get("error"):
            return res

    return {"items": items, "continuation": "", "error": ""}


def fetch_track_info(video_id: str, timeout_s: float = 12.0) -> dict[str, Any] | None:
    """Fetch track metadata & description via Innertube `/player` endpoint."""
    vid = (video_id or "").strip()
    if not _YT_ID_RE.match(vid):
        return None
    try:
        data = _post_innertube("player", {"videoId": vid}, timeout_s=timeout_s)
    except (urllib.error.URLError, TimeoutError, OSError, ValueError):
        return None

    vd = data.get("videoDetails")
    if not isinstance(vd, dict) or not vd.get("videoId"):
        return None

    thumbs = (vd.get("thumbnail") or {}).get("thumbnails") or []
    raw_small = str(thumbs[0].get("url", "")) if thumbs else ""
    raw_large = str(thumbs[-1].get("url", "")) if thumbs else ""

    try:
        dur = int(vd.get("lengthSeconds") or 0)
    except (TypeError, ValueError):
        dur = 0
    try:
        views = int(vd.get("viewCount") or 0)
    except (TypeError, ValueError):
        views = 0

    return {
        "source": "youtube",
        "key": f"yt:{vid}",
        "url": f"https://music.youtube.com/watch?v={vid}",
        "name": str(vd.get("title") or "Untitled Track"),
        "artist": str(vd.get("author") or "Unknown Artist"),
        "username": str(vd.get("channelId") or ""),
        "album": "",
        "artSmall": upscale_yt_thumbnail(raw_small, vid, 226),
        "artLarge": upscale_yt_thumbnail(raw_large, vid, 544),
        "duration": dur,
        "plays": views,
        "favorites": 0,
        "tags": ["YouTube Music"],
        "createdTime": "",
        "description": str(vd.get("shortDescription") or "").strip(),
    }


def parse_watch_playlist_item(entry: dict[str, Any]) -> dict[str, Any] | None:
    """Convert a YouTube Music `playlistPanelVideoRenderer` into a unified track dict."""
    if not isinstance(entry, dict):
        return None
    r = entry.get("playlistPanelVideoRenderer")
    if not isinstance(r, dict):
        wrapper = entry.get("playlistPanelVideoWrapperRenderer")
        if isinstance(wrapper, dict):
            r = (wrapper.get("primaryRenderer") or {}).get("playlistPanelVideoRenderer")
    if not isinstance(r, dict):
        return None

    vid = str(r.get("videoId") or "").strip()
    if not _YT_ID_RE.match(vid):
        return None

    title_runs = (r.get("title") or {}).get("runs") or []
    title = "".join(str(x.get("text") or "") for x in title_runs).strip()
    if not title:
        return None

    byline_runs = (
        (r.get("shortBylineText") or {}).get("runs")
        or (r.get("longBylineText") or {}).get("runs")
        or []
    )
    artist = ""
    artist_id = ""
    for run in byline_runs:
        txt = str(run.get("text") or "").strip()
        if not txt or txt in ("•", "-", "&", ","):
            continue
        if not artist:
            artist = txt
        nav = (run.get("navigationEndpoint") or {}).get("browseEndpoint") or {}
        bid = str(nav.get("browseId") or "").strip()
        if bid and not artist_id:
            artist_id = bid
            artist = txt
            break

    len_runs = (r.get("lengthText") or {}).get("runs") or []
    dur_text = "".join(str(x.get("text") or "") for x in len_runs).strip()
    dur = parse_duration_text(dur_text)

    thumbs = (r.get("thumbnail") or {}).get("thumbnails") or []
    raw_small = str(thumbs[0].get("url", "")) if thumbs else ""
    raw_large = str(thumbs[-1].get("url", "")) if thumbs else ""

    return {
        "source": "youtube",
        "key": f"yt:{vid}",
        "url": f"https://music.youtube.com/watch?v={vid}",
        "name": title,
        "artist": artist or "Unknown Artist",
        "username": artist_id,
        "album": "",
        "artSmall": upscale_yt_thumbnail(raw_small, vid, 226),
        "artLarge": upscale_yt_thumbnail(raw_large, vid, 544),
        "duration": dur,
        "plays": 0,
        "favorites": 0,
        "tags": ["YouTube Music"],
        "createdTime": "",
        "description": "",
    }


def get_watch_related(
    video_id: str,
    limit: int = 15,
    timeout_s: float = 10.0,
) -> list[dict[str, Any]]:
    """Fetch YouTube Music Radio / Up Next related tracks via Innertube `/next`."""
    vid = (video_id or "").strip()
    if not _YT_ID_RE.match(vid):
        return []
    try:
        data = _post_innertube(
            "next",
            {
                "videoId": vid,
                "playlistId": f"RDAMVM{vid}",
                "isAudioOnly": True,
                "enablePersistentPlaylistPanel": True,
            },
            timeout_s=timeout_s,
        )
    except (urllib.error.URLError, TimeoutError, OSError, ValueError):
        return []

    tabs = (
        (data.get("contents") or {})
        .get("singleColumnMusicWatchNextResultsRenderer", {})
        .get("tabbedRenderer", {})
        .get("watchNextTabbedResultsRenderer", {})
        .get("tabs", [])
    )
    panel_contents: list[dict[str, Any]] = []
    for tab in tabs:
        tr = (tab or {}).get("tabRenderer") or {}
        mqr = (tr.get("content") or {}).get("musicQueueRenderer") or {}
        ppr = (mqr.get("content") or {}).get("playlistPanelRenderer") or {}
        contents = ppr.get("contents")
        if isinstance(contents, list) and contents:
            panel_contents = contents
            break

    items: list[dict[str, Any]] = []
    seen: set[str] = {f"yt:{vid}"}
    for entry in panel_contents:
        parsed = parse_watch_playlist_item(entry)
        if not parsed:
            continue
        k = parsed["key"]
        if k in seen:
            continue
        seen.add(k)
        items.append(parsed)
        if len(items) >= max(1, limit):
            break
    return items
