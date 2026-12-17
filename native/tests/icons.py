"""Compare entire icon caches produced by matching isolated Launcher runs."""
from pathlib import Path
import sys

from PyQt6.QtGui import QImage


def compare(reference, native):
    # Use the actual PNGs written by each application. Asking the Windows shell
    # again in a third process can yield a different raster for the same file.
    expected = {p.name for p in reference.glob("*.png")}
    actual = {p.name for p in native.glob("*.png")}
    if not expected or expected != actual:
        raise AssertionError(f"Cache inventory differs or is empty: {expected ^ actual}")
    different = []
    pixels = 0
    for name in sorted(expected):
        a, b = (QImage(str(root / name)).convertToFormat(QImage.Format.Format_ARGB32)
                for root in (reference, native))
        if a.isNull() or b.isNull() or a != b:
            different.append(name)
        pixels += a.width() * a.height()
    print(len(expected), "icons,", pixels, "pixels,", len(different), "different")
    if different:
        raise AssertionError(different)


if __name__ == "__main__":
    if len(sys.argv) != 3:
        raise SystemExit("icons.py PYTHON_TEST_HOME NATIVE_TEST_HOME")
    compare(*(Path(p) / ".cache" / "rice" / "launcher-icons" for p in sys.argv[1:]))
