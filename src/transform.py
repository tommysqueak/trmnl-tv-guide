import re
import xml.etree.ElementTree as ET
from datetime import UTC, datetime

import requests

EPG_URL = (
    "https://raw.githubusercontent.com/dp247/Freeview-EPG/refs/heads/master/epg.xml"
)
FMT = "%Y%m%d%H%M%S %z"


class ChunkStream:
    def __init__(self, chunks):
        self.chunks = chunks

    def read(self, size=-1):
        return next(self.chunks, b"")


def field_names(input, field):
    values = (
        input.get("trmnl", {})
        .get("plugin_settings", {})
        .get("custom_fields_values", {})
    )
    names, seen = [], set()
    for name in values.get(field, "").split(","):
        name = name.strip()
        if name and name.lower() not in seen:
            seen.add(name.lower())
            names.append(name)
    return names


def slug(name):
    return re.sub(r"[^a-z0-9]", "", name.lower())


def now_and_next(programmes, now):
    upcoming = [p for p in programmes if p["stop"] > now]
    airing = [p for p in upcoming if p["start"] <= now]
    now_p = airing[-1] if airing else None
    next_ps = [p for p in upcoming if p["start"] > now][:2]
    return now_p, next_ps


def to_entry(p):
    return {
        "title": p["title"],
        "start": p["start"].isoformat(),
        "end": p["stop"].isoformat(),
    }


def record_match(matches, title, start, stop, channel):
    lowered = title.lower()
    for q, hit in matches.items():
        if q in lowered and (hit is None or start < hit[0]):
            matches[q] = (start, stop, title, channel)


def run(input):
    queries = field_names(input, "programmes")
    chosen = field_names(input, "channels")
    matches = {q.lower(): None for q in queries}
    wanted = {slug(name): None for name in chosen if slug(name)}
    try:
        resp = requests.get(EPG_URL, stream=True, timeout=8)
        resp.raise_for_status()
        now = datetime.now(UTC)
        programmes = {}
        orphans = {}
        id_slugs = {}
        names = {}
        for _, el in ET.iterparse(
            ChunkStream(resp.iter_content(64 * 1024)), events=("end",)
        ):
            if el.tag == "channel":
                cid = el.get("id")
                display = el.findtext("display-name")
                names[cid] = display
                epg = slug(display or "")
                if epg:
                    for key, hit in wanted.items():
                        if hit is None and epg.startswith(key):
                            wanted[key] = cid
                            programmes.setdefault(cid, [])
            elif el.tag == "programme":
                channel = el.get("channel")
                title = el.findtext("title")
                if channel in programmes:
                    programmes[channel].append(
                        {
                            "title": title,
                            "start": datetime.strptime(el.get("start"), FMT),
                            "stop": datetime.strptime(el.get("stop"), FMT),
                        }
                    )
                else:
                    id_slug = id_slugs.get(channel)
                    if id_slug is None:
                        id_slug = id_slugs[channel] = slug(channel or "")
                    if id_slug:
                        for key in wanted:
                            if id_slug.startswith(key):
                                orphans.setdefault(key, []).append(
                                    (title, el.get("start"), el.get("stop"))
                                )
                if title and matches:
                    start = datetime.strptime(el.get("start"), FMT)
                    stop = datetime.strptime(el.get("stop"), FMT)
                    if stop > now:
                        record_match(matches, title, start, stop, channel)
            if el.tag in ("channel", "programme"):
                el.clear()
    except (requests.RequestException, ET.ParseError):
        return {"channels": [], "error": "epg_unavailable"}

    channels = []
    for name in chosen:
        key = slug(name)
        cid = wanted.get(key)
        if cid is None:
            channels.append(
                {"name": name, "unavailable": True, "now": None, "next": []}
            )
            continue
        entries = programmes.get(cid, [])
        if not entries and orphans.get(key):
            entries = [
                {
                    "title": title,
                    "start": datetime.strptime(start, FMT),
                    "stop": datetime.strptime(stop, FMT),
                }
                for title, start, stop in orphans[key]
            ]
        now_p, next_ps = now_and_next(entries, now)
        channels.append(
            {
                "name": names[cid],
                "now": to_entry(now_p) if now_p else None,
                "next": [to_entry(p) for p in next_ps],
            }
        )

    followed = []
    for q in queries:
        hit = matches[q.lower()]
        if hit:
            start, stop, title, channel = hit
            followed.append(
                {
                    "query": q,
                    "title": title,
                    "channel": names.get(channel),
                    "start": start.isoformat(),
                    "end": stop.isoformat(),
                }
            )
        else:
            followed.append(
                {"query": q, "title": None, "channel": None, "start": None, "end": None}
            )
    return {"channels": channels, "followed": followed}
