#!/usr/bin/env python3
"""Scan publishable working files and Git history without printing secret values."""
import json
import re
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
BUILD = ROOT / "build"
SENSITIVE_SUFFIXES = {".pem", ".p8", ".p12", ".pfx", ".key", ".mobileprovision", ".log", ".jsonl"}
PRIVATE_DIRECTORIES = {"build", "DerivedData", "CrashLogs", "xcuserdata", "Recordings", "ConversationLogs", "LocalData"}
PRIVATE_TEXT = {
    "absolute personal path": re.compile(rb'/(?:Users|home|Volumes)/[^\s"<>]+'),
    "hard-coded device identifier": re.compile(rb'(?:DEVICE_ID|destination)[^\n]*[A-Fa-f0-9]{8}(?:-[A-Fa-f0-9]{4}){3}-[A-Fa-f0-9]{12}'),
    "hard-coded device name": re.compile(rb'^\s*DEVICE_NAME="\$\{DEVICE_NAME:-[^$}\n]+', re.MULTILINE),
}


def scan(label, arguments):
    report = BUILD / f"publication-{label}-secrets.json"
    log = BUILD / f"publication-{label}-scan.log"
    with log.open("w") as output:
        result = subprocess.run([
            "gitleaks", *arguments, "--redact=100", "--no-banner", "--no-color",
            "--report-format=json", f"--report-path={report}"
        ], cwd=ROOT, stdout=output, stderr=subprocess.STDOUT)
    if result.returncode not in (0, 1) or not report.exists():
        raise RuntimeError(f"{label} scan failed; see {log}")
    findings = json.loads(report.read_text()) or []
    print(f"{label}: {len(findings)} secret finding(s)")
    for finding in findings:
        print(f"  {finding['RuleID']}: {finding['File']}:{finding['StartLine']}")
    return result.returncode == 0 and not findings


def main():
    if not shutil.which("gitleaks"):
        raise RuntimeError("Install Gitleaks first: brew install gitleaks")
    BUILD.mkdir(exist_ok=True)
    raw = subprocess.check_output([
        "git", "ls-files", "--cached", "--others", "--exclude-standard", "-z"
    ], cwd=ROOT)
    files = sorted(set(Path(p) for p in raw.decode().split("\0") if p))
    blocked = [p for p in files if p.suffix.lower() in SENSITIVE_SUFFIXES
               or p.name.lower() in {"agents_local.md", "agents_secret.md"}
               or p.name == ".env" or p.name.startswith(".env.")
               or set(p.parts) & PRIVATE_DIRECTORIES]
    for path in blocked:
        print(f"Review private/credential file before publishing: {path}")
    if blocked:
        return 1
    private_hits = []
    for path in files:
        original = ROOT / path
        if not original.is_file() or original.is_symlink():
            continue
        data = original.read_bytes()
        if b"\0" in data[:4096]:
            continue
        for label, pattern in PRIVATE_TEXT.items():
            if pattern.search(data):
                private_hits.append(path)
                print(f"Review {label}: {path}")
    history_ok = scan("history", ["git", str(ROOT), "--log-opts=--all --full-history"])
    with tempfile.TemporaryDirectory(prefix="publication-scan-", dir=BUILD) as directory:
        destination = Path(directory)
        for relative in files:
            original = ROOT / relative
            if original.is_symlink():
                raise RuntimeError(f"Review symlink before publishing: {relative}")
            if original.is_file():
                target = destination / relative
                target.parent.mkdir(parents=True, exist_ok=True)
                shutil.copyfile(original, target)
        working_ok = scan("working", ["dir", str(destination)])
    print(f"Reviewed {len(files)} tracked/non-ignored paths. Reports: {BUILD}")
    return 0 if history_ok and working_ok and not blocked and not private_hits else 1


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (RuntimeError, subprocess.CalledProcessError) as error:
        print(str(error), file=sys.stderr)
        sys.exit(2)
