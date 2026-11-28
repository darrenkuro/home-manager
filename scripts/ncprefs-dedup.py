#!/usr/bin/env python3
# Dry run for deduping Notification Settings (com.apple.ncprefs). Read-only:
# reads the live domain via `defaults export` and writes nothing. It reports
#
#   duplicate  two or more `apps` entries with the same bundle-id (the UI shows
#              one row per entry); keep the entry whose path exists, else the first
#   stale      path no longer exists and Spotlight finds no app with that
#              bundle-id anywhere (uninstalled: a removal candidate)
#   moved      path is gone but the bundle-id is installed elsewhere (e.g. Alfred
#              5 -> 6), or the outer .app still exists (a versioned helper such
#              as Brave's alerts helper); keep: the entry still carries the prefs
#
# System (_SYSTEM_CENTER_:) and web (_WEB_CENTER_:) entries and entries without
# a path are never candidates. Applying is a separate, approved step: back up
# the plist, drop the approved entries from `apps` by bundle-id (keeping every
# other entry's prefs as-is), `defaults import com.apple.ncprefs`, then
# `killall cfprefsd NotificationCenter`.
#
#   scripts/ncprefs-dedup.py
import os
import plistlib
import subprocess
from collections import defaultdict


def installed(bundle_id: str) -> list[str]:
    q = f"kMDItemCFBundleIdentifier == '{bundle_id}'"
    out = subprocess.run(["mdfind", q], capture_output=True, text=True).stdout
    return [p for p in out.splitlines() if p]


def main() -> None:
    raw = subprocess.run(
        ["defaults", "export", "com.apple.ncprefs", "-"], capture_output=True, check=True
    ).stdout
    apps = plistlib.loads(raw).get("apps", [])

    by_id = defaultdict(list)
    for i, app in enumerate(apps):
        by_id[app.get("bundle-id", "")].append(i)

    duplicates = {b: ix for b, ix in by_id.items() if len(ix) > 1}
    stale, moved = [], []
    for app in apps:
        bid, path = app.get("bundle-id", ""), app.get("path")
        if not path or bid.startswith("_") or os.path.exists(path):
            continue
        outer = path[: path.find(".app") + 4] if ".app/" in path else ""
        found = installed(bid) or ([outer] if outer and os.path.exists(outer) else [])
        (moved if found else stale).append((bid, path, found[:1]))

    print(f"com.apple.ncprefs: {len(apps)} entries (dry run, nothing written)\n")
    print(f"duplicate bundle-ids: {len(duplicates)}")
    for bid, ix in sorted(duplicates.items()):
        keep = next((i for i in ix if os.path.exists(apps[i].get("path", ""))), ix[0])
        for i in ix:
            verdict = "keep" if i == keep else "remove"
            print(f"  {verdict:6} [{i}] {bid}  {apps[i].get('path', '-')}")
    print(f"\nstale (app gone, removal candidates): {len(stale)}")
    for bid, path, _ in sorted(stale):
        print(f"  remove {bid}  {path}")
    print(f"\nmoved (installed elsewhere, keep): {len(moved)}")
    for bid, path, found in sorted(moved):
        print(f"  keep   {bid}  {path} -> {found[0]}")


if __name__ == "__main__":
    main()
