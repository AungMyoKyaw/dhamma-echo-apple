#!/usr/bin/env python3
import argparse
import concurrent.futures
import datetime
import json
import os
import shutil
import subprocess
import sys
import time
from pathlib import Path
from PIL import Image, ImageStat

REPO_ROOT = Path(__file__).resolve().parents[1]
DD = Path("/tmp/DhammaEcho-DerivedData/Build/Products")
MAC_APP_BIN = DD / "Debug" / "Dhamma Echo.app" / "Contents" / "MacOS" / "Dhamma Echo"
IOS_APP = DD / "Debug-iphonesimulator" / "Dhamma Echo.app"
WATCH_APP = DD / "Debug-watchsimulator" / "Dhamma Echo Watch.app"

OUT_ROOT = REPO_ROOT / "media"
SCENARIOS_DIR = OUT_ROOT / "raw"
APPSTORE_DIR = OUT_ROOT / "app-store"


def discover_simulator_udid(preferred_terms: list[str], fallback_prefix: str) -> str:
    raw = subprocess.check_output(["xcrun", "simctl", "list", "devices", "-j"], text=True)
    data = json.loads(raw)
    devices = []
    for runtime, items in data.get("devices", {}).items():
        if not ("iOS" in runtime or "watchOS" in runtime):
            continue
        for item in items:
            if item.get("isAvailable"):
                devices.append((runtime, item.get("name", ""), item.get("udid", "")))
    for term in preferred_terms:
        matches = [d for d in devices if term.lower() in d[1].lower()]
        if matches:
            matches.sort(key=lambda d: (d[0], d[1]), reverse=True)
            return matches[0][2]
    fallback = [d for d in devices if d[1].lower().startswith(fallback_prefix.lower())]
    if fallback:
        fallback.sort(key=lambda d: (d[0], d[1]), reverse=True)
        return fallback[0][2]
    raise RuntimeError(f"No available Simulator found matching {preferred_terms}")


IPHONE_UDID = ""
IPAD_UDID = ""
WATCH46_UDID = ""
WATCHULTRA_UDID = ""

MAIN_SCENARIOS = [
    ("01-home-listening-light", "Returning listener Home Listening Room (Raw Cotton Light)"),
    ("02-home-listening-dark", "Evening meditation Home Listening Room (Monastic Lacquer Dark)"),
    ("03-home-first-launch-empty-light", "First-launch quiet room empty state onboarding"),
    ("04-explore-search-filters-light", "Explore 47,960 teachings with filters"),
    ("05-explore-audio-dark", "Explore 29,070 MP3 audio discourses (Dark)"),
    ("06-explore-video-dhamma-light", "Explore 14,474 MP4 video teachings"),
    ("07-explore-ebooks-manuscripts-light", "Explore 2,486 PDF eBook manuscripts"),
    ("08-teachers-directory-light", "Browse 256 Dhamma teachers directory"),
    ("09-teachers-featured-dark", "Featured teachers filter showcase (Dark)"),
    ("10-teacher-detail-profile-light", "Teacher profile, collections, and discourses"),
    ("11-collections-featured-light", "Browse 1,315 series collections (Featured First)"),
    ("12-collection-detail-series-light", "Multi-track retreat collection detail & numbered tracks"),
    ("13-library-favorites-light", "Saved Favorites synced privately across Apple devices"),
    ("14-library-history-light", "Recent Listening History with resume progress bars"),
    ("15-library-offline-downloads-light", "Offline downloaded MP3s & PDFs with Watch transfer status"),
    ("16-library-up-next-queue-light", "Up Next session queue management"),
    ("17-now-playing-sheet-light", "Full Now Playing room with portrait, scrubber, speed & Sleep Timer"),
    ("18-quick-jump-search-light", "Quick Jump omni-search across Teachers, Collections & Talks"),
    ("19-pdf-manuscript-reader-light", "Native in-app PDFKit Dhamma manuscript reader"),
    ("20-settings-icloud-privacy-light", "Appearance, playback speed & Private iCloud Sync settings"),
]

