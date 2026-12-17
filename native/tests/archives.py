"""Verify Python → Rust → Python archives under a fresh temporary profile."""
import io
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tarfile
import tempfile
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[2]))
from ponieshell.backend.profiles import Profiles

with tempfile.TemporaryDirectory() as tmp:
    root = Path(tmp)
    rice = root / "native"
    shutil.copytree(sys.argv[1], rice)
    backend = Profiles(None, rice)
    (rice / "note.txt").write_text("Python")
    with patch("ponieshell.backend.wallpapers.current", return_value=""):
        backend._run("save", "Python")
    (rice / "note.txt").write_text("before")
    for name, entry in {"badpath":"../outside","badjson":"bad.json","duplicate":"EARLY.txt",
                        "junction":"C:/bad","reserved":"aux.txt","cache":".cache/bad","link":"badlink"}.items():
        with tarfile.open(backend._path(name), "w:gz") as tar:
            for key, content in [("backup.json", json.dumps({"app":"DarkShadow's Shell","format":1}).encode()),
                                 ("home/.config/rice/early.txt", b"wrong"),
                                 ("home/.config/rice/" + entry, b"{")]:
                info = tarfile.TarInfo(key)
                if key.endswith("badlink"):
                    info.type = tarfile.SYMTYPE
                    info.linkname = "../outside"
                else:
                    info.size = len(content)
                tar.addfile(info,io.BytesIO(content))
    subprocess.run(["cargo", "test", "--locked", "--test", "archives", "exchange", "--", "--ignored"],
                   env=dict(os.environ,PONIE_ARCHIVES=tmp),check=True)
    (rice / "note.txt").write_text("after")
    backend._use("Rust", "")
    assert (rice / "note.txt").read_text() == "Rust"
    print("Python -> Rust -> Python PASS")
