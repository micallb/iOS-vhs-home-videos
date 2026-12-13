#!/usr/bin/env python3
"""Write a SideStore / AltStore source (apps.json) for a freshly built IPA.

Used by .github/workflows/build.yml. Includes both the modern `versions` array and
the legacy top-level fields so older SideStore builds can read it too.
"""
import argparse
import datetime
import json
import os

p = argparse.ArgumentParser()
p.add_argument("--ipa", required=True)
p.add_argument("--version", required=True)
p.add_argument("--build", required=True)
p.add_argument("--download-url", required=True)
p.add_argument("--icon-url", required=True)
p.add_argument("--repo", required=True)
p.add_argument("--notes", default="")
p.add_argument("--out", required=True)
a = p.parse_args()

size = os.path.getsize(a.ipa)
date = datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
owner = a.repo.split("/")[0]
desc = (
    "A camcorder you hold in your hand. Shoot home movies onto VHS-C, Hi8 and MiniDV "
    "cassettes, or a 2009 pocket camera, with the picture and sound each one really had, "
    "burned-in date stamp included. Label your tapes, keep them on a shelf, watch them back "
    "on a curved CRT and save any clip or whole tape to Photos."
)
notes = a.notes or f"Build {a.build}"
BUNDLE = "com.micallb.homegrain"
TINT = "#D9342B"

version = {
    "version": a.version,
    "buildVersion": a.build,
    "date": date,
    "localizedDescription": notes,
    "downloadURL": a.download_url,
    "size": size,
    "minOSVersion": "17.0",
}

source = {
    "name": "Homegrain",
    "identifier": f"{BUNDLE}.source",
    "subtitle": "Home movies on tape",
    "description": desc,
    "iconURL": a.icon_url,
    "website": f"https://github.com/{a.repo}",
    "tintColor": TINT,
    "featuredApps": [BUNDLE],
    "apps": [
        {
            "name": "Homegrain",
            "bundleIdentifier": BUNDLE,
            "developerName": owner,
            "subtitle": "A camcorder you can hold.",
            "localizedDescription": desc,
            "iconURL": a.icon_url,
            "tintColor": TINT,
            "category": "photo-video",
            "screenshots": [],
            "versions": [version],
            "appPermissions": {
                "entitlements": [],
                "privacy": {
                    "NSCameraUsageDescription": "Homegrain uses the camera to shoot your home movies.",
                    "NSMicrophoneUsageDescription": "Homegrain records sound with your home movies, the way a camcorder's built-in mic does.",
                    "NSPhotoLibraryAddUsageDescription": "Homegrain saves clips and whole tapes to your photo library.",
                    "NSPhotoLibraryUsageDescription": "Homegrain saves clips and whole tapes to your photo library.",
                },
            },
            # legacy (AltStore 1.x / older SideStore) fields
            "version": a.version,
            "versionDate": date,
            "versionDescription": notes,
            "downloadURL": a.download_url,
            "size": size,
        }
    ],
    "news": [],
}

with open(a.out, "w") as f:
    json.dump(source, f, indent=2)
print(json.dumps(source["apps"][0]["versions"][0], indent=2))
