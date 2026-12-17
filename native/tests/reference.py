"""Generate private differential fixtures outside the repository. Never edit the source profile."""
import json
import math
from pathlib import Path
import shutil
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[2]))
from ponieshell import bar_model, motion, store, colors
from ponieshell.backend import desktop
from ponieshell.backend.spectrum import Spectrum
from copy import deepcopy

source, output = map(Path, sys.argv[1:])
output.mkdir(exist_ok=False)
expected = {}
for name in ("copy", "empty", "invalid", "custom"):
    root = output / name
    if name != "empty":
        shutil.copytree(source, root)
    if name == "invalid":
        (root / "bar.json").write_text("{")
        (root / "desktop.json").write_text("[]")
    if name == "custom":
        for file, obj in {
            "windows-overrides": {"details": {"k": 3}, "animation_fps": 0, "shortcuts": {"x": ""}},
            "desktop": {"dock": {"enabled": False, "gap": 0, "apps": [1]}, "icons": None},
            "hypr": {"anim": "bad"},
            "sfx": {"volume": 0, "enabled": False, "pack": "bad"},
            "minimal": {"width": "20", "frame": "bad", "solid": False},
            "shadows": {"size": -1, "strength": 0},
            "settings-app": {"appearance": {"unused": 4}, "bounce": 0, "stars": False},
        }.items():
            (root / (file + ".json")).write_text(json.dumps(obj))
    # Both implementations get the identical initial state, including missing files.
    oracle = output / ("oracle-" + name)
    if root.exists():
        shutil.copytree(root, oracle)
    expected[name] = store.ProfileStore(rice_dir=oracle).load_all()
expected["motions"] = []
for style in [*motion.MOTION, *motion.OLD_STYLES, [], "unknown"]:
    for speed in [0, 50, 75, 99.5, 100, 100.5, 125, 170, 200, 300]:
        for enabled in (True, False):
            value = {"anim": dict(style=style, speed=speed, enabled=enabled)}
            expected["motions"].append([value, motion.panel_motion(value)])
expected["bars"] = []
for key in bar_model.BAR_DEFAULTS:
    for value in [False, True, 0, 1, 0.555, 100, None, "google", "10", "unknown"]:
        row = {key: value, "foreign": 0}
        expected["bars"].append([row, bar_model.normalize_bar_config(row)])
def palette(data):
    return {k:v.to_css() for k,v in vars(data).items() if isinstance(v, colors.RGBA)}

expected["colors"] = []
for seed in [row[4] for row in colors.COLOR_SCHEMES] + ["#ffffff", "#000000", "bad"]:
    oracle = colors.compute_m3(seed)
    expected["colors"].append([seed, palette(oracle), colors.look_accent_hi(seed).to_hex(),
        {t:palette(colors.compute_npal(seed,t,.74,.81,False,True))
         for t in ["black","slate","graphite","white","tinted","shell"]},
        colors.logo_palette("moon","theme",oracle.primary)])
expected["widgets"] = []
base = {"clock":{"font":"bebas","x":0}, "widgets":{"usercard":{"unknown":42},"foreign":{"x":20}}}
for wid in ["clock", *desktop.WIDGETS]:
    for args in [["widget",wid,"on"], ["geom",wid,"-40","5.5","6","13","9000"],
                 ["wset",wid,"bg","0"], ["wset",wid,"opacity","0"], ["reset-widget",wid]]:
        expected["widgets"].append([base,args,desktop.widget_change(deepcopy(base),args)])
for args in [["reset-pos"], ["widgets-fps","0"], ["widgets-fps","650"], ["auto-hide","off"],
             ["edit","on"], ["widgets-opacity","0.01"], ["clock","style","digital"],
             ["wset","focus","focus","0"], ["wset","visualizer","gain","1.4"]]:
    expected["widgets"].append([base,args,desktop.widget_change(deepcopy(base),args)])
# Round-trip options against the complete desktop-set vocabulary, including
# rejection when an option belongs to a different widget.
def widget_case(cfg, args):
    try:
        change = desktop.widget_change(deepcopy(cfg), args)
    except (IndexError, TypeError, ValueError):
        change = None
    expected["widgets"].append([cfg, args, change])
    return {**cfg, **change} if change is not None else cfg


