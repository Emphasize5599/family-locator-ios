#!/usr/bin/env python3
"""Capture fictional Android tour scenes on the dedicated family-layout-tour emulator."""
import argparse
import json
import os
import subprocess
import time
from pathlib import Path
from zipfile import ZipFile

from tour_gallery import gallery

SCENES = (
    "friend", "friend-status", "friend-long-name", "friend-linked", "friend-requesting",
    "friend-unsupported", "friend-keyboard", "temporary-share", "temporary-share-selected",
    "share-editor", "sharing-overview", "bar", "settings", "settings-bottom", "permissions", "avatar-crop", "map-provider",
    "store-map", "store-map-clear", "store-folder", "store-friend", "store-requests", "store-timed",
)
ADB = Path(os.environ.get("ANDROID_HOME", Path.home() / ".local/opt/android-sdk")) / "platform-tools/adb"
APP = "com.bensanzone.amidst"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path)
    parser.add_argument("--serial", required=True)
    parser.add_argument("--wait-for-ready-file", type=Path)
    args = parser.parse_args()
    adb = [str(ADB), "-s", args.serial]
    avd = subprocess.check_output([*adb, "emu", "avd", "name"], text=True).splitlines()
    if not avd or avd[0].strip() != "family-layout-tour":
        parser.error("Use the dedicated family-layout-tour emulator.")

    def launch(scene):
        result = subprocess.check_output([*adb, "shell", "am", "start", "-W", "-S", "-n",
                                          f"{APP}/xyz.zood.george.LayoutTourActivity", "--es", "scene", scene], text=True)
        if "Status: ok" not in result:
            raise RuntimeError(result)
        time.sleep(1)
        resumed = subprocess.check_output([*adb, "shell", "dumpsys", "activity", "activities"], text=True)
        if not any("ResumedActivity" in line and "LayoutTourActivity" in line for line in resumed.splitlines()):
            raise RuntimeError("The fictional tour did not stay in the foreground.")

    launch(SCENES[0])
    if args.wait_for_ready_file:
        print(f"Android tour app launched. Waiting for {args.wait_for_ready_file}", flush=True)
        while not args.wait_for_ready_file.is_file():
            time.sleep(1)
    args.output.mkdir(parents=True, exist_ok=True)
    captures = []
    failures = []
    try:
        for appearance in ("light", "dark"):
            subprocess.run([*adb, "shell", "cmd", "uimode", "night", "yes" if appearance == "dark" else "no"], check=True)
            for scene in SCENES:
                try:
                    launch(scene)
                    file = args.output / appearance / f"{scene}.png"
                    file.parent.mkdir(exist_ok=True)
                    with file.open("wb") as output:
                        subprocess.run([*adb, "exec-out", "screencap", "-p"], stdout=output, check=True, timeout=30)
                    with file.open("rb") as output:
                        if output.read(8) != b"\x89PNG\r\n\x1a\n":
                            raise RuntimeError(f"Invalid capture for {scene}")
                    captures.append({"title": f"{scene} · {appearance}",
                                     "file": file.relative_to(args.output).as_posix()})
                    print(f"Captured {scene} ({appearance})", flush=True)
                except (subprocess.SubprocessError, RuntimeError) as error:
                    failures.append({"scene": scene, "variant": appearance, "error": str(error)})
                    print(f"Failed {scene} ({appearance}): {error}", flush=True)
    finally:
        subprocess.run([*adb, "shell", "cmd", "uimode", "night", "auto"], check=False)
    gallery(args.output, captures, "Android")
    (args.output / "manifest.json").write_text(json.dumps(
        {"captures": captures, "failures": failures}, indent=2))
    with ZipFile(args.output / "amidst-android-tour.zip", "w") as archive:
        for name in ("index.html", "viewer.html", "manifest.json", *(entry["file"] for entry in captures)):
            archive.write(args.output / name, name)
    print(f"{len(captures)} captures, {len(failures)} failures")
    return 1 if failures else 0


if __name__ == "__main__":
    raise SystemExit(main())
