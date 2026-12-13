#!/usr/bin/env bash
# Publishes one app's APK to the release channel: a GitHub release in this repository, then its entry in feed.json.
#   ./publish.sh [--beta] ../wordline/build/Wordline.apk [notes.md] [notes-mn.md]
# --beta: the Beta channel (early versions, like JetBrains EAP). The notes are "What's new", in English and Mongolian.
# The GitHub token comes from the environment (GITHUB_TOKEN) or from `gh auth token`. It is only ever sent to
# api.github.com / uploads.github.com in a request header: never printed, never written to a file or a repository.
set -euo pipefail
ROOT=$(cd "$(dirname "$0")" && pwd)
REPO=${REPO:-Sambuu123/line-releases}
SDK=${ANDROID_HOME:-$HOME/Android/Sdk}; BT=$SDK/build-tools/36.0.0
CHANNEL=stable; if [ "${1:-}" = "--beta" ]; then CHANNEL=beta; shift; fi
APK=${1:?usage: ./publish.sh [--beta] path/to/App.apk [notes.md] [notes-mn.md]}; NOTES=${2:-}; NOTES_MN=${3:-}
TOKEN=${GITHUB_TOKEN:-$(command -v gh >/dev/null && gh auth token 2>/dev/null || true)}
[ -n "$TOKEN" ] || { echo "Set GITHUB_TOKEN (a token that may write releases to $REPO) or log in with gh." >&2; exit 1; }
auth() { printf 'Authorization: Bearer %s\n' "$TOKEN"; }   # passed to curl on stdin, so it is not in the process list

# 1. What the APK is, and whether it may be published.
BADGE=$("$BT/aapt2" dump badging "$APK")
PKG=$(sed -n "s/^package: name='\([^']*\)'.*/\1/p" <<<"$BADGE")
CODE=$(sed -n "s/.*versionCode='\([0-9]*\)'.*/\1/p" <<<"$BADGE")
VER=$(sed -n "s/.*versionName='\([^']*\)'.*/\1/p" <<<"$BADGE")
"$BT/apksigner" verify "$APK" >/dev/null 2>&1 || { echo "The APK's signature does not verify." >&2; exit 1; }
CERT=$("$BT/apksigner" verify --print-certs "$APK" 2>/dev/null | sed -n 's/.*certificate SHA-256 digest: //p' | head -1)
python3 -I - "$ROOT/feed.json" "$PKG" "$CODE" "$CERT" <<'PY'
import json, sys
feed, pkg, code, cert = json.load(open(sys.argv[1])), sys.argv[2], int(sys.argv[3]), sys.argv[4]
app = next((a for a in feed["apps"] if a["package"] == pkg), None)
if app is None: sys.exit(f"{pkg} is not in feed.json: add its entry (package, name, mono, subtitle, subtitle_mn, order) first.")
if cert != feed["signer"]: sys.exit(f"The APK is signed with {cert}, not the channel's key {feed['signer']}.")
have = max([r["code"] for r in app.get("releases", [])] + [app.get("latest", {}).get("code", 0)])
if code <= have: sys.exit(f"versionCode {code} is not newer than the published {have}.")
PY
NAME=$(python3 -I -c 'import json,sys; print(next(a["name"] for a in json.load(open(sys.argv[1]))["apps"] if a["package"]==sys.argv[2]).replace(" ", ""))' "$ROOT/feed.json" "$PKG")
TAG="${PKG#app.}-v$VER"; [ "$CHANNEL" = beta ] && PRE=true || PRE=false; FILE="$NAME-$VER.apk"
SHA=$(sha256sum "$APK" | cut -d' ' -f1); SIZE=$(stat -c %s "$APK")
echo "Publishing $PKG $VER (code $CODE) as $TAG"

# 2. The release and its APK (the feed still points at the old one until the upload is checked).
BODY=$(python3 -I -c 'import json,sys; print(json.dumps({"tag_name":sys.argv[1],"name":sys.argv[2],"prerelease":sys.argv[5]=="true","body":(open(sys.argv[3]).read() if sys.argv[3] else "")+"\n\nSHA-256: `"+sys.argv[4]+"`"}))' "$TAG" "$NAME $VER" "$NOTES" "$SHA" "$PRE")
ID=$(auth | curl -fsS -H @- -H "Accept: application/vnd.github+json" -d "$BODY" "https://api.github.com/repos/$REPO/releases" | python3 -I -c 'import json,sys; print(json.load(sys.stdin)["id"])')
auth | curl -fsS -H @- -H "Content-Type: application/vnd.android.package-archive" --data-binary "@$APK" \
  "https://uploads.github.com/repos/$REPO/releases/$ID/assets?name=$FILE" >/dev/null
URL="https://github.com/$REPO/releases/download/$TAG/$FILE"
GOT=$(curl -fsSL "$URL" | sha256sum | cut -d' ' -f1)
[ "$GOT" = "$SHA" ] || { echo "The uploaded file does not match (got $GOT); feed.json not changed." >&2; exit 1; }

# 3. The feed: Language Line sees the new version from now on.
python3 -I - "$ROOT/feed.json" "$PKG" "$VER" "$CODE" "$URL" "$SHA" "$SIZE" "$CHANNEL" "$NOTES" "$NOTES_MN" <<'PY'
import json, sys, datetime
p, pkg, ver, code, url, sha, size, channel, notes, notes_mn = sys.argv[1:]
read = lambda f: open(f).read().strip() if f else ""
feed = json.load(open(p))
for a in feed["apps"]:
    if a["package"] != pkg: continue
    rels = a.setdefault("releases", [])
    if "latest" in a: rels.append(dict(a.pop("latest"), channel="stable"))  # format 1 → 2
    rels.insert(0, {"version": ver, "code": int(code), "channel": channel, "date": datetime.date.today().isoformat(),
                    "notes": read(notes), "notes_mn": read(notes_mn), "url": url, "sha256": sha, "size": int(size)})
feed["v"] = 2
open(p, "w").write(json.dumps(feed, ensure_ascii=False, indent=2) + "\n")
PY
git -C "$ROOT" add feed.json
git -C "$ROOT" commit -q -m "$NAME $VER ($CHANNEL)"
git -C "$ROOT" push -q
echo "Published: $URL"
