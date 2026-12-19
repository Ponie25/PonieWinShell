"""Rebuild the Windows assets offline. Python and PyQt6 are build tools only.
Usage: python native/tools/cursors.py PATH_TO_PonieShadowShell_f311fd2 DOWNLOAD_DIR
The download names below refer to bin/rice-cursor PACKS and BIBATA_URL.
"""
import configparser
import gzip
import hashlib
import io
import json
from pathlib import Path
import re
import runpy
import struct
import sys
import tarfile
import tempfile
import zipfile

from PyQt6.QtCore import Qt
from PyQt6.QtGui import QImage, QPainter
from PyQt6.QtSvg import QSvgRenderer

native = Path(__file__).resolve().parents[1]
source, downloads = map(Path, sys.argv[1:])
rice = runpy.run_path(str(source / "bin/rice-cursor"))
assets = native / "cursors"
icons = native.parent / "ponieshell/qml/settings/cursors"
licenses = native / "tools/licenses"
for directory in (assets, icons, licenses):
    directory.mkdir(parents=True, exist_ok=True)

pins = {
    "Ice.tar.xz": "a68cae60c4dc706350e194ebc91c5fe48bc7bc9d59e119555834a2a7ee5078ef",
    "Classic.pack": "7d3495864e5bbef02f5e77de760b2905903b63c71495a78ef6306d19a3b556d8",
    "dark.pack": "a4d976491bdb1b1311b2de88327cad3f1c66c2d9da896e0c56362a660c802585",
    "mauve.pack": "971e113a49de65529b3b706ce8529c1c80f22b2828b9c2f4732b3363fb69fcbb",
    "phinger.pack": "46d4cfc30a38c19cada3339027b5a78f7b0bf74f3220eba7001c4fdd9d5a6e56",
    "rose.pack": "5f056147bb7bfb27454d37b405c67e5936d52df3b24b0f7e07a940a68a5346fa",
}
# OEM cursor IDs supported by SetSystemCursor. Unavailable Hyprcursor roles
# fall back to the same Bibata theme as rice-cursor.xfallback.
roles = {
    32512: rice["ROLES"]["default"], 32513: rice["ROLES"]["text"],
    32514: rice["ROLES"]["wait"], 32515: ["crosshair", "cross"],
    32516: ["up_arrow", "up-arrow", "sb_up_arrow", "center_ptr"],
    32642: ["nwse-resize", "size_fdiag", "bd_double_arrow"],
    32643: ["nesw-resize", "size_bdiag", "fd_double_arrow"],
    32644: ["ew-resize", "size_hor", "sb_h_double_arrow"],
    32645: ["ns-resize", "size_ver", "sb_v_double_arrow"],
    32646: ["move", "fleur", "size_all", "all-scroll"],
    32648: ["not-allowed", "forbidden", "crossed_circle"],
    32649: rice["ROLES"]["pointer"], 32650: ["progress", "left_ptr_watch", "half-busy"],
}


def xframes(data, size):
    # bin/rice-cursor read_xcursor, retaining hotspot, delay and all frames.
    offset, _, count = struct.unpack_from("<3I", data, 4)
    images = [struct.unpack_from("<3I", data, offset + i * 12) for i in range(count)]
    images = [(s, p) for t, s, p in images if t == 0xFFFD0002]
    nearest = min(images, key=lambda t: (abs(t[0] - size), t[1]))[0]
    for s, p in images:
        if s != nearest:
            continue
        w, h, x, y, delay = struct.unpack_from("<5I", data, p + 16)
        pixels = data[p + 36:p + 36 + w * h * 4]
        im = QImage(pixels, w, h, QImage.Format.Format_ARGB32_Premultiplied)
        yield (im.scaled(size, size, Qt.AspectRatioMode.IgnoreAspectRatio,
                         Qt.TransformationMode.SmoothTransformation),
               x / w, y / h, delay)


def svgframe(path, size):
    meta = rice["hlc_meta"](path)
    x, y = [float(re.search(r"hotspot_" + axis + r"\s*=\s*([\d.]+)", meta)[1]) for axis in "xy"]
    svg = QSvgRenderer(rice["hlc_image"](path)[1])
    if not svg.isValid():
        raise ValueError(path)
    im = QImage(size, size, QImage.Format.Format_ARGB32_Premultiplied)
    im.fill(0)
    painter = QPainter(im)
    svg.render(painter)
    painter.end()
    yield im, x, y, 0


