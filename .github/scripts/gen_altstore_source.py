#!/usr/bin/env python3
"""Writes apps.json, the feed SideStore and AltStore read: people add its URL
once and are offered every new build.

Everything about the app is read from the .ipa itself, so the feed cannot
drift from what shipped. That matters for the permissions: AltStore refuses an
app whose entitlements or privacy strings are not all listed.

Usage: gen_altstore_source.py <ipa> <out.json> <owner/repo> <tag> [notes-file]
"""
import datetime
import json
import os
import plistlib
import re
import sys
import zipfile

SITE = "https://raw.githubusercontent.com/{repo}/main/assets/images/icon.png"


def plists(ipa: str) -> list[dict]:
    """The app's Info.plist, then its extensions'."""
    with zipfile.ZipFile(ipa) as z:
        names = [n for n in z.namelist()
                 if re.fullmatch(r"Payload/[^/]+\.app/(PlugIns/[^/]+\.appex/)?Info\.plist", n)]
        names.sort(key=len)
        if not names:
            raise SystemExit(f"no app Info.plist found inside {ipa}")
        return [plistlib.loads(z.read(n)) for n in names]


def entitlements(ipa: str) -> set[str]:
    """What the signatures package_ipa.sh put on the app and widgets state."""
    found: set[str] = set()
    with zipfile.ZipFile(ipa) as z:
        for info, folder in ((n, n.rsplit("/", 1)[0]) for n in z.namelist()
                             if re.fullmatch(r"Payload/[^/]+\.app/(PlugIns/[^/]+\.appex/)?Info\.plist", n)):
            exe = plistlib.loads(z.read(info))["CFBundleExecutable"]
            binary = z.read(f"{folder}/{exe}")
            for m in re.finditer(rb"<\?xml.{0,400}?<plist.*?</plist>", binary, re.S):
                try:
                    d = plistlib.loads(m.group())
                except Exception:
                    continue
                if isinstance(d, dict):
                    found |= {k for k in d if k.startswith("com.apple.")}
    return found


def main() -> None:
    if len(sys.argv) not in (5, 6):
        raise SystemExit(__doc__)
    ipa, out, repo, tag = sys.argv[1:5]
    notes = ""
    if len(sys.argv) == 6:
        with open(sys.argv[5]) as f:
            notes = f.read().strip()

    infos = plists(ipa)
    app = infos[0]
    version = app["CFBundleShortVersionString"]
    privacy = {k: v for i in infos for k, v in i.items() if k.endswith("UsageDescription")}
    source = {
        "name": "Locus",
        "subtitle": "Your recovery, strain and sleep, kept on your phone",
        "iconURL": SITE.format(repo=repo),
        "website": f"https://github.com/{repo}",
        "apps": [{
            "name": "Locus",
            "bundleIdentifier": app["CFBundleIdentifier"],
            "developerName": "Locus",
            "subtitle": "Recovery, strain and sleep from your own band",
            "localizedDescription":
                "Recovery, strain and sleep from the band, ring or watch you "
                "already have, worked out and kept on your phone. Free and "
                "open source. Not affiliated with WHOOP or any other maker.",
            "iconURL": SITE.format(repo=repo),
            "category": "lifestyle",
            "versions": [{
                "version": version,
                "buildVersion": app["CFBundleVersion"],
                "date": datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
                "localizedDescription": notes or f"Locus {version}",
                "downloadURL": f"https://github.com/{repo}/releases/download/{tag}/{os.path.basename(ipa)}",
                "size": os.path.getsize(ipa),
                "minOSVersion": app.get("MinimumOSVersion", "15.0"),
            }],
            "appPermissions": {
                "entitlements": sorted(entitlements(ipa)),
                "privacy": privacy,
            },
        }],
        "news": [],
    }
    with open(out, "w") as f:
        json.dump(source, f, indent=2, ensure_ascii=False)
        f.write("\n")
    print(json.dumps(source["apps"][0]["appPermissions"], indent=1))


if __name__ == "__main__":
    main()