WATCH_SCENARIOS = [
    ("01-watch-now-playing-active", WATCH46_UDID, (416, 496), "Standalone Apple Watch playback with speed & Sleep Timer"),
    ("02-watch-iphone-remote-control", WATCH46_UDID, (416, 496), "iPhone remote playback control from wrist"),
    ("03-watch-offline-tracks-populated", WATCH46_UDID, (416, 496), "Offline MP3 talks stored on Apple Watch"),
    ("04-watch-offline-tracks-empty", WATCH46_UDID, (416, 496), "No Offline Audio guidance empty state"),
    ("05-watch-synced-library-populated", WATCH46_UDID, (416, 496), "Synced Up Next, Recent & Favorites library on Watch"),
    ("06-watch-synced-library-waiting", WATCH46_UDID, (416, 496), "Waiting for iPhone initial sync empty state"),
    ("07-watch-smart-stack-widgets", WATCH46_UDID, (416, 496), "Smart Stack Continue Listening widgets (Rectangular/Circular/Inline)"),
    ("08-watch-ultra-now-playing", WATCHULTRA_UDID, (422, 514), "Apple Watch Ultra 49mm active Now Playing"),
]

APPSTORE_PICKS = [
    ("01-home-listening-light", "01-listening-room.png"),
    ("17-now-playing-sheet-light", "02-now-playing.png"),
    ("04-explore-search-filters-light", "03-explore-catalogue.png"),
    ("10-teacher-detail-profile-light", "04-teacher-profile.png"),
    ("12-collection-detail-series-light", "05-collection-series.png"),
    ("19-pdf-manuscript-reader-light", "06-pdf-manuscript-reader.png"),
    ("15-library-offline-downloads-light", "07-offline-downloads.png"),
    ("18-quick-jump-search-light", "08-quick-jump-search.png"),
    ("02-home-listening-dark", "09-monastic-lacquer-dark.png"),
    ("20-settings-icloud-privacy-light", "10-private-icloud-sync.png"),
]

WATCH_APPSTORE_PICKS = [
    ("01-watch-now-playing-active", "01-watch-now-playing.png"),
    ("03-watch-offline-tracks-populated", "02-watch-offline-audio.png"),
    ("05-watch-synced-library-populated", "03-watch-synced-library.png"),
    ("02-watch-iphone-remote-control", "04-watch-iphone-remote.png"),
    ("07-watch-smart-stack-widgets", "05-watch-smart-stack-widgets.png"),
]

def run(cmd, check=True, timeout=60):
    return subprocess.run(cmd, check=check, capture_output=True, text=True, timeout=timeout)

def flatten_and_verify_png(path: Path, expected_size: tuple[int, int]) -> dict:
    with Image.open(path) as im:
        rgb = im.convert("RGB")
        if rgb.size != expected_size:
            rgb = rgb.resize(expected_size, Image.Resampling.LANCZOS)
        rgb.save(path, format="PNG", optimize=False)
        stat = ImageStat.Stat(rgb)
        avg_std = sum(stat.stddev) / 3.0
    size_bytes = path.stat().st_size
    if avg_std < 3.0:
        raise RuntimeError(f"Blank/low-variance screenshot detected ({avg_std:.2f}): {path}")
    return {
        "width": expected_size[0],
        "height": expected_size[1],
        "bytes": size_bytes,
        "rgbStdDev": round(avg_std, 2),
        "colorMode": "RGB",
    }

