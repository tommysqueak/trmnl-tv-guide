import requests
import xml.etree.ElementTree as ET
from datetime import datetime, timezone

EPG_URL = "https://raw.githubusercontent.com/dp247/Freeview-EPG/refs/heads/master/epg.xml"
CHANNEL_IDS = ["BBCOneLondonHD.uk", "ITV1HD.uk", "Channel4London.uk", "5.uk"]
CHANNEL_NAME_MAP = {
    "BBC Four HD": "BBC Four",
    "BBC One East HD": "BBC One",
    "BBC One North West HD": "BBC One",
    "ITV1 Central (West) HD": "ITV",
}
FMT = "%Y%m%d%H%M%S %z"


class ChunkStream:
    def __init__(self, chunks):
        self.chunks = chunks

    def read(self, size=-1):
        return next(self.chunks, b"")


def followed_queries(input):
    values = input.get("trmnl", {}).get("plugin_settings", {}).get("custom_fields_values", {})
    queries, seen = [], set()
    for name in values.get("programmes", "").split(","):
        name = name.strip()
        if name and name.lower() not in seen:
            seen.add(name.lower())
            queries.append(name)
    return queries


def now_and_next(programmes, now):
    upcoming = [p for p in programmes if p["stop"] > now]
    airing = [p for p in upcoming if p["start"] <= now]
    now_p = airing[-1] if airing else None
    next_ps = [p for p in upcoming if p["start"] > now][:2]
    return now_p, next_ps


def to_entry(p):
    return {"title": p["title"], "start": p["start"].isoformat(), "end": p["stop"].isoformat()}


def record_match(matches, title, start, stop, channel):
    lowered = title.lower()
    for q, hit in matches.items():
        if q in lowered and (hit is None or start < hit[0]):
            matches[q] = (start, stop, title, channel)


def run(input):
    queries = followed_queries(input)
    matches = {q.lower(): None for q in queries}
    try:
        resp = requests.get(EPG_URL, stream=True, timeout=8)
        resp.raise_for_status()
        now = datetime.now(timezone.utc)
        programmes = {cid: [] for cid in CHANNEL_IDS}
        names = {}
        for _, el in ET.iterparse(ChunkStream(resp.iter_content(64 * 1024)), events=("end",)):
            if el.tag == "channel":
                names[el.get("id")] = el.findtext("display-name")
            elif el.tag == "programme":
                channel = el.get("channel")
                title = el.findtext("title")
                if channel in programmes:
                    programmes[channel].append({
                        "title": title,
                        "start": datetime.strptime(el.get("start"), FMT),
                        "stop": datetime.strptime(el.get("stop"), FMT),
                    })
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
    for cid in CHANNEL_IDS:
        now_p, next_ps = now_and_next(programmes[cid], now)
        channels.append({
            "name": CHANNEL_NAME_MAP.get(names[cid], names[cid]),
            "now": to_entry(now_p) if now_p else None,
            "next": [to_entry(p) for p in next_ps],
        })

    followed = []
    for q in queries:
        hit = matches[q.lower()]
        if hit:
            start, stop, title, channel = hit
            followed.append({
                "query": q, "title": title, "channel": names.get(channel),
                "start": start.isoformat(), "end": stop.isoformat(),
            })
        else:
            followed.append({"query": q, "title": None, "channel": None, "start": None, "end": None})
    return {"channels": channels, "followed": followed}
