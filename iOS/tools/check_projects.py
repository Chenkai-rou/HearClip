#!/usr/bin/env python3
import json, os, plistlib, subprocess
from pathlib import Path
from xml.etree import ElementTree
root = Path(__file__).resolve().parents[1]
os.chdir(root)

def validate(project):
    path = Path(project)
    obj = json.loads(subprocess.check_output(["plutil","-convert","json","-o","-",str(path/"project.pbxproj")]))
    objects = obj["objects"]
    main = objects[obj["rootObject"]]
    def check_file(ref, base):
        item = objects[ref]
        if item.get("sourceTree") != "<group>":
            return
        p = (base / item.get("path","")).resolve()
        if not p.is_relative_to(root) or not p.exists():
            raise ValueError(f"Missing local reference in {project}: {p}")
        for child in item.get("children",[]):
            check_file(child,p)
    check_file(main["mainGroup"],path.parent)
    for target in main["targets"]:
        for phase in objects[target]["buildPhases"]:
            for build in objects[phase]["files"]:
                assert objects[build]["fileRef"] in objects
        configs = objects[objects[target]["buildConfigurationList"]]["buildConfigurations"]
        for cfg in configs:
            settings = objects[cfg]["buildSettings"]
            if "INFOPLIST_FILE" in settings:
                info = plistlib.loads((path.parent / settings["INFOPLIST_FILE"]).read_bytes())
                assert "NSMicrophoneUsageDescription" not in info
                if objects[target]["name"] == "HearClip":
                    assert info["UIBackgroundModes"] == ["screen-capture"]
                    assert info["NSScreenCaptureUsageDescription"] and info["NSSpeechRecognitionUsageDescription"]
                else:
                    ext = info["NSExtension"]
                    assert ext["RPBroadcastProcessMode"] == "RPBroadcastProcessModeSampleBuffer"
                    assert ext["NSExtensionPointIdentifier"] == "com.apple.broadcast-services-upload"
    scheme = path/"xcshareddata"/"xcschemes"/(path.stem+".xcscheme")
    for entry in ElementTree.parse(scheme).iter("BuildableReference"):
        assert entry.get("BlueprintIdentifier") in main["targets"]
    print("PASS",project,"references, targets, capabilities and scheme")

validate("HearClip.xcodeproj")
validate("ReplayKitProbe/ReplayKitProbe.xcodeproj")
source = "\n".join(p.read_text() for p in Path("App").glob("*.swift"))
assert source.count("addStreamOutput(") == 1 and "type: .audio," in source
assert "showsMicrophoneControl = false" in source and "!filter.isMicrophoneEnabled" in source
assert "showsCameraControl = false" in source and "!filter.isCameraEnabled" in source
assert ".localOnly: true" in source and ".audioApp" in Path("ReplayKitProbe/Extension/SampleHandler.swift").read_text()
for term in ["AVAudioRecorder", "AVAudioEngine", "AVAudioFile(", "URLSession", "SCRecordingOutput", "type: .screen", "type: .microphone"]:
    assert term not in source, term
print("PASS static check of Apple input paths")