def capture_macos_queue() -> list[dict]:
    out_dir = SCENARIOS_DIR / "macos"
    out_dir.mkdir(parents=True, exist_ok=True)
    results = []
    for scenario_id, story in MAIN_SCENARIOS:
        out_path = out_dir / f"{scenario_id}.png"
        if out_path.exists():
            out_path.unlink()
        print(f"[macOS] Capturing {scenario_id}...", flush=True)
        run([str(MAC_APP_BIN), "--scenario", scenario_id, "--capture-output", str(out_path)], timeout=30)
        meta = flatten_and_verify_png(out_path, (2880, 1800))
        results.append({
            "platform": "macos",
            "scenario": scenario_id,
            "story": story,
            "appearance": "dark" if scenario_id.endswith("-dark") else "light",
            "path": str(out_path.relative_to(OUT_ROOT)),
            **meta,
        })
    return results

def capture_ios_simulator_queue(platform_name: str, udid: str, expected_size: tuple[int, int]) -> list[dict]:
    out_dir = SCENARIOS_DIR / platform_name
    out_dir.mkdir(parents=True, exist_ok=True)
    run(["xcrun", "simctl", "boot", udid], check=False)
    run(["xcrun", "simctl", "install", udid, str(IOS_APP)])
    run([
        "xcrun", "simctl", "status_bar", udid, "override",
        "--time", "9:41",
        "--dataNetwork", "wifi",
        "--wifiMode", "active",
        "--wifiBars", "3",
        "--cellularMode", "active",
        "--cellularBars", "4",
        "--batteryState", "charged",
        "--batteryLevel", "100",
    ], check=False)

    results = []
    last_appearance = None
    for scenario_id, story in MAIN_SCENARIOS:
        appearance = "dark" if scenario_id.endswith("-dark") else "light"
        if appearance != last_appearance:
            run(["xcrun", "simctl", "ui", udid, "appearance", appearance], check=False)
            last_appearance = appearance
            time.sleep(0.35)

        print(f"[{platform_name}] Capturing {scenario_id}...", flush=True)
        run(["xcrun", "simctl", "terminate", udid, "com.aungmyokyaw.dhammaecho"], check=False)
        run(["xcrun", "simctl", "launch", udid, "com.aungmyokyaw.dhammaecho", "--scenario", scenario_id])
        wait_sec = 2.8 if any(k in scenario_id for k in ("detail", "explore", "quick-jump", "pdf", "teachers", "collections")) else 2.2
        time.sleep(wait_sec)
        out_path = out_dir / f"{scenario_id}.png"
        run(["xcrun", "simctl", "io", udid, "screenshot", str(out_path)])
        meta = flatten_and_verify_png(out_path, expected_size)
        results.append({
            "platform": platform_name,
            "scenario": scenario_id,
            "story": story,
            "appearance": appearance,
            "path": str(out_path.relative_to(OUT_ROOT)),
            **meta,
        })
    run(["xcrun", "simctl", "terminate", udid, "com.aungmyokyaw.dhammaecho"], check=False)
    return results

def capture_watch_queue() -> list[dict]:
    out_dir = SCENARIOS_DIR / "watchos"
    out_dir.mkdir(parents=True, exist_ok=True)
    installed = set()
    results = []
    for scenario_id, udid, expected_size, story in WATCH_SCENARIOS:
        if udid not in installed:
            run(["xcrun", "simctl", "boot", udid], check=False)
            run(["xcrun", "simctl", "install", udid, str(WATCH_APP)])
            installed.add(udid)
        print(f"[watchos] Capturing {scenario_id}...", flush=True)
        run(["xcrun", "simctl", "terminate", udid, "com.aungmyokyaw.dhammaecho.watchkitapp"], check=False)
        run(["xcrun", "simctl", "launch", udid, "com.aungmyokyaw.dhammaecho.watchkitapp", "--scenario", scenario_id])
        time.sleep(2.4)
        out_path = out_dir / f"{scenario_id}.png"
        run(["xcrun", "simctl", "io", udid, "screenshot", str(out_path)])
        meta = flatten_and_verify_png(out_path, expected_size)
        results.append({
            "platform": "watchos",
            "scenario": scenario_id,
            "story": story,
            "appearance": "dark",
            "path": str(out_path.relative_to(OUT_ROOT)),
            **meta,
        })
    for udid in installed:
        run(["xcrun", "simctl", "terminate", udid, "com.aungmyokyaw.dhammaecho.watchkitapp"], check=False)
    return results

