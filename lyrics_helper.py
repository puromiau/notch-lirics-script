import asyncio
import colorsys
import io
import json
import re
import threading
import urllib.parse
import urllib.request
from datetime import datetime, timezone
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

from PIL import Image, ImageDraw, ImageOps
from winsdk.windows.media.control import (
    GlobalSystemMediaTransportControlsSessionManager as Manager,
    GlobalSystemMediaTransportControlsSessionPlaybackStatus as Status,
)
from winsdk.windows.storage.streams import Buffer, DataReader, InputStreamOptions

state = {
    "active": False,
    "title": "",
    "artist": "",
    "playing": False,
    "position": 0.0,
    "duration": 0.0,
    "cover": 0,
    "rev": 0,
}
track = {
    "cover": 0,
    "rev": 0,
    "lines": [],
    "status": "loading",
    "hasCover": False,
    "coverRev": 0,
    "pixels": "",
    "accent": "",
}
cover_blob = {"data": b""}
lyric_cache = {}
cover_cache = {}
icons = {}
lock = threading.Lock()
loop = None
manager = None
bg_tasks = set()


def bump():
    state["rev"] += 1
    track["rev"] = state["rev"]


def clean(title, artist):
    title = re.sub(r"[\(\[].*?[\)\]]", "", title)
    title = re.sub(r"(?i)\b(official|video|audio|lyrics?|hd|4k|mv|visualizer)\b", "", title)
    if " - " in title:
        a, t = title.split(" - ", 1)
        return a.strip(), t.strip()
    artist = re.sub(r"(?i)\s*-\s*topic$|vevo$", "", artist).strip()
    return artist, title.strip()


def parse_lrc(text):
    out = []
    for line in text.splitlines():
        m = re.match(r"\[(\d+):(\d+(?:\.\d+)?)\](.*)", line)
        if m:
            out.append([int(m.group(1)) * 60 + float(m.group(2)), m.group(3).strip()])
    return out


def fetch_lyrics(title, artist, duration):
    key = (title, artist)
    if key in lyric_cache:
        return lyric_cache[key]
    a, t = clean(title, artist)
    lines = []
    try:
        q = urllib.parse.quote(f"{a} {t}")
        req = urllib.request.Request(
            f"https://lrclib.net/api/search?q={q}",
            headers={"User-Agent": "notch-lyrics-helper"},
        )
        with urllib.request.urlopen(req, timeout=8) as r:
            items = [i for i in json.load(r) if i.get("syncedLyrics")]
        if items:
            if duration > 0:
                items.sort(key=lambda i: abs((i.get("duration") or 0) - duration))
            lines = parse_lrc(items[0]["syncedLyrics"])
    except Exception:
        pass
    lyric_cache[key] = lines
    return lines


def accent_from(img):
    small = img.resize((16, 16))
    raw = small.tobytes()
    buckets = {}
    for i in range(0, len(raw), 3):
        r, g, b = raw[i], raw[i + 1], raw[i + 2]
        h, s, v = colorsys.rgb_to_hsv(r / 255, g / 255, b / 255)
        if v < 0.2:
            continue
        w = s * s * (0.4 + v)
        k = int(h * 12) % 12
        e = buckets.setdefault(k, [0.0, 0.0, 0.0, 0.0])
        e[0] += w
        e[1] += r * w
        e[2] += g * w
        e[3] += b * w
    if not buckets:
        return "ebebf0"
    best = max(buckets.values(), key=lambda e: e[0])
    if best[0] < 0.6:
        return "ebebf0"
    r, g, b = best[1] / best[0], best[2] / best[0], best[3] / best[0]
    h, s, v = colorsys.rgb_to_hsv(r / 255, g / 255, b / 255)
    v = max(v, 0.85)
    s = min(max(s, 0.35), 0.85)
    r, g, b = colorsys.hsv_to_rgb(h, s, v)
    return f"{int(r * 255):02x}{int(g * 255):02x}{int(b * 255):02x}"


