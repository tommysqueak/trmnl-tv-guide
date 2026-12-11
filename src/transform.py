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


def now_and_next(programmes, now):
    upcoming = [p for p in programmes if p["stop"] > now]
    airing = [p for p in upcoming if p["start"] <= now]
    now_p = airing[-1] if airing else None
    next_ps = [p for p in upcoming if p["start"] > now][:2]
    return now_p, next_ps


def to_entry(p):
    return {"title": p["title"], "start": p["start"].isoformat(), "end": p["stop"].isoformat()}


def run(input):
    try:
        resp = requests.get(EPG_URL, stream=True, timeout=8)
        resp.raise_for_status()
        now = datetime.now(timezone.utc)
        programmes = {cid: [] for cid in CHANNEL_IDS}
        names = {}
        for _, el in ET.iterparse(ChunkStream(resp.iter_content(64 * 1024)), events=("end",)):
            if el.tag == "channel" and el.get("id") in CHANNEL_IDS:
                names[el.get("id")] = el.findtext("display-name")
            elif el.tag == "programme" and el.get("channel") in programmes:
                programmes[el.get("channel")].append({
                    "title": el.findtext("title"),
                    "start": datetime.strptime(el.get("start"), FMT),
                    "stop": datetime.strptime(el.get("stop"), FMT),
                })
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
    return {"channels": channels}
