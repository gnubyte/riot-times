#!/usr/bin/env python3
"""Generate the game's sound effects with ElevenLabs text-to-sound.

    ELEVENLABS_API_KEY=... python tools/gen_sfx.py                 # every sound missing on disk
    python tools/gen_sfx.py --key-file PATH --only shot_ar,step     # just these
    python tools/gen_sfx.py --force --only explosion                # re-roll one sound

Prompts, lengths, takes and loop flags live in tools/sfx_prompts.json. Raw takes are cached
(--raw-dir, never committed) so re-processing is free; only missing takes are requested.
Post-processing (numpy): stereo to mono, leading silence trimmed so transients land on the frame
they are triggered, tails faded, loops made seamless with an equal-power crossfade, and each sound
matched to the loudness its synthesized predecessor had (tools/synth_levels.json, written by
tools/measure_synth.gd) so the in-game volume_db mix still holds. Output: audio/sfx/<name>.wav
(44.1 kHz mono 16-bit) plus <name>_2.wav ... for extra takes. The API key is never written anywhere.
"""
import argparse
import concurrent.futures as cf
import json
import os
import sys
import time
import urllib.error
import urllib.request
import wave

import numpy as np

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
API = "https://api.elevenlabs.io/v1/sound-generation?output_format=pcm_44100"
SR = 44100


def request_take(key, text, seconds, loop, influence, tries=6):
    body = {"text": text, "duration_seconds": max(0.5, min(30.0, seconds)), "prompt_influence": influence,
            "model_id": "eleven_text_to_sound_v2", "loop": bool(loop)}
    delay = 3.0
    for attempt in range(tries):
        req = urllib.request.Request(API, data=json.dumps(body).encode(), method="POST",
                                     headers={"xi-api-key": key, "Content-Type": "application/json", "User-Agent": "sfx-batch/1.0"})
        try:
            with urllib.request.urlopen(req, timeout=180) as r:
                return r.read(), int(r.headers.get("character-cost", "0") or 0)
        except urllib.error.HTTPError as e:
            msg = e.read()[:300]
            if e.code in (429, 500, 502, 503, 504) and attempt < tries - 1:
                time.sleep(delay)
                delay *= 1.8
                continue
            raise RuntimeError("HTTP %d: %s" % (e.code, msg))
        except urllib.error.URLError:
            if attempt < tries - 1:
                time.sleep(delay)
                delay *= 1.8
                continue
            raise


def to_mono(raw):
    x = np.frombuffer(raw, dtype="<i2").astype(np.float64) / 32768.0
    if x.size % 2 == 0:
        x = x.reshape(-1, 2).mean(axis=1)    # the API returns interleaved stereo
    return x


