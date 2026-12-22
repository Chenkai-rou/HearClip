#!/usr/bin/env python3
"""Cross-publish a self-contained x64 WPF app and build a per-user NSIS installer."""
import hashlib, os, shutil, subprocess, sys
from pathlib import Path
from xml.etree import ElementTree
root = Path(__file__).resolve().parents[1]
os.chdir(root)
version = ElementTree.parse('Directory.Build.props').findtext('.//Version')
def run(*args):
    subprocess.run(args, check=True)

def digest(file):
    h = hashlib.sha256()
    with file.open('rb') as f:
        for part in iter(lambda: f.read(1024 * 1024), b''):
            h.update(part)
    return h.hexdigest()

run(sys.executable, 'tools/assets.py', '--check')
run('dotnet', 'restore', 'src/Desktop', '--locked-mode')
run('dotnet', 'restore', 'tests', '--locked-mode')
run('dotnet', 'run', '--project', 'tests', '--no-restore', '--', 'QA')
out = root / 'artifacts/publish'
if out.is_symlink():
    raise SystemExit("Refusing symlink for publish directory")
if out.is_dir():
    if not (out / 'HearClip.deps.json').is_file():
        raise SystemExit("Unexpected publish directory")
    shutil.rmtree(out)
run('dotnet', 'publish', 'src/Desktop', '-c', 'Release', '--no-restore', '-r', 'win-x64',
    '--self-contained', 'true', '-o', str(out))
for rel in ['HearClip.exe','HearClip.dll','coreclr.dll','hostfxr.dll','hostpolicy.dll',
            'PresentationFramework.dll','NAudio.Wasapi.dll','sherpa-onnx.dll',
            'sherpa-onnx-c-api.dll','onnxruntime.dll','models/en/decoder.onnx','models/zh/encoder.int8.onnx']:
    if not (out / rel).is_file():
        raise SystemExit("Missing in package: " + rel)
shutil.copyfile(root.parent / 'LICENSE', out / 'Licenses' / 'HearClip-MIT.txt')
files = sorted(x for x in out.rglob('*') if x.is_file())
folders = sorted((x for x in out.rglob('*') if x.is_dir()),key=lambda x: -len(x.parts))
with open('artifacts/delete-files.nsh','w',encoding='utf-8-sig') as inc:
    for verb,paths in [('Delete',files),('RMDir',folders)]:
        for item in paths:
            name = str(item.relative_to(out)).replace('/', '\\')
            if any(c in name for c in '"$*?'):
                raise SystemExit('Unsafe NSIS filename')
            inc.write(f'{verb} "$INSTDIR\\{name}"\n')
Path('dist').mkdir(exist_ok=True)
run(os.environ.get('MAKENSIS','makensis'), '-V2' if os.name != 'nt' else '/V2',
    ('-D' if os.name != 'nt' else '/D')+'VERSION='+version, 'tools/HearClip.nsi')
installer = root / 'dist' / f'HearClip-Windows-x64-{version}-preview.2-Setup.exe'
# Preserve QA/payload.sha256 as evidence for the published release.
# The PowerShell checker reads the manifest next to its own script.
shutil.copyfile('QA/Test-Install.ps1', 'dist/Test-Install.ps1')
Path('dist/payload.sha256').write_text(''.join(digest(p)+'  '+p.relative_to(out).as_posix()+'\n' for p in files))
Path('dist/SHA256SUMS.txt').write_text(digest(installer)+'  '+installer.name+'\n')
print('Built',installer.name,installer.stat().st_size,'bytes;',len(files),'files')
