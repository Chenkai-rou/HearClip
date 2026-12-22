#!/usr/bin/env python3
"""Generate speech fixtures locally on macOS. No playback, upload, or changes to system audio."""
import argparse
from pathlib import Path
import shutil
import subprocess
import tempfile
import wave

SPEECH = {
    "zh-CN": ("Tingting", "请把会议安排在星期三上午九点。地点是图书馆。最后一个词是蓝色。"),
    "en-US": ("Samantha", "Please move the meeting to Wednesday at nine in the morning. "
                             "We will meet at the library. The final word is blue."),
}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("destination", type=Path, help="new directory for both WAVs")
    parser.add_argument("--zh", default=SPEECH["zh-CN"][0], help="installed Mandarin voice")
    parser.add_argument("--en", default=SPEECH["en-US"][0], help="installed English voice")
    args = parser.parse_args()
    if not (shutil.which("say") and shutil.which("afconvert")):
        parser.error("This optional step requires macOS say and afconvert")
    if args.destination.exists():
        parser.error("Choose a new directory. Existing content will not be replaced.")
    with tempfile.TemporaryDirectory(prefix="hearclip-speech-") as temp:
        files = []
        for locale, voice in (("zh-CN", args.zh), ("en-US", args.en)):
            phrase = SPEECH[locale][1]
            source = Path(temp) / (locale + ".aiff")
            target = source.with_suffix(".wav")
            subprocess.run(["say", "-v", voice, "-o", str(source), phrase], check=True)
            subprocess.run(["afconvert", "-f", "WAVE", "-d", "LEI16@16000", "-c", "1",
                            str(source), str(target)], check=True)
            with wave.open(str(target), "rb") as audio:
                if (audio.getnchannels(), audio.getsampwidth(), audio.getframerate()) != (1, 2, 16000):
                    parser.error("Unexpected WAV format: " + locale)
                if audio.getnframes() < 16000 or not any(audio.readframes(audio.getnframes())):
                    parser.error("Empty speech sample: " + locale)
                print("%s %.2f seconds" % (target.name, audio.getnframes() / 16000))
            files.append(target)
        args.destination.mkdir(parents=True)
        for path in files:
            shutil.copyfile(path, args.destination / path.name)


if __name__ == "__main__":
    main()