def envelope(x, win):
    # moving maximum of |x| (win samples), cheap and good enough for gating
    a = np.abs(x)
    n = a.size
    pad = np.concatenate([a, np.zeros(win)])
    out = np.zeros(n)
    step = max(1, win // 4)
    for s in range(0, n, step):
        out[s:s + step] = pad[s:s + win].max()
    return out


def active_rms(x, peak):
    gate = peak * 0.01
    on = x[np.abs(x) > gate]
    return float(np.sqrt(np.mean(on * on))) if on.size else 0.0


def process(x, loop, target_rms):
    peak = float(np.abs(x).max()) or 1e-9
    if loop:
        c = int(min(1.0 * SR, x.size // 4))
        y = x[: x.size - c].copy()
        t = np.linspace(0.0, 1.0, c, endpoint=False)
        y[:c] = x[:c] * np.sin(t * np.pi / 2.0) + x[x.size - c:] * np.cos(t * np.pi / 2.0)
        x = y
    else:
        env = envelope(x, int(0.001 * SR))
        on = np.nonzero(env > max(0.003, 0.03 * peak))[0]
        start = max(0, int(on[0]) - int(0.003 * SR)) if on.size else 0
        tail = np.nonzero(env > max(0.002, 0.01 * peak))[0]
        end = min(x.size, int(tail[-1]) + int(0.08 * SR)) if tail.size else x.size
        x = x[start:end].copy()
        fi = min(int(0.002 * SR), x.size)
        x[:fi] *= np.linspace(0.0, 1.0, fi)
        fo = min(int(0.06 * SR), x.size // 4)
        if fo > 0:
            x[-fo:] *= np.linspace(1.0, 0.0, fo) ** 2
    peak = float(np.abs(x).max()) or 1e-9
    cur = active_rms(x, peak) or 1e-9
    gain = target_rms / cur
    gain = min(gain, 0.97 / peak)
    return np.clip(x * gain, -1.0, 1.0)


def write_wav(path, x):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    pcm = (np.clip(x, -1.0, 1.0) * 32767.0).astype("<i2").tobytes()
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(pcm)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--only", default="", help="comma list of sound names")
    ap.add_argument("--force", action="store_true", help="request new takes even if cached")
    ap.add_argument("--raw-dir", default=os.path.join(ROOT, "tools", ".sfx_raw"))
    ap.add_argument("--out-dir", default=os.path.join(ROOT, "audio", "sfx"))
    ap.add_argument("--key-file", default="")
    ap.add_argument("--jobs", type=int, default=3)
    ap.add_argument("--process-only", action="store_true", help="re-process cached takes, request nothing")
    a = ap.parse_args()
    spec = json.load(open(os.path.join(ROOT, "tools", "sfx_prompts.json"), encoding="utf-8"))["sounds"]
    levels_path = os.path.join(ROOT, "tools", "synth_levels.json")
    levels = json.load(open(levels_path, encoding="utf-8")) if os.path.exists(levels_path) else {}
    names = [n for n in a.only.split(",") if n] or list(spec.keys())
    key = os.environ.get("ELEVENLABS_API_KEY", "")
    if a.key_file:
        key = open(a.key_file, encoding="utf-8").read().strip()
    os.makedirs(a.raw_dir, exist_ok=True)

    jobs = []
    for n in names:
        s = spec[n]
        for v in range(1, int(s.get("variants", 1)) + 1):
            jobs.append((n, v))

    def raw_path(n, v):
        return os.path.join(a.raw_dir, "%s_%d.pcm" % (n, v))

    todo = [(n, v) for n, v in jobs if a.force or not os.path.exists(raw_path(n, v))]
    if todo and not a.process_only:
        if not key:
            sys.exit("no API key: set ELEVENLABS_API_KEY or pass --key-file")
        cost = 0
        def work(job):
            n, v = job
            s = spec[n]
            data, c = request_take(key, s["prompt"], float(s["seconds"]), s.get("loop", False), float(s.get("influence", 0.5)))
            open(raw_path(n, v), "wb").write(data)
            return n, v, c
        with cf.ThreadPoolExecutor(max_workers=a.jobs) as ex:
            for fut in cf.as_completed([ex.submit(work, j) for j in todo]):
                try:
                    n, v, c = fut.result()
                    cost += c
                    print("got %-16s take %d  (%d credits)" % (n, v, c), flush=True)
                except Exception as e:
                    print("FAILED:", e, flush=True)
        print("credits used this run:", cost, flush=True)

    report = []
    for n, v in jobs:
        rp = raw_path(n, v)
        if not os.path.exists(rp):
            report.append("%-16s take %d  MISSING" % (n, v))
            continue
        s = spec[n]
        x = to_mono(open(rp, "rb").read())
        lv = levels.get(n, {})
        target = float(lv.get("rms", 0.1))
        target = min(max(target, 0.04), 0.28)       # keep everything audible and under control
        if "rms" in s:
            target = float(s["rms"])                # per-sound override from the prompt list
        y = process(x, s.get("loop", False), target)
        out = os.path.join(a.out_dir, n + (".wav" if v == 1 else "_%d.wav" % v))
        write_wav(out, y)
        peak = float(np.abs(y).max())
        report.append("%-16s take %d  %.2fs  peak %.2f  rms %.3f" % (n, v, y.size / SR, peak, active_rms(y, peak)))
    print("\n".join(report))


if __name__ == "__main__":
    main()