def process_cover(raw):
    img = Image.open(io.BytesIO(raw)).convert("RGB")
    sq = ImageOps.fit(img, (300, 300), Image.LANCZOS)
    buf = io.BytesIO()
    sq.save(buf, "JPEG", quality=88)
    pixels = sq.resize((32, 32), Image.LANCZOS).tobytes().hex()
    return buf.getvalue(), pixels, accent_from(sq)


def fetch_itunes_cover(title, artist):
    a, t = clean(title, artist)
    try:
        q = urllib.parse.quote(f"{a} {t}")
        req = urllib.request.Request(
            f"https://itunes.apple.com/search?term={q}&entity=song&limit=1",
            headers={"User-Agent": "notch-lyrics-helper"},
        )
        with urllib.request.urlopen(req, timeout=8) as r:
            results = json.load(r).get("results", [])
        if not results:
            return None
        url = results[0].get("artworkUrl100", "").replace("100x100bb", "300x300bb")
        if not url:
            return None
        img_req = urllib.request.Request(url, headers={"User-Agent": "notch-lyrics-helper"})
        with urllib.request.urlopen(img_req, timeout=8) as r:
            return process_cover(r.read())
    except Exception:
        return None


async def read_thumbnail():
    # The exact cover Windows/Chrome/Spotify already shows in the media popup
    try:
        session = manager.get_current_session()
        if session is None:
            return None
        props = await session.try_get_media_properties_async()
        ref = props.thumbnail
        if ref is None:
            return None
        stream = await ref.open_read_async()
        size = stream.size
        if not size:
            return None
        buf = Buffer(size)
        await stream.read_async(buf, size, InputStreamOptions.READ_AHEAD)
        data = bytearray(buf.length)
        DataReader.from_buffer(buf).read_bytes(data)
        return await asyncio.to_thread(process_cover, bytes(data))
    except Exception:
        return None


async def load_lyrics(ident, title, artist, dur):
    lines = await asyncio.to_thread(fetch_lyrics, title, artist, dur)
    with lock:
        if state["cover"] != ident:
            return
        track["lines"] = lines
        track["status"] = "ok" if lines else "none"
        bump()


async def load_cover(ident, title, artist):
    key = (title, artist)
    res = cover_cache.get(key)
    if res is None:
        await asyncio.sleep(0.3)
        res = await read_thumbnail()
        if res is None:
            res = await asyncio.to_thread(fetch_itunes_cover, title, artist)
        if res is not None:
            cover_cache[key] = res
    with lock:
        if state["cover"] != ident:
            return
        if res is None:
            return
        jpeg, pixels, accent = res
        cover_blob["data"] = jpeg
        track["hasCover"] = True
        track["pixels"] = pixels
        track["accent"] = accent
        track["coverRev"] += 1
        bump()


def spawn(coro):
    t = asyncio.create_task(coro)
    bg_tasks.add(t)
    t.add_done_callback(bg_tasks.discard)


def start_track(title, artist, dur):
    with lock:
        ident = state["cover"] + 1
        state["cover"] = ident
        cover_blob["data"] = b""
        track.update(
            {
                "cover": ident,
                "lines": [],
                "status": "loading",
                "hasCover": False,
                "pixels": "",
                "accent": "",
            }
        )
        track["coverRev"] += 1
        bump()
    spawn(load_lyrics(ident, title, artist, dur))
    spawn(load_cover(ident, title, artist))


async def run_cmd(action):
    try:
        s = manager.get_current_session()
        if s is None:
            return
        if action == "toggle":
            await s.try_toggle_play_pause_async()
        elif action == "next":
            await s.try_skip_next_async()
        elif action == "prev":
            await s.try_skip_previous_async()
    except Exception:
        pass