for wid in ["clock", *desktop.WIDGETS]:
    cfg = {"clock": {}, "widgets": {"foreign": {"enabled": False, "x": 17}}}
    switch = ["clock", "enabled"] if wid == "clock" else ["widget", wid]
    cfg = widget_case(cfg, switch + ["on"])
    cfg = widget_case(cfg, ["geom", wid, "0", "1", "-", "200", "96"])
    for key, values in {
        "style": desktop.STYLES.get(wid, []),
        "color": desktop.COLORS.get(wid, []),
        "font": list(desktop.FONTS) if wid == "clock" else [],
        "metric": desktop.METRICS if wid == "gauge" else [],
        "focus": ["0", "25", "180"],
        "opacity": ["0.65", "0.81", "0.125"],
        "scale": ["0.25", "1.2345", "2.75"],
        "bg": ["1", "0"],
        "flip": ["true", "false", "yes", "0"],
        **desktop.VIZ,
    }.items():
        for value in [*values, "invalid"]:
            cfg = widget_case(cfg, ["wset", wid, key, value])
    cfg = widget_case(cfg, ["reset-widget", wid])
    cfg = widget_case(cfg, switch + ["off"])
    widget_case(cfg, switch + ["on"])
widget_case(base, ["widget", "unknown", "on"])
widget_case(base, ["geom"])
widget_case(base, ["clock", "enabled"])
widget_case(base, ["edit"])

from ponieshell.backend.komorebi_wm import parse_komorebi_state, overview_layout, compute_max_ws

expected["wm"] = []
for mode in range(8):
    for count in (1, 4, 21):
        rect = dict(left=-3900, top=-50, right=800, bottom=600)
        win = dict(hwnd=23, title="Ứng dụng", exe="app.exe", rect=rect)
        stack = {"windows": {"elements": [dict(win, hwnd=1), win], "focused": 1}}
        space = dict(containers=dict(elements=[stack] if mode & 1 else [], focused=0),
                     latest_layout=[dict(rect, left=5800)], layer="Floating" if mode & 2 else "Tiling",
                     floating_windows=[dict(win, hwnd=7)] if mode == 2 else
                     dict(elements=[dict(win, hwnd=9)] if mode & 2 else [], focused=0),
                     maximized_window=win if mode == 7 else None, monocle_container=stack if mode == 4 else None)
        empty = {"containers": {"elements": [], "focused": 0}}
        mon = dict(size=dict(left=-3840, top=-100, right=3840, bottom=2160),
                   workspaces=dict(focused=count-1, elements=[empty]*(count-1)+[space]))
        for idx in (-1, 0, 3):
            data = dict(monitors=dict(focused=idx, elements=[mon]))
            state = parse_komorebi_state(data)
            highest = compute_max_ws(3, state["focused_id"], state["occupied"])
            expected["wm"].append([data, state, highest, overview_layout(mon)])
(output / "expected.json").write_text(json.dumps(expected), encoding="utf-8")
# Known PCM only. Match byte-for-byte with the Rust FFT before replaying these
# bands to VizWidget. No loopback capture or playback is involved.
streams = []
for rate in (8000, 44100, 48000, 96000):
    fft = Spectrum(rate)
    packets = []
    phase = 0
    for index in range(240 if rate == 48000 else 32):
        count = (0, 3072, 1, 2048)[index] if index < 4 else rate // 240
        frequency = min(rate * .45, 75 * 2 ** ((index % 96) / 14))
        samples = []
        for _ in range(count):
            phase += 2 * math.pi * frequency / rate
            samples.append(0 if index in (1, 16) else round(15000 * math.sin(phase) + 7000 * math.sin(phase * .5)))
        fft.push(samples)
        packets.append([samples, fft.levels()])
    streams.append([rate, packets])
(output / "spectrum.json").write_text(json.dumps(streams), encoding="utf-8")
print(len(expected["motions"]), len(expected["bars"]), len(expected["widgets"]))