def cursor(im, x, y):
    n = im.width()
    dib = im.convertToFormat(QImage.Format.Format_ARGB32).flipped(Qt.Orientation.Vertical)
    pixels = dib.constBits().asstring(dib.sizeInBytes())
    mask = bytes(((n + 31) // 32) * 4 * n)
    header = struct.pack("<IIIHH6I", 40, n, n * 2, 1, 32, 0, len(pixels), 0, 0, 0, 0)
    body = header + pixels + mask
    return struct.pack("<HHHBBHHHII", 0, 2, 1, n, n, 0, min(n-1, round(n*x)),
                       min(n-1, round(n*y)), len(body), 22) + body


def chunk(key, data):
    return key + struct.pack("<I", len(data)) + data + bytes(len(data) % 2)


def encode(frames):
    curs, rates = [], []
    for im, x, y, delay in frames:
        curs.append(cursor(im, x, y))
        rates.append(max(1, round(delay * 60 / 1000)))
    count = len(curs)
    if count == 1:
        return "cur", curs[0]
    header = struct.pack("<9I", 36, count, count, 0, 0, 0, 0, rates[0], 1)
    body = chunk(b"anih", header) + chunk(b"rate", struct.pack(f"<{count}I", *rates))
    body += chunk(b"LIST", b"fram" + b"".join(chunk(b"icon", c) for c in curs))
    return "ani", chunk(b"RIFF", b"ACON" + body)


def add(archive, name, data):
    info = tarfile.TarInfo(name)
    info.size = len(data)
    archive.addfile(info, io.BytesIO(data))


def make(theme, title, shapes, fallback):
    print(theme, [k for k, names in roles.items() if not any(n in shapes for n in names)], flush=True)
    out = icons / theme
    out.mkdir(exist_ok=True)
    preview = {}
    for key, names in rice["ROLES"].items():
        item = next((table[n] for table in (shapes, fallback) for n in names if n in table), None)
        if not item:
            continue
        if isinstance(item, Path):
            ext, data = rice["hlc_image"](item)
            (out / f"{key}.{ext}").write_bytes(data)
        else:
            ext = "png"
            with tempfile.TemporaryDirectory() as tmp:
                path = Path(tmp) / key
                path.write_bytes(item)
                rice["write_png"](out / f"{key}.png", *rice["read_xcursor"](path))
        preview[key] = f"cursors/{theme}/{key}.{ext}"
    # One compressed archive per slider stop. Only the selected size is inflated.
    with tarfile.open(assets / (theme + ".tar"), "w") as archive:
        for size in range(16, 65, 2):
            buf = io.BytesIO()
            with tarfile.open(fileobj=buf, mode="w") as files:
                for role, names in roles.items():
                    item = next(table[n] for table in (shapes, fallback) for n in names if n in table)
                    ext, data = encode(svgframe(item, size) if isinstance(item, Path) else xframes(item, size))
                    add(files, f"{role}.{ext}", data)
            add(archive, str(size), gzip.compress(buf.getvalue(), compresslevel=6, mtime=0))
    return dict(id=theme, name=title, preview=preview)


themes = []
parents = {}
fallback = {}
for filename, sha in pins.items():
    path = downloads / filename
    if hashlib.sha256(path.read_bytes()).hexdigest() != sha:
        raise ValueError(filename)
    if filename == "rose.pack":
        with tempfile.TemporaryDirectory() as tmp, zipfile.ZipFile(path) as z:
            for f in z.namelist():
                if f.endswith(".hlc"):
                    (Path(tmp) / Path(f).name).write_bytes(z.read(f))
                if f.endswith("/LICENSE"):
                    (licenses / "Rose-Pine.txt").write_bytes(z.read(f))
            themes.append(make("rose-pine-hyprcursor", "Rose Pine Hyprcursor", {k: Path(v) for k, v in rice["hlc_shapes"](tmp).items()}, fallback))
        continue
    zipped = zipfile.is_zipfile(path)
    with zipfile.ZipFile(path) if zipped else tarfile.open(path) as z:
        files = z.namelist() if zipped else z.getnames()
        read = z.read if zipped else lambda name: z.extractfile(name).read()
        for idx in (f for f in files if f.endswith("/index.theme")):
            root = idx.removesuffix("/index.theme")
            theme = Path(root).name
            cp = configparser.ConfigParser(interpolation=None, strict=False)
            cp.read_string(read(idx).decode())
            title = cp.get("Icon Theme", "Name").replace("-", " ").replace("_", " ")
            if zipped:
                (licenses / "Catppuccin.txt").write_bytes(read(root + "/LICENSE"))
            shapes = {}
            wanted = {name for names in [*roles.values(), *rice["ROLES"].values()] for name in names}
            for name in wanted:
                key = root + "/cursors/" + name
                if key in files:
                    data = read(key)
                    if not data.startswith(b"Xcur"):  # ZIP symbolic link
                        data = read(root + "/cursors/" + data.decode())
                    if data.startswith(b"Xcur"):
                        shapes[name] = data
            parent = cp.get("Icon Theme", "Inherits", fallback="")
            if parent in parents:
                shapes = parents[parent] | shapes
            if theme.startswith("phinger-"):
                parents[theme] = shapes
            if not fallback:
                fallback = shapes
            themes.append(make(theme, title, shapes, fallback))

themes.sort(key=lambda t: (not t["id"].lower().startswith("bibata"), t["name"].lower()))
(assets / "themes.json").write_text(json.dumps(themes, indent=2) + "\n", encoding="utf8")

packs = []
for item in rice["PACKS"]:
    prefix = {"rose-pine": "rose-pine-", "phinger": "phinger-",
              "catppuccin-dark": "catppuccin-mocha-dark-",
              "catppuccin-mauve": "catppuccin-mocha-mauve-"}[item["id"]]
    names = [t["id"] for t in themes if t["id"].startswith(prefix)]
    if not names:
        raise ValueError(item["id"])
    packs.append(dict(name=item["name"], themes=names))
(assets / "packs.json").write_text(json.dumps(packs, indent=2) + "\n", encoding="utf8")
