#!/usr/bin/env python3
"""Offline repository checks. Optional --results compares freshly generated native snapshots."""
import argparse
import csv
import hashlib
import json
import re
import sys
import wave
from collections import Counter
from pathlib import Path
from urllib.parse import unquote

ROOT = Path(__file__).resolve().parents[1]
PORTS = ("Windows", "Android", "iOS")


def require(ok, message):
    if not ok:
        raise ValueError(message)


def unique(pairs):
    obj = dict(pairs)
    require(len(obj) == len(pairs), "Duplicate JSON key")
    return obj


def load(path):
    return json.loads(path.read_text(encoding="utf-8"), object_pairs_hook=unique)


def rows(path):
    with path.open(encoding="utf-8-sig", newline="") as file:
        fields, *items = csv.reader(file)
    require(len(fields) == 17 and all(len(r) == len(fields) for r in items), str(path))
    return items


def check_downloads(artifacts):
    checksums = {}
    for line in (ROOT / "docs/SHA256SUMS.txt").read_text(encoding="ascii").splitlines():
        match = re.fullmatch(r"([0-9a-f]{64})  (HearClip(?:\.ipa|-[a-zA-Z0-9._-]+))", line)
        require(match, "Malformed download checksum")
        digest, filename = match.groups()
        require(filename not in checksums, f"Duplicate checksum for {filename}")
        checksums[filename] = digest
    require(checksums, "Empty checksum list")
    for path in artifacts:
        require(path.name in checksums, f"Unknown release filename: {path.name}")
        require(path.is_file(), f"Missing download: {path}")
        sha = hashlib.sha256()
        with path.open("rb") as stream:
            for block in iter(lambda: stream.read(1024 * 1024), b""):
                sha.update(block)
        require(sha.hexdigest() == checksums[path.name], f"SHA-256 mismatch: {path.name}")
        print(f"PASS SHA-256 {path.name}")


def validate(results):
    table = rows(ROOT / "docs/acceptance.csv")
    require(len(table) == 78 and len({tuple(r[:2]) for r in table}) == 78, "Acceptance IDs")
    known = {"未测", "通过", "受限", "失败", "不适用"}
    require(all(r[7] in known for r in table), "Unknown result")
    fixtures = load(ROOT / "Windows/QA/transcript-cases.json")
    expected = {item["id"]: item["expected"] for item in fixtures["cases"]}
    require(len(expected) == len(fixtures["cases"]) == 25, "Missing or repeated case ID")
    require(Counter(item["group"] for item in fixtures["cases"]) == {"app": 21, "helper": 4}, "Case groups")
    tone = (ROOT / "Windows/QA/probe.wav").read_bytes()
    for platform in PORTS:
        qa = ROOT / platform / "QA"
        local = rows(qa / "验收矩阵.csv")
        require(len(local) == 26 and local == [r for r in table if r[0] == platform], platform + " matrix")
        require(load(qa / "transcript-cases.json") == fixtures, platform + " fixture drift")
        probe = qa / "probe.wav"
        require(probe.read_bytes() == tone, platform + " probe drift")
        with wave.open(str(probe), "rb") as f:
            require((f.getframerate(), f.getnchannels(), f.getsampwidth(), f.getnframes()) ==
                    (16000, 1, 2, 64000), "Probe format")
        if platform in results:
            actual = load(qa / "results.json")
            wrong = sorted(k for k in expected if actual.get(k) != expected[k])
            require(actual == expected, f"{platform} unexpected result keys or values: {wrong}")
            print(f"PASS {platform} 25 native snapshots")
    require((ROOT / "Android/testplayer/src/main/assets/probe.wav").read_bytes() == tone,
            "Test player tone drift")
    print("PASS 78 acceptance records, 25 shared fixtures and 4 tone files")
    expected_models = None
    for platform, notices in [("Windows", "Licenses"), ("Android", "app/src/main/assets/licenses")]:
        root = ROOT / platform
        lock = load(root / "tools/assets.lock.json")
        require(lock == load(root / notices / "assets.lock.json"), platform + " license manifest drift")
        require(len(lock) == (9 if platform == "Android" else 8), "Asset count")
        require(len({i["dest"] for i in lock}) == len(lock), "Duplicate asset")
        models = {}
        for entry in lock:
            require(entry["source"].startswith("https://"), "Unsecured asset URL")
            require(re.fullmatch("[a-f0-9]{64}", entry["sha256"]), "Missing SHA-256")
            dest = (root / entry["dest"]).resolve()
            require(root in dest.parents, "Asset outside platform")
            if entry["file"].startswith("models/"):
                models[entry["file"]] = entry["sha256"]
        require(len(models) == 8, "Model count")
        if expected_models is None:
            expected_models = models
        require(models == expected_models, "Platform model mismatch")
    print("PASS model hashes and third-party manifests")
    files = [*ROOT.glob("*.md"), *ROOT.glob("*/*.md"), *ROOT.glob("*/QA/*.md")]
    for file in files:
        for ref in re.findall(r'(?:\]\(|<img src="|<a href=")([^)"]+)', file.read_text(encoding="utf-8")):
            if ref.startswith(("https://", "http://", "#", "mailto:")):
                continue
            target = (file.parent / unquote(ref.split("#", 1)[0])).resolve()
            require((ROOT in target.parents or target == ROOT) and target.exists(),
                    f"{file.relative_to(ROOT)} missing {ref}")
    print(f"PASS local links in {len(files)} Markdown files")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--results", choices=PORTS, nargs="+", default=[])
    parser.add_argument("--artifact", type=Path, action="append", default=[], metavar="FILE",
                        help="Verify a downloaded release against docs/SHA256SUMS.txt. Repeat for multiple files.")
    args = parser.parse_args()
    try:
        check_downloads(args.artifact)
        if args.results or not args.artifact:
            validate(args.results)
    except (OSError, ValueError, KeyError) as err:
        sys.exit(f"FAIL {err}")
