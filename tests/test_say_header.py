#!/usr/bin/env python3
"""測 use-my-voice/say.py 的 fix_wav_header。只用標準函式庫，不啟動任何伺服器。"""
import importlib.util
import struct
import sys
from pathlib import Path

root = Path(__file__).resolve().parent.parent
spec = importlib.util.spec_from_file_location("say", root / "use-my-voice" / "say.py")
say = importlib.util.module_from_spec(spec)
spec.loader.exec_module(say)

UNKNOWN = 0xFFFFFFFF


def build_wav(pcm: bytes, riff_size=None, data_size=None) -> bytes:
    fmt = struct.pack("<HHIIHH", 1, 1, 16000, 32000, 2, 16)
    riff = 4 + (8 + len(fmt)) + (8 + len(pcm)) if riff_size is None else riff_size
    dsz = len(pcm) if data_size is None else data_size
    return (
        b"RIFF" + struct.pack("<I", riff) + b"WAVE"
        + b"fmt " + struct.pack("<I", len(fmt)) + fmt
        + b"data" + struct.pack("<I", dsz) + pcm
    )


pcm = bytes((i * 7) % 256 for i in range(3200))  # 1600 個 16-bit 樣本

# 1. 串流假 wav：RIFF 與 data 長度都是 0xFFFFFFFF
broken = build_wav(pcm, UNKNOWN, UNKNOWN)
fixed = say.fix_wav_header(broken)
assert len(fixed) == len(broken), "長度不應改變"
assert int.from_bytes(fixed[4:8], "little") == len(broken) - 8, "RIFF 長度沒改成實際值"
data_pos = fixed.index(b"data")
assert int.from_bytes(fixed[data_pos + 4 : data_pos + 8], "little") == len(pcm), "data 長度沒改成實際值"
assert fixed[data_pos + 8 :] == pcm, "音訊位元組被動到"
assert fixed[:4] == b"RIFF" and fixed[8:12] == b"WAVE"
print("PASS: 0xFFFFFFFF 的 RIFF/data 長度已改成實際值，音訊位元組不變")

# 改完後標準函式庫要讀得開
import io
import wave

with wave.open(io.BytesIO(fixed), "rb") as handle:
    assert handle.getnframes() == 1600, handle.getnframes()
    assert handle.getframerate() == 16000
print("PASS: 修好的 wav 用 wave 模組讀得到 1600 個 frame")

# 2. 正常 wav：原樣不變
good = build_wav(pcm)
assert say.fix_wav_header(good) == good, "正常 wav 不應被改動"
print("PASS: 正常 wav 原樣不變")
sys.exit(0)
