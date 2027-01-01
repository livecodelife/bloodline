"""Kokoro voice, running locally.

speaker.py VOICE_DIR RUN_DIR   read "<id>\\t<sentence>" lines on stdin, write RUN_DIR/audio-<id>.wav

VOICE_DIR has Kokoro's models, and may have say-as.tsv for names it gets wrong: "written<tab>spoken" per line.
"""
import os, re, sys, wave

VOICE = os.environ.get("VOICE_CALL_VOICE", "am_michael")


def say_as(voice_dir):
    try:
        with open(os.path.join(voice_dir, "say-as.tsv"), encoding="utf-8") as f:
            rows = [line.rstrip("\n").split("\t") for line in f]
        return {r"\b" + re.escape(r[0]) + r"\b": r[1] for r in rows if len(r) == 2 and r[0]}
    except FileNotFoundError:
        return {}


def write_wav(path, rate, data):
    with wave.open(path + ".part", "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(rate)
        w.writeframes(data)
    os.replace(path + ".part", path)


def skipped(run_dir):
    try:
        with open(os.path.join(run_dir, "skip")) as f:
            return int(f.read())
    except (OSError, ValueError):
        return 0


def serve(voice_dir, run_dir):
    import numpy as np
    from kokoro_onnx import Kokoro
    m = os.path.join(voice_dir, "models")
    kokoro = Kokoro(os.path.join(m, "kokoro-v1.0.onnx"), os.path.join(m, "voices-v1.0.bin"))
    names = say_as(voice_dir)
    for line in sys.stdin:
        job, _, text = line.rstrip("\n").partition("\t")
        if not job.isdigit():
            continue
        if int(job) <= skipped(run_dir):             # interrupted: nobody is waiting for this one
            continue
        for pattern, spoken in names.items():
            text = re.sub(pattern, lambda _: spoken, text)
        path = os.path.join(run_dir, "audio-%s.wav" % job)
        try:
            samples, rate = kokoro.create(text, voice=VOICE, speed=1.0, lang="en-us")
            write_wav(path, rate, (np.clip(samples, -1, 1) * 32767).astype("<i2").tobytes())
        except Exception as e:                       # nothing pronounceable: play silence
            print("voice: %s" % e, file=sys.stderr, flush=True)
            write_wav(path, 24000, b"\0\0" * 2400)


if __name__ == "__main__":
    serve(sys.argv[1], sys.argv[2])
