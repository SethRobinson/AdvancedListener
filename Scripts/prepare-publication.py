#!/usr/bin/env python3
"""Create a reviewable source snapshot. Never initializes Git, commits, or pushes."""
import argparse
import hashlib
import json
from pathlib import Path
import re
import shutil
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
ALLOWED_ROOTS = {".gitignore", "AGENTS.md", "LICENSE", "README.md", "AdvancedListener",
                 "AdvancedListenerTests", "AdvancedListener.xcodeproj", "Scripts", "docs"}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, default=ROOT / "build/publication-review/AdvancedListener")
    args = parser.parse_args()
    output = args.output.resolve()
    if output.exists():
        raise RuntimeError("Output already exists; choose a new --output directory to preserve the prior review")
    subprocess.run([sys.executable, str(ROOT / "Scripts/check-publication.py")], check=True)
    raw = subprocess.check_output(["git", "ls-files", "--cached", "--others", "--exclude-standard", "-z"], cwd=ROOT)
    paths = sorted(set(Path(p) for p in raw.decode().split("\0") if p))
    for path in paths:
        if path.parts[0] not in ALLOWED_ROOTS:
            raise RuntimeError(f"Review unexpected top-level file before export: {path}")
        if (ROOT / path).is_symlink():
            raise RuntimeError(f"Review symlink before export: {path}")
    output.mkdir(parents=True)
    for path in paths:
        if (ROOT / path).is_file():
            destination = output / path
            destination.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(ROOT / path, destination)
            destination.chmod(0o755 if (ROOT / path).stat().st_mode & 0o111 else 0o644)

    # Keep the maintainer's working checkout provisioned; clear identity only in the public copy.
    project = output / "AdvancedListener.xcodeproj/project.pbxproj"
    project.write_text(re.sub(r'DEVELOPMENT_TEAM = [A-Z0-9]+;', 'DEVELOPMENT_TEAM = "";', project.read_text()))
    agents = output / "AGENTS.md"
    agents.write_text(re.sub(r'^- Signing team:.*$',
        '- Signing: select your own development team for device installs. No signing credentials are included.',
        agents.read_text(), flags=re.MULTILINE))
    readme = output / "README.md"
    readme.write_text(readme.read_text().replace(
        "The checked-in signing team belongs to the author.",
        "No development team is selected in the public project."))

    report = output.parent / "snapshot-secrets.json"
    with (output.parent / "snapshot-scan.log").open("w") as log:
        subprocess.run(["gitleaks", "dir", str(output), "--redact=100", "--no-banner",
                        "--report-format=json", f"--report-path={report}"],
                       check=True, stdout=log, stderr=subprocess.STDOUT)
    manifest = []
    for path in sorted(output.rglob("*")):
        if path.is_file():
            manifest.append({"path": str(path.relative_to(output)), "bytes": path.stat().st_size,
                             "sha256": hashlib.sha256(path.read_bytes()).hexdigest()})
    (output.parent / "manifest.json").write_text(json.dumps(manifest, indent=2) + "\n")
    print(f"Prepared {len(manifest)} files for review: {output}")
    print("No .git directory, history, commit, remote, or upload was created.")


if __name__ == "__main__":
    try:
        main()
    except (RuntimeError, subprocess.CalledProcessError) as error:
        print(str(error), file=sys.stderr)
        sys.exit(1)
