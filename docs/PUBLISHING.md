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

The finished movie and poster are in `docs/media/`. The README currently uses a clickable poster linking to the MP4 in the repository. This works as a reviewable local link now and a file link after publishing; it does not promise an embedded README player.

For an inline GitHub player after approving the movie:

1. Upload `listening-demo.mp4` using GitHub's attachment control in an issue/PR draft. Uploading happens immediately; do this only when ready to make the file available.
2. Copy the generated `https://github.com/user-attachments/assets/...` URL into the README on its own line. Preview the rendered README to check playback. You do not need to submit the draft issue/comment.
3. Point the poster and download link to the same uploaded video. Once reviewed, the MP4 may be left out of Git to avoid growing repository history; retain the poster, generation scripts and demo notes.

[GitHub's attachment documentation](https://docs.github.com/en/get-started/writing-on-github/working-with-advanced-formatting/attaching-files) lists a 10 MB video limit for free plans and 100 MB for paid plans. H.264 MP4 is recommended for browser compatibility; this movie uses H.264/AAC with fast-start metadata and is below 10 MB. YouTube or a static host is another option: link the poster to its watch URL. A YouTube iframe is not a reliable GitHub README embed.

Nothing in the capture, render, or publication scripts uploads media. See [demo notes](DEMO.md) for how this movie was made, the caption fixes, and the checks applied to the unedited capture.
