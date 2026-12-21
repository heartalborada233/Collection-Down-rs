"""Assemble only known deliverables from separate download-artifact directories."""
import hashlib
import json
import re
import shutil
import sys
from pathlib import Path

GUI = {
    "windows-x64": ("windows-x64.zip",),
    "windows-arm64": ("windows-arm64.zip",),
    "macos": ("macos-universal.zip",),
    "android": ("android-arm64.apk", "android-x64.apk"),
    "ios": ("ios-arm64-unsigned.zip", "ios-simulator.zip"),
    **{f"linux-{arch}": (f"linux-{arch}.tar.gz", f"linux-{arch}.AppImage")
       for arch in ("x64", "arm64")},
}
TUI = ("windows-x64", "windows-arm64", "macos-x64", "macos-arm64",
       "linux-x64-gnu", "linux-x64-musl", "linux-arm64-gnu", "linux-arm64-musl",
       "android-termux-arm64")


def expected(gui_version, tui_version):
    for artifact, suffixes in GUI.items():
        for suffix in suffixes:
            yield artifact, f"Collection-Down-{gui_version}-{suffix}"
    for target in TUI:
        ext = "zip" if target.startswith("windows-") else "tar.gz"
        yield f"tui-{target}", f"Collection-Down-{tui_version}-tui-{target}.{ext}"


def collect(source, dest, gui_version, tui_version):
    files = []
    sums = []
    for artifact, name in expected(gui_version, tui_version):
        path = source / artifact / name
        if not path.is_file() or not path.stat().st_size:
            raise ValueError(f"Missing or empty: {path}")
        with path.open("rb") as f:
            digest = hashlib.file_digest(f, "sha256").hexdigest()
        checksum = f"{digest}  {name}"
        if artifact.startswith("windows-") or artifact == "android":
            sidecar = path.with_name(name + ".sha256")
            if sidecar.read_text(encoding="ascii").strip() != checksum:
                raise ValueError(f"Checksum mismatch: {path}")
            files.append(sidecar)
        if artifact.startswith("windows-"):
            report = json.loads(path.with_name(name + ".verified.json").read_text())
            if (report.get("sha256") != digest or report.get("arch") != artifact[8:]
                    or report.get("d3d11") is not True or report.get("software") is not True):
                raise ValueError(f"Playback not verified for this ZIP: {path}")
        files.append(path)
        sums.append(checksum)
    # Never mix an old release or workflow diagnostics into the draft.
    dest.mkdir()
    for path in files:
        shutil.copyfile(path, dest / path.name)
    (dest / "SHA256SUMS").write_text("\n".join(sorted(sums)) + "\n", encoding="ascii")


if __name__ == "__main__":
    import tomllib
    app = Path("app/pubspec.yaml").read_text()
    gui = re.search(r"^version:\s+([0-9.]+)", app, re.M)[1]
    tui = tomllib.loads(Path("crates/tui/Cargo.toml").read_text())["package"]["version"]
    collect(Path(sys.argv[1]), Path(sys.argv[2]), gui, tui)
