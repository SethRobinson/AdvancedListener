#!/usr/bin/env python3
"""Capture actual SwiftUI views with authored samples, without keys or network calls.

Builds a temporary copy, leaving app sources and personal simulators untouched.
Requires Xcode with an iOS simulator runtime. Optionally uses ffmpeg for a GIF tour.
"""
import json
import os
from pathlib import Path
import shutil
import signal
import subprocess
import tempfile
import time
from strip_image_metadata import strip_metadata

ROOT = Path(__file__).resolve().parents[1]
OUTPUT = ROOT / "docs" / "images"
BUNDLE = "com.rtsoft.AdvancedListener"


def run(*args, **kwargs):
    return subprocess.run(args, check=True, **kwargs)


def replace_once(path, before, after):
    content = path.read_text()
    if content.count(before) != 1:
        raise RuntimeError(f"Preview insertion point changed: {path.name}")
    path.write_text(content.replace(before, after, 1))


def main():
    OUTPUT.mkdir(parents=True, exist_ok=True)
    (ROOT / "build").mkdir(exist_ok=True)
    # Never inherit launch overrides (especially credentials or auto-start flags).
    env = {k: v for k, v in os.environ.items() if not k.startswith(
        ("ADVANCED_LISTENER_", "SIMCTL_CHILD_", "OPENAI_", "ELEVENLABS_"))}
    runtimes = json.loads(subprocess.check_output(
        ["xcrun", "simctl", "list", "runtimes", "--json"]))["runtimes"]
    ios = [r for r in runtimes if r.get("isAvailable") and r["name"].startswith("iOS ")
           and any(d["productFamily"] == "iPad" for d in r.get("supportedDeviceTypes", []))]
    if not ios:
        raise RuntimeError("Install an iOS simulator runtime with iPad support in Xcode")
    runtime = max(ios, key=lambda r: tuple(map(int, r["version"].split("."))))
    ipads = [d for d in runtime["supportedDeviceTypes"] if d["productFamily"] == "iPad"]
    device_type = next((d for d in ipads if "11-inch" in d["name"]), ipads[0])
    device_id = None
    try:
        with tempfile.TemporaryDirectory(prefix="readme-preview-", dir=ROOT / "build") as temp:
            work = Path(temp)
            source = work / "source"
            source.mkdir()
            for name in ("AdvancedListener", "AdvancedListenerTests", "AdvancedListener.xcodeproj"):
                shutil.copytree(ROOT / name, source / name, ignore=shutil.ignore_patterns(
                    "xcuserdata", "*.xcuserstate", ".DS_Store"))
            vm = source / "AdvancedListener" / "ListenerViewModel.swift"
            content = vm.read_text()
            start_marker = '        diagnostics.event("launch.configuration", fields: ['
            end_marker = '    }\n\n    func refreshAPIKeyState()'
            if content.count(start_marker) != 1 or content.count(end_marker) != 1:
                raise RuntimeError("View-model preview insertion points changed")
            start = content.index(start_marker)
            end = content.index(end_marker, start)
            vm.write_text(content[:start] + '        loadDocumentationPreview()\n' + content[end:])
            with vm.open("a") as file:
                file.write("\n" + (ROOT / "docs/preview/DocumentationPreview.swift").read_text())
            app = source / "AdvancedListener/AdvancedListenerApp.swift"
            replace_once(app, "let settings = AppSettings(launchConfiguration: launchConfiguration)",
                         'let settings = AppSettings(defaults: UserDefaults(suiteName: "DocumentationPreview")!)')
            replace_once(app, "                MainView()", """                Group {
                if ProcessInfo.processInfo.environment["LISTENER_DOCUMENTATION_SCENE"] == "welcome" {
                    ListenerSplashView()
                } else if ProcessInfo.processInfo.environment["LISTENER_DOCUMENTATION_SCENE"] == "study" {
                    StudyView()
                } else {
                    MainView()
                }
            }
                .allowsHitTesting(false)""")
            derived = work / "derived"
            log = ROOT / "build/readme-media-build.log"
            print(f"Building isolated UI preview; log: {log}", flush=True)
            with log.open("w") as file:
                run("xcodebuild", "build", "-project", str(source / "AdvancedListener.xcodeproj"),
                    "-scheme", "AdvancedListener", "-configuration", "Debug",
                    "-sdk", "iphonesimulator", "-destination", "generic/platform=iOS Simulator",
                    "-derivedDataPath", str(derived), "CODE_SIGNING_ALLOWED=NO",
                    stdout=file, stderr=subprocess.STDOUT, env=env)
            device_id = subprocess.check_output([
                "xcrun", "simctl", "create", "Advanced Listener README Preview",
                device_type["identifier"],
                runtime["identifier"]], text=True).strip()
            run("xcrun", "simctl", "boot", device_id)
            run("xcrun", "simctl", "bootstatus", device_id, "-b")
            run("xcrun", "simctl", "status_bar", device_id, "override", "--time", "9:41",
                "--dataNetwork", "wifi", "--wifiMode", "active", "--wifiBars", "3",
                "--batteryState", "charged", "--batteryLevel", "100")
            run("xcrun", "simctl", "ui", device_id, "appearance", "light")
            run("xcrun", "simctl", "install", device_id,
                str(derived / "Build/Products/Debug-iphonesimulator/AdvancedListener.app"))
            for scene in ("welcome", "listening", "conversation", "study"):
                launch_env = {**env, "SIMCTL_CHILD_LISTENER_DOCUMENTATION_SCENE": scene}
                run("xcrun", "simctl", "launch", device_id, BUNDLE, env=launch_env)
                time.sleep(4)
                run("xcrun", "simctl", "io", device_id, "screenshot", str(OUTPUT / f"{scene}.png"))
                strip_metadata(OUTPUT / f"{scene}.png")
                run("xcrun", "simctl", "terminate", device_id, BUNDLE)
            if shutil.which("ffmpeg"):
                for i, scene in enumerate(("listening", "conversation", "study")):
                    shutil.copyfile(OUTPUT / f"{scene}.png", work / f"frame-{i}.png")
                run("ffmpeg", "-hide_banner", "-loglevel", "error", "-y", "-framerate", "1/3",
                    "-i", str(work / "frame-%d.png"), "-filter_complex",
                    "scale=640:-1:flags=lanczos,split[a][b];[a]palettegen[p];[b][p]paletteuse",
                    "-loop", "0", str(OUTPUT / "walkthrough.gif"))
            print(f"Saved sample UI screenshots to {OUTPUT}", flush=True)
    finally:
        if device_id:
            # Runs on success, failure, screenshot failure, or interrupt.
            for args in (("terminate", device_id, BUNDLE), ("shutdown", device_id), ("delete", device_id)):
                subprocess.run(["xcrun", "simctl", *args], stdout=subprocess.DEVNULL,
                               stderr=subprocess.DEVNULL)


if __name__ == "__main__":
    signal.signal(signal.SIGTERM, lambda *_: (_ for _ in ()).throw(KeyboardInterrupt()))
    main()
