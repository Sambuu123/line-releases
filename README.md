# line-releases

The public release channel of the *line apps. Source code stays in each app's own (private) repository; only
release APKs and `feed.json` are here.

- **`feed.json`** (format 2): every app (package, name, subtitles, order) and all its `releases`, newest first:
  version, versionCode, channel (`stable` / `beta`), date, notes ("What's new", English and Mongolian), URL, SHA-256,
  size. Keeping every release is what lets Language Line roll back. `signer` is the SHA-256 of the certificate every
  APK must be signed with.
  Language Line reads it from `https://raw.githubusercontent.com/Sambuu123/line-releases/main/feed.json`.
- **Releases**: one GitHub release per app version, tagged `<app>-v<version>` (e.g. `wordline-v1.7.0`), with the APK.

## Publishing a version

1. Build and test it in its own repository (e.g. `wordline/`: `./test.sh`, `./build-sdk.sh`).
2. `./publish.sh ../wordline/build/Wordline-debug.apk notes.md notes-mn.md`
   (`--beta` first for the Beta channel: Language Line offers it only to people who chose Beta for that app.)

`publish.sh` refuses an APK whose package is not in the feed, whose versionCode is not newer, or whose signer is not
`signer`. It uploads the APK, downloads it back to check the SHA-256, and only then updates `feed.json`.
The token comes from `GITHUB_TOKEN` or `gh auth token` and is never written anywhere.

A new app: add its entry to `feed.json` (without `latest`) and push; Language Line shows it as "Coming soon" until
its first release.
