"""Speech for the rooms: Hex writes down what people say, and Kokoro speaks what agents write.

worker.py DIR    The server leaves jobs in DIR and picks up the results:
  hear-ID.wav           -> hear-ID.txt    (the recording is deleted as soon as it is written down)
  say-ID.job            -> say-ID.wav     (the job is "<voice>\\t<sentence>"; kept five minutes for others in the room)
"""
import os, re, subprocess, sys, threading, time, wave
from concurrent.futures import ThreadPoolExecutor

DIR = sys.argv[1]
HOME = os.environ["ROOMS_VOICE"]                     # the folder with Kokoro's models
HEX = os.environ["ROOMS_HEX"]


def say_as():
    """Names Kokoro gets wrong: say-as.tsv beside the rooms, one "written<tab>spoken" per line."""
    try:
        with open(os.path.join(DIR, "..", "say-as.tsv"), encoding="utf-8") as f:
            rows = [line.rstrip("\n").split("\t") for line in f]
        return {r"\b" + re.escape(r[0]) + r"\b": r[1] for r in rows if len(r) == 2 and r[0]}
    except FileNotFoundError:
        return {}


SAY_AS = say_as()


def finish(path, data):
    with open(path + ".part", "wb") as f:
        f.write(data)
    os.replace(path + ".part", path)


def hear(name):
    wav = os.path.join(DIR, name)
    text = b""
    try:
        r = subprocess.run([HEX, "transcribe", wav], capture_output=True, stdin=subprocess.DEVNULL, timeout=60)
        if r.returncode == 0:
            text = r.stdout.strip()
        elif r.returncode != 4:                      # 4: no speech
            print("hear:", r.stderr.decode(errors="replace").strip(), file=sys.stderr, flush=True)
    except subprocess.TimeoutExpired:
        print("hear: took too long", file=sys.stderr, flush=True)
    finally:
        os.remove(wav)
        finish(wav[:-4] + ".txt", text)


def say(kokoro, name):
    import numpy as np
    job = os.path.join(DIR, name)
    with open(job, encoding="utf-8", errors="replace") as f:
        voice, _, text = f.read().partition("\t")
    for pattern, spoken in SAY_AS.items():
        text = re.sub(pattern, lambda _: spoken, text)
    try:
        samples, rate = kokoro.create(text, voice=voice, speed=1.0, lang="en-gb" if voice[0] == "b" else "en-us")
    except Exception as e:                           # nothing pronounceable: silence
        print("say:", e, file=sys.stderr, flush=True)
        samples, rate = np.zeros(2400), 24000
    out = job[:-4] + ".wav"
    with wave.open(out + ".part", "wb") as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(rate)
        w.writeframes((np.clip(samples, -1, 1) * 32767).astype("<i2").tobytes())
    os.replace(out + ".part", out)
    os.remove(job)


def speaker():
    from kokoro_onnx import Kokoro
    m = os.path.join(HOME, "models")
    kokoro = Kokoro(os.path.join(m, "kokoro-v1.0.onnx"), os.path.join(m, "voices-v1.0.bin"))
    while True:
        jobs = [n for n in os.listdir(DIR) if n.startswith("say-") and n.endswith(".job")]
        for n in sorted(jobs, key=lambda n: os.stat(os.path.join(DIR, n)).st_mtime_ns):
            say(kokoro, n)
        time.sleep(0.03)


def main():
    parent = os.getppid()
    voice = threading.Thread(target=speaker, daemon=True)
    voice.start()
    ears, taken, tick = ThreadPoolExecutor(3), set(), 0
    while voice.is_alive() and os.getppid() == parent:
        names = os.listdir(DIR)
        waiting = {n for n in names if n.startswith("hear-") and n.endswith(".wav")}
        for n in waiting - taken:
            ears.submit(hear, n)
        taken = waiting
        if tick % 100 == 0:                          # every few seconds: still here, and tidy up
            finish(os.path.join(DIR, "ready"), b"")
            for n in names:
                p = os.path.join(DIR, n)
                try:
                    if re.match(r"(say|hear)-", n) and time.time() - os.stat(p).st_mtime > 300:
                        os.remove(p)
                except FileNotFoundError:
                    pass
        tick += 1
        time.sleep(0.03)
    os._exit(1)


main()