async def poll():
    global manager, loop
    loop = asyncio.get_running_loop()
    manager = await Manager.request_async()
    last = None
    while True:
        try:
            session = manager.get_current_session()
            if session is None:
                with lock:
                    state["active"] = False
                    state["playing"] = False
                    state["title"] = ""
                    state["artist"] = ""
                last = None
            else:
                props = await session.try_get_media_properties_async()
                info = session.get_playback_info()
                tl = session.get_timeline_properties()
                playing = info.playback_status == Status.PLAYING
                pos = tl.position.total_seconds()
                if playing:
                    pos += (datetime.now(timezone.utc) - tl.last_updated_time).total_seconds()
                dur = tl.end_time.total_seconds() - tl.start_time.total_seconds()
                with lock:
                    state["active"] = True
                    state["title"] = props.title
                    state["artist"] = props.artist
                    state["playing"] = playing
                    state["position"] = pos
                    state["duration"] = max(dur, 0.0)

                key = (props.title, props.artist)
                if key != last:
                    last = key
                    start_track(props.title, props.artist, dur)
        except Exception:
            pass
        await asyncio.sleep(0.1)


def make_icon(name):
    S = 4
    N = 64 * S
    W = (255, 255, 255, 255)
    CLEAR = (0, 0, 0, 0)
    im = Image.new("RGBA", (N, N), CLEAR)
    d = ImageDraw.Draw(im)

    def sc(pts):
        return [(x * S, y * S) for x, y in pts]

    def rtri(pts):
        p = sc(pts)
        d.polygon(p, fill=W)
        d.line(p + [p[0], p[1]], fill=W, width=6 * S, joint="curve")

    def rrect(box, r):
        d.rounded_rectangle([v * S for v in box], radius=r * S, fill=W)

    def build_next():
        rtri([(13, 17), (13, 47), (38, 32)])
        rrect((44, 14, 53, 50), 3)

    if name == "play":
        rtri([(22, 15), (22, 49), (50, 32)])
    elif name == "pause":
        rrect((15, 12, 28, 52), 5)
        rrect((36, 12, 49, 52), 5)
    elif name == "next":
        build_next()
    elif name == "prev":
        build_next()
        im = im.transpose(Image.FLIP_LEFT_RIGHT)
    elif name == "lyrics":
        rrect((8, 12, 56, 44), 11)
        d.polygon(sc([(18, 40), (18, 56), (32, 42)]), fill=W)
        for x in (20, 35):
            d.ellipse([v * S for v in (x, 21, x + 9, 30)], fill=CLEAR)
            d.polygon(sc([(x + 9, 25), (x + 9, 30), (x + 4, 36), (x + 1, 34), (x + 5, 29)]), fill=CLEAR)
    out = im.resize((64, 64), Image.LANCZOS)
    buf = io.BytesIO()
    out.save(buf, "PNG")
    return buf.getvalue()


for _n in ("play", "pause", "next", "prev", "lyrics"):
    icons[_n] = make_icon(_n)


class Handler(BaseHTTPRequestHandler):
    def reply(self, body, ctype, code=200):
        self.send_response(code)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        parsed = urllib.parse.urlparse(self.path)
        q = urllib.parse.parse_qs(parsed.query)
        if parsed.path == "/cmd":
            action = q.get("a", [""])[0]
            if action in ("toggle", "next", "prev") and loop is not None and manager is not None:
                asyncio.run_coroutine_threadsafe(run_cmd(action), loop)
            self.reply(b'{"ok":true}', "application/json")
        elif parsed.path == "/icon":
            data = icons.get(q.get("n", [""])[0], b"")
            self.reply(data, "image/png", 200 if data else 404)
        elif parsed.path == "/cover":
            with lock:
                data = cover_blob["data"]
            self.reply(data, "image/jpeg", 200 if data else 404)
        elif parsed.path == "/track":
            with lock:
                payload = dict(track)
            self.reply(json.dumps(payload).encode(), "application/json")
        else:
            with lock:
                payload = dict(state)
            self.reply(json.dumps(payload).encode(), "application/json")

    def log_message(self, *a):
        pass


threading.Thread(
    target=lambda: ThreadingHTTPServer(("127.0.0.1", 8765), Handler).serve_forever(),
    daemon=True,
).start()
asyncio.run(poll())