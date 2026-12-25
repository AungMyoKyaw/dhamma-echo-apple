#!/usr/bin/env python3
"""Toggle opt-in CarPlay entitlement and scene manifest in project.yml.

Usage:
  python3 scripts/configure-carplay.py --enable
  python3 scripts/configure-carplay.py --disable
"""

import argparse
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
PROJECT_YML = ROOT / "project.yml"

DEFAULT_ENT = "Apps/DhammaEcho/DhammaEcho-iOS.entitlements"
CARPLAY_ENT = "Apps/DhammaEcho/DhammaEcho-iOS-CarPlay.entitlements"
DEFAULT_PLIST = "Apps/DhammaEcho/Info.plist"
CARPLAY_PLIST = "Apps/DhammaEcho/Info-CarPlay.plist"


def main() -> None:
    parser = argparse.ArgumentParser(description="Enable or disable opt-in CarPlay configuration in project.yml.")
    group = parser.add_mutually_exclusive_group(required=True)
    group.add_argument("--enable", action="store_true")
    group.add_argument("--disable", action="store_true")
    args = parser.parse_args()

    text = PROJECT_YML.read_text(encoding="utf-8")
    if args.enable:
        text = text.replace(DEFAULT_ENT, CARPLAY_ENT)
        text = text.replace(
            '"CODE_SIGN_ENTITLEMENTS[sdk=iphoneos*]": ' + CARPLAY_ENT,
            '"CODE_SIGN_ENTITLEMENTS[sdk=iphoneos*]": ' + CARPLAY_ENT,
        )
        print(f"Enabled CarPlay entitlements ({CARPLAY_ENT}). Ensure {CARPLAY_PLIST} is referenced for iOS builds.")
    else:
        text = text.replace(CARPLAY_ENT, DEFAULT_ENT)
        print(f"Disabled CarPlay entitlements (reverted to {DEFAULT_ENT}).")

    PROJECT_YML.write_text(text, encoding="utf-8")
    print("Run `make generate` to regenerate DhammaEcho.xcodeproj.")


if __name__ == "__main__":
    main()
