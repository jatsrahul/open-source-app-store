#!/usr/bin/env python3
"""Adds or updates one app version in the store feed (docs/source.json, AltStore/SideStore format).

Called by .github/workflows/build-app.yml after it has built an app and put its .ipa in this
repository's releases. Keeps the newest 10 versions of each app; the newest is first.

  register_app.py --feed docs/source.json --app-json app.json --version 1.4.7 \
      --ipa-url https://.../gym-1.4.7.ipa --ipa-size 12345 --icon-url https://.../icons/gym.png \
      --source-repo owner/repo --ref <sha> --notes "What's new" [--date 2026-12-18]
"""
import argparse
import datetime as dt
import json
import sys

KEEP_VERSIONS = 10


def register(feed, app_json, version, ipa_url, ipa_size, icon_url, source_repo, ref, notes, date):
    apps = feed.setdefault("apps", [])
    bid = app_json["bundleIdentifier"]
    app = next((a for a in apps if a.get("bundleIdentifier") == bid), None)
    is_new = app is None
    if is_new:
        app = {"bundleIdentifier": bid}
        apps.append(app)
    source_url = f"https://github.com/{source_repo}"
    app.update({
        "name": app_json["name"],
        "developerName": app_json.get("developerName", ""),
        "subtitle": app_json.get("subtitle", ""),
        "localizedDescription": app_json.get("description", ""),
        "iconURL": icon_url,
        "tintColor": app_json.get("tintColor", "#3B82F6").lstrip("#"),
        "category": app_json.get("category", "other"),
        "screenshots": app_json.get("screenshots", []),
        "sourceURL": source_url,
        "license": app_json.get("license", ""),
        "appPermissions": {
            "entitlements": [],
            "privacy": [{"name": k, "usageDescription": v} for k, v in app_json.get("privacy", {}).items()],
        },
    })
    entry = {
        "version": version,
        "buildVersion": version,
        "date": date,
        "localizedDescription": notes or f"{app_json['name']} {version}",
        "downloadURL": ipa_url,
        "size": int(ipa_size),
        "minOSVersion": app_json.get("minOSVersion", "15.0"),
        "sourceCommit": f"{source_url}/tree/{ref}",
    }
    versions = [v for v in app.get("versions", []) if v.get("version") != version]
    app["versions"] = ([entry] + versions)[:KEEP_VERSIONS]
    # Flat fields for older AltStore clients that read only the top level.
    app.update({"version": version, "versionDate": date, "versionDescription": entry["localizedDescription"],
                "downloadURL": ipa_url, "size": int(ipa_size)})
    apps.sort(key=lambda a: a.get("name", "").lower())
    feat = feed.setdefault("featuredApps", [])
    if bid not in feat:
        feat.append(bid)
    if is_new:
        feed.setdefault("news", []).insert(0, {
            "identifier": f"new-{app_json['slug']}-{version}",
            "title": f"New: {app_json['name']}",
            "caption": app_json.get("subtitle", ""),
            "date": date,
            "tintColor": app["tintColor"],
            "appID": bid,
            "notify": True,
        })
    return is_new


def main(argv=None):
    p = argparse.ArgumentParser()
    p.add_argument("--feed", required=True)
    p.add_argument("--app-json", required=True)
    p.add_argument("--version", required=True)
    p.add_argument("--ipa-url", required=True)
    p.add_argument("--ipa-size", required=True)
    p.add_argument("--icon-url", required=True)
    p.add_argument("--source-repo", required=True)
    p.add_argument("--ref", required=True)
    p.add_argument("--notes", default="")
    p.add_argument("--date", default=dt.date.today().isoformat())
    a = p.parse_args(argv)
    with open(a.feed) as f:
        feed = json.load(f)
    with open(a.app_json) as f:
        app_json = json.load(f)
    for key in ("name", "slug", "bundleIdentifier"):
        if not app_json.get(key):
            sys.exit(f"app.json is missing {key}")
    is_new = register(feed, app_json, a.version, a.ipa_url, a.ipa_size, a.icon_url,
                      a.source_repo, a.ref, a.notes, a.date)
    with open(a.feed, "w") as f:
        json.dump(feed, f, indent=2, ensure_ascii=False)
        f.write("\n")
    print(("added " if is_new else "updated ") + f"{app_json['name']} {a.version}")


if __name__ == "__main__":
    main()
