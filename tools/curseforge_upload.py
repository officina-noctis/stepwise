#!/usr/bin/env python3
"""Upload a release zip to the Stepwise project on CurseForge.

Usage: curseforge_upload.py <zip> --version 1.0.1 [--changelog Stepwise/CHANGELOG.md] [--dry-run]

Environment:
  CF_API_TOKEN          API token from https://www.curseforge.com/account/api-tokens (secret)
  CF_PROJECT_ID         the project's numeric ID (in the sidebar of the project page)
  CF_GAME_VERSION       game version to tag the file with, by name (default "1.60.1", WoW Forever)
  CF_GAME_VERSION_IDS   optional: comma separated game version IDs, instead of the name lookup
  CF_GAME_VERSION_TYPE  optional: gameVersionTypeID, when the name is found for several flavors

Uses the CurseForge upload API: GET /api/game/versions to find the game version ID, then a
multipart POST to /api/projects/{id}/upload-file with the zip and its metadata (display name,
release type, the version's changelog section, TomTom as an optional dependency).
"""
import argparse
import json
import os
import re
import sys
import urllib.request
import uuid
from pathlib import Path

API = "https://wow.curseforge.com/api"


def changelog_section(path, version):
    """The changelog's section for this version (its heading names the version), else the first one."""
    text = Path(path).read_text(encoding="utf-8")
    parts = re.split(r"(?m)^(?=## )", text)
    sections = [p for p in parts if p.startswith("## ")]
    for s in sections:
        if re.search(r"\b%s\b" % re.escape(version), s.splitlines()[0]):
            return s.strip()
    return sections[0].strip() if sections else ""


def request(url, token, data=None, headers=None):
    req = urllib.request.Request(url, data=data, headers=dict(headers or {}, **{"X-Api-Token": token}))
    with urllib.request.urlopen(req, timeout=120) as r:
        return json.loads(r.read().decode("utf-8"))


def game_version_ids(token):
    ids = os.environ.get("CF_GAME_VERSION_IDS", "").strip()
    if ids:
        return [int(x) for x in ids.split(",") if x.strip()]
    name = os.environ.get("CF_GAME_VERSION", "1.60.1").strip()
    vtype = os.environ.get("CF_GAME_VERSION_TYPE", "").strip()
    versions = request(API + "/game/versions", token)
    found = [v for v in versions if v.get("name") == name]
    if vtype:
        found = [v for v in found if str(v.get("gameVersionTypeID")) == vtype]
    if len(found) != 1:
        listed = ", ".join("%s (type %s)" % (v["id"], v.get("gameVersionTypeID")) for v in found) or "none"
        sys.exit("game version %r: %s. Set CF_GAME_VERSION_TYPE or CF_GAME_VERSION_IDS." % (name, listed))
    return [found[0]["id"]]


def multipart(fields, file_field, file_path):
    boundary = uuid.uuid4().hex
    out = []
    for k, v in fields.items():
        out += [("--%s" % boundary).encode(), ('Content-Disposition: form-data; name="%s"' % k).encode(),
                b"", v.encode("utf-8")]
    out += [("--%s" % boundary).encode(),
            ('Content-Disposition: form-data; name="%s"; filename="%s"' % (file_field, Path(file_path).name)).encode(),
            b"Content-Type: application/zip", b"", Path(file_path).read_bytes()]
    out += [("--%s--" % boundary).encode(), b""]
    return b"\r\n".join(out), "multipart/form-data; boundary=%s" % boundary


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("zip")
    ap.add_argument("--version", required=True)
    ap.add_argument("--changelog", default="Stepwise/CHANGELOG.md")
    ap.add_argument("--dry-run", action="store_true", help="print the metadata, upload nothing")
    args = ap.parse_args()

    metadata = {
        "displayName": "Stepwise %s" % args.version,
        "releaseType": "beta" if "-" in args.version else "release",
        "changelog": changelog_section(args.changelog, args.version),
        "changelogType": "markdown",
        "relations": {"projects": [{"slug": "tomtom", "type": "optionalDependency"}]},
    }
    if args.dry_run:
        metadata["gameVersions"] = ["<looked up at upload>"]
        print(json.dumps(metadata, indent=2))
        return
    token = os.environ.get("CF_API_TOKEN")
    project = os.environ.get("CF_PROJECT_ID")
    if not token or not project:
        sys.exit("CF_API_TOKEN and CF_PROJECT_ID are needed")
    metadata["gameVersions"] = game_version_ids(token)
    body, ctype = multipart({"metadata": json.dumps(metadata)}, "file", args.zip)
    res = request("%s/projects/%s/upload-file" % (API, project), token, body, {"Content-Type": ctype})
    print("CurseForge file %s uploaded: Stepwise %s" % (res.get("id"), args.version))


if __name__ == "__main__":
    main()
