# Publishing and media

## Before pushing

Install [Gitleaks](https://github.com/gitleaks/gitleaks) (on macOS: `brew install gitleaks`), then run:

```sh
python3 Scripts/check-publication.py
git status --short
git diff --check
```

The check scans all reachable Git history for secrets and the current tracked/non-ignored files, including uncommitted changes, for secrets and common personal paths/device defaults. Reports stay in ignored `build/` and secret values are redacted. A clean automated scan reduces risk; it does not prove the absence of every possible credential or private document.

Do not publish build output, Xcode user data, signing credentials, API keys, real conversation logs, launch logs, or private recordings. `.gitignore` does not remove files already committed. If a real credential is found in history, revoke it and clean the history before pushing; deleting only the latest copy is insufficient.

Review bundled assets too. The author has chosen to include the About screen's family photo with EXIF/XMP metadata removed. Keep metadata out when replacing it. The smoke WAVs are synthetic test speech, not private conversations; their generation scripts and reference text are in the repository. Regenerated assets from outside services must be suitable for redistribution under the terms used to generate them.

The signing team and bundle IDs are identifiers, not signing secrets. Contributors must use their own team and provisioning when installing on devices.

`python3 Scripts/strip_image_metadata.py path/to/image.png` removes PNG/JPEG metadata without re-encoding pixels. It preserves color profiles and refuses to drop non-default orientation. The screenshot script applies this automatically. The included photo and icons have also been cleaned.

## Prepare a fresh source snapshot

```sh
python3 Scripts/prepare-publication.py
```

This writes `build/publication-review/AdvancedListener/` for inspection, plus a SHA-256 file manifest alongside it. Use `--output` with a fresh directory for another review. It never initializes a repository, commits, or uploads anything. Build output, ignored files, Git history, and Xcode user state are excluded. The exported project's development team is cleared; the maintainer's working signing configuration is preserved.

The original local history contains device details and older photo metadata. Use a fresh initial commit from the reviewed export when publication is approved. Do not push the original history. Re-run the export after any edits so the reviewed snapshot matches what will be published.

## README screenshots

```sh
python3 Scripts/capture-readme-media.py
```

Requires Xcode and an installed iOS simulator runtime with iPad support. The script selects a compatible iPad device type. Install `ffmpeg` to also regenerate the GIF slideshow.

The script copies the app into an ignored temporary build directory and appends `docs/preview/DocumentationPreview.swift` to that copy. It replaces initialization with authored sample content, skips key loading, API requests, and listening automation, disables UI interaction, and uses isolated settings. Production app sources are unchanged. The fixture is not included in the app target.

A fresh simulator is created and deleted for each run. App termination and simulator cleanup run on success, failure, and interrupt. The script captures the actual SwiftUI views and writes three PNGs plus an optional GIF under `docs/images/`. Inspect every output before committing. The README must keep the sample-content label: these assets show UI, not measured translation quality or latency.

## README video hosting

The README poster and both play links open the published MP4 in the browser's video player. They use jsDelivr's GitHub endpoint pinned to the commit containing the movie. The separate download link goes to GitHub. A relative link to the MP4 opens GitHub’s file viewer and can leave readers without playback controls.

When replacing the movie, run the renderer to generate the MP4 and the screenshot with its play button. Once the movie commit is public, update the README playback and download URLs to that commit. Check the playback URL in a signed-out browser: press Play, seek into the French conversation, and check that it resumes. A byte-range request should return HTTP 206 and `Content-Type: video/mp4`.

See [demo notes](DEMO.md) for the recording and [media credits](MEDIA-CREDITS.md) for the soundtrack license.