def populate_appstore_sets():
    mapping = [
        ("macos", "macos", APPSTORE_PICKS),
        ("iphone-6.9", "iphone-6.9", APPSTORE_PICKS),
        ("ipad-13", "ipad-13", APPSTORE_PICKS),
        ("watchos", "watchos", WATCH_APPSTORE_PICKS),
    ]
    appstore_entries = []
    for src_plat, dst_plat, picks in mapping:
        dst_dir = APPSTORE_DIR / dst_plat
        dst_dir.mkdir(parents=True, exist_ok=True)
        for scenario_id, dst_name in picks:
            src_file = SCENARIOS_DIR / src_plat / f"{scenario_id}.png"
            dst_file = dst_dir / dst_name
            shutil.copy2(src_file, dst_file)
            with Image.open(dst_file) as im:
                w, h = im.size
                mode = im.mode
            appstore_entries.append({
                "storePlatform": dst_plat,
                "filename": dst_name,
                "sourceScenario": scenario_id,
                "width": w,
                "height": h,
                "mode": mode,
                "bytes": dst_file.stat().st_size,
            })
    return appstore_entries

def main():
    global IPHONE_UDID, IPAD_UDID, WATCH46_UDID, WATCHULTRA_UDID
    parser = argparse.ArgumentParser(description="Capture App Store scenario screenshots dynamically.")
    parser.add_argument("--iphone-udid", default=None)
    parser.add_argument("--ipad-udid", default=None)
    parser.add_argument("--watch46-udid", default=None)
    parser.add_argument("--watch-ultra-udid", default=None)
    args = parser.parse_args()

    IPHONE_UDID = args.iphone_udid or discover_simulator_udid(["iPhone 17 Pro Max", "Pro Max"], "iPhone")
    IPAD_UDID = args.ipad_udid or discover_simulator_udid(["iPad Pro 13-inch", "iPad Pro"], "iPad")
    WATCH46_UDID = args.watch46_udid or discover_simulator_udid(["46mm", "45mm"], "Apple Watch Series")
    WATCHULTRA_UDID = args.watch_ultra_udid or discover_simulator_udid(["Ultra"], "Apple Watch")

    start = time.time()
    for _d in (SCENARIOS_DIR, APPSTORE_DIR):
        if _d.exists():
            shutil.rmtree(_d)
    SCENARIOS_DIR.mkdir(parents=True, exist_ok=True)
    APPSTORE_DIR.mkdir(parents=True, exist_ok=True)

    all_records = []
    with concurrent.futures.ThreadPoolExecutor(max_workers=4) as pool:
        f_mac = pool.submit(capture_macos_queue)
        f_iphone = pool.submit(capture_ios_simulator_queue, "iphone-6.9", IPHONE_UDID, (1320, 2868))
        f_ipad = pool.submit(capture_ios_simulator_queue, "ipad-13", IPAD_UDID, (2064, 2752))
        f_watch = pool.submit(capture_watch_queue)

        for fut in (f_mac, f_iphone, f_ipad, f_watch):
            all_records.extend(fut.result())

    appstore_records = populate_appstore_sets()
    manifest = {
        "generatedAt": datetime.datetime.now(datetime.timezone.utc).isoformat(),
        "durationSeconds": round(time.time() - start, 2),
        "totalScenarioCaptures": len(all_records),
        "totalAppStoreAssets": len(appstore_records),
        "scenarios": all_records,
        "appstore": appstore_records,
    }
    manifest_path = OUT_ROOT / "raw" / "scenarios-manifest.json"
    manifest_path.write_text(json.dumps(manifest, indent=2), encoding="utf-8")
    print(f"DONE: {len(all_records)} scenario captures + {len(appstore_records)} App Store assets in {manifest['durationSeconds']}s", flush=True)

if __name__ == "__main__":
    main()
