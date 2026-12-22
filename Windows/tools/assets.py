#!/usr/bin/env python3
"""Prepare pinned, unmodified offline assets at build time. Python 3.9+."""
import argparse
import hashlib
import os
from pathlib import Path
import shutil
import subprocess
import urllib.error
import tempfile
import urllib.request
import json

root = Path(__file__).resolve().parents[1]
manifest = json.loads((root / 'tools' / 'assets.lock.json').read_text(encoding='utf-8'))

def digest(path):
    result = hashlib.sha256()
    with path.open('rb') as f:
        for part in iter(lambda: f.read(1024 * 1024), b''):
            result.update(part)
    return result.hexdigest()

def prepare(entry, cache, check):
    target = root / entry['dest']
    sha = entry['sha256']
    if target.is_file() and digest(target) == sha:
        print('OK', entry['dest'])
        return
    if check:
        raise SystemExit('Missing or damaged: ' + entry['dest'])
    target.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=target.parent) as tmp:
        stage = Path(tmp) / 'asset'
        # Accept either the original upstream names or a prepared checkout.
        candidates = [cache / entry[k] for k in ('dest','file')] if cache else []
        cached = next((f for f in candidates if f.is_file()), None)
        if cached is not None:
            shutil.copyfile(cached, stage)
        else:
            print('Fetching', entry['source'], flush=True)
            try:
                with urllib.request.urlopen(entry['source'], timeout=120) as src, stage.open('wb') as dst:
                    shutil.copyfileobj(src, dst, 1024 * 1024)
            except (urllib.error.URLError, TimeoutError):
                # Some Python installations lack the platform CA bundle.
                # Keep TLS verification on and check the pinned digest below.
                if not shutil.which('curl'):
                    raise
                subprocess.run(['curl','--fail','--location','--proto','=https',
                                '--proto-redir','=https','--retry','2','--max-time','600',
                                '--output',str(stage),entry['source']],check=True)
        if digest(stage) != sha:
            raise SystemExit('SHA-256 mismatch: ' + entry['dest'])
        os.replace(stage, target)

parser = argparse.ArgumentParser()
parser.add_argument('--check', action='store_true')
parser.add_argument('--cache', type=Path)
args = parser.parse_args()
for entry in manifest:
    prepare(entry, args.cache, args.check)
