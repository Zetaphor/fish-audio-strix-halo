#!/usr/bin/env python3
"""Benchmark Fish Audio S2 TTS and compute real-time factor (RTF).

RTF = wall_time / audio_duration
  RTF < 1  → faster than real-time
  RTF == 1 → exactly real-time
  RTF > 1  → slower than real-time
"""

import io
import json
import struct
import sys
import time
import urllib.request

API_URL = "http://127.0.0.1:8095/v1/tts"

SENTENCES = [
    "Hello world.",
    "The quick brown fox jumps over the lazy dog.",
    "In a hole in the ground there lived a hobbit.",
    (
        "Scientists have discovered a new species of deep-sea fish "
        "that can survive at pressures exceeding one thousand atmospheres."
    ),
    (
        "To be or not to be, that is the question. Whether 'tis nobler "
        "in the mind to suffer the slings and arrows of outrageous fortune, "
        "or to take arms against a sea of troubles, and by opposing, end them."
    ),
]


def wav_duration(data: bytes) -> float:
    """Parse a PCM WAV header and return duration in seconds."""
    if data[:4] != b"RIFF" or data[8:12] != b"WAVE":
        raise ValueError("Not a valid WAV file")
    offset = 12
    while offset < len(data) - 8:
        chunk_id = data[offset : offset + 4]
        chunk_size = struct.unpack_from("<I", data, offset + 4)[0]
        if chunk_id == b"fmt ":
            channels = struct.unpack_from("<H", data, offset + 10)[0]
            sample_rate = struct.unpack_from("<I", data, offset + 12)[0]
            bits_per_sample = struct.unpack_from("<H", data, offset + 22)[0]
        elif chunk_id == b"data":
            num_samples = chunk_size // (channels * bits_per_sample // 8)
            return num_samples / sample_rate
        offset += 8 + chunk_size
    raise ValueError("Could not find data chunk")


def tts_request(text: str) -> tuple[bytes, float]:
    """Send a TTS request, return (wav_bytes, wall_seconds)."""
    payload = json.dumps({"text": text, "format": "wav"}).encode()
    req = urllib.request.Request(
        API_URL,
        data=payload,
        headers={"Content-Type": "application/json"},
    )
    start = time.monotonic()
    with urllib.request.urlopen(req, timeout=1800) as resp:
        wav = resp.read()
    elapsed = time.monotonic() - start
    return wav, elapsed


def main():
    p = lambda *a, **kw: print(*a, **kw, flush=True)

    p("Fish Audio S2 — TTS Benchmark")
    p("=" * 72)
    p(f"{'#':>2}  {'Chars':>5}  {'Wall (s)':>9}  {'Audio (s)':>9}  {'RTF':>7}  Text")
    p("-" * 72)

    total_wall = 0.0
    total_audio = 0.0

    for i, text in enumerate(SENTENCES, 1):
        try:
            wav, wall = tts_request(text)
            dur = wav_duration(wav)
        except Exception as e:
            p(f"{i:>2}  {len(text):>5}  {'ERROR':>9}  {'-':>9}  {'-':>7}  {text[:50]}...")
            print(f"    {e}", file=sys.stderr, flush=True)
            continue

        rtf = wall / dur if dur > 0 else float("inf")
        total_wall += wall
        total_audio += dur

        preview = text if len(text) <= 50 else text[:47] + "..."
        p(f"{i:>2}  {len(text):>5}  {wall:>9.2f}  {dur:>9.2f}  {rtf:>7.2f}  {preview}")

    p("-" * 72)
    if total_audio > 0:
        avg_rtf = total_wall / total_audio
        p(f"{'':>2}  {'TOTAL':>5}  {total_wall:>9.2f}  {total_audio:>9.2f}  {avg_rtf:>7.2f}")
        p()
        p(f"Aggregate RTF: {avg_rtf:.3f}")
        if avg_rtf < 1:
            p(f"  → {1/avg_rtf:.2f}× faster than real-time")
        else:
            p(f"  → {avg_rtf:.2f}× slower than real-time")
    else:
        p("No successful requests.")


if __name__ == "__main__":
    main()
