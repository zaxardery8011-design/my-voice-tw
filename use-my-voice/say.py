#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""用解壓後的 tts-server，把一段 UTF-8 文字念成 wav。

只用 Python 標準函式庫。不傳取樣參數，讓模型檔裡的建議值生效。
伺服器只綁 127.0.0.1，用完會關掉。埠被占用就換下一個。
"""

from __future__ import annotations

import argparse
import json
import socket
import subprocess
import sys
import time
import urllib.error
import urllib.request
import uuid
import wave
from pathlib import Path


def fail(message: str) -> None:
    print(message, file=sys.stderr)
    raise SystemExit(1)


def read_utf8(path: Path) -> str:
    try:
        text = path.read_text(encoding="utf-8-sig")
    except UnicodeError:
        fail("文字檔不是 UTF-8：" + path.name)
    text = text.strip()
    if not text:
        fail("文字檔是空的：" + path.name)
    return text


def check_wav(path: Path) -> None:
    try:
        with wave.open(str(path), "rb") as handle:
            width = handle.getsampwidth()
            rate = handle.getframerate()
            frames = handle.getnframes()
    except wave.Error as exc:
        fail("參考音讀不起來，要 PCM WAV：" + str(exc))
    if width != 2 or rate <= 0:
        fail("參考音要是 PCM 16-bit WAV。請用 ffmpeg 另存新檔，不要覆蓋原檔。")
    if frames / float(rate) > 30:
        fail("參考音超過 30 秒。請切成較短的新檔，不要覆蓋原檔。")


def port_busy(port: int) -> bool:
    sock = socket.socket()
    sock.settimeout(0.3)
    try:
        return sock.connect_ex(("127.0.0.1", port)) == 0
    finally:
        sock.close()


def pick_port(start: int) -> int:
    if start < 1 or start > 65535:
        fail("埠要在 1 到 65535。")
    for port in range(start, min(start + 30, 65536)):
        if not port_busy(port):
            return port
    fail("連續 30 個埠都被占用。")


def wait_health(port: int, proc: subprocess.Popen, deadline: float) -> None:
    url = "http://127.0.0.1:%d/health" % port
    while time.monotonic() < deadline:
        if proc.poll() is not None:
            fail("伺服器已退出，code=%s" % proc.returncode)
        try:
            with urllib.request.urlopen(url, timeout=2) as resp:
                if resp.status == 200:
                    return
        except (urllib.error.URLError, TimeoutError, OSError):
            time.sleep(0.3)
    fail("伺服器沒有在時限內就緒。")


def multipart(fields: dict, filename: str, data: bytes) -> tuple:
    boundary = uuid.uuid4().hex
    chunks = []
    for key, value in fields.items():
        chunks.append(
            (
                "--%s\r\nContent-Disposition: form-data; name=\"%s\"\r\n\r\n%s\r\n"
                % (boundary, key, value)
            ).encode("utf-8")
        )
    chunks.append(
        (
            "--%s\r\nContent-Disposition: form-data; name=\"audio_sample\"; filename=\"%s\"\r\n"
            "Content-Type: audio/wav\r\n\r\n" % (boundary, filename)
        ).encode("utf-8")
    )
    chunks.append(data)
    chunks.append(("\r\n--%s--\r\n" % boundary).encode("utf-8"))
    return b"".join(chunks), boundary


def post(url: str, body: bytes, headers: dict, timeout: int) -> bytes:
    req = urllib.request.Request(url, data=body, headers=headers, method="POST")
    try:
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            return resp.read()
    except urllib.error.HTTPError as exc:
        detail = exc.read().decode("utf-8", "replace")
        fail("HTTP %s：%s" % (exc.code, detail[:500]))
    except TimeoutError:
        fail("伺服器在時限內沒有回完。")
    return b""


def fix_wav_header(audio: bytes) -> bytes:
    """串流 wav 的 RIFF 與 data 長度常是 0xFFFFFFFF，寫檔前改成實際值。其餘位元組不動。"""
    unknown = 0xFFFFFFFF
    total = len(audio)
    out = bytearray(audio)
    if int.from_bytes(out[4:8], "little") == unknown:
        out[4:8] = (total - 8).to_bytes(4, "little")
    pos = 12
    while pos + 8 <= total:
        size = int.from_bytes(out[pos + 4 : pos + 8], "little")
        if out[pos : pos + 4] == b"data":
            if size == unknown or pos + 8 + size > total:
                out[pos + 4 : pos + 8] = (total - pos - 8).to_bytes(4, "little")
            return bytes(out)
        pos += 8 + size + (size & 1)
    fail("wav 沒有 data。")
    return b""


def wav_seconds(path: Path) -> float:
    with wave.open(str(path), "rb") as handle:
        rate = handle.getframerate()
        frames = handle.getnframes()
    if rate <= 0:
        fail("wav 格式讀不到。")
    return frames / float(rate)


def stop_server(proc):
    if proc is None:
        return
    if proc.poll() is None:
        proc.terminate()
        try:
            proc.wait(timeout=20)
        except subprocess.TimeoutExpired:
            proc.kill()
            proc.wait(timeout=20)
    print("server_stopped pid=%s code=%s" % (proc.pid, proc.returncode), flush=True)


def main() -> None:
    parser = argparse.ArgumentParser(description="用 tts-server 與 UTF-8 JSON 念出一段文字。")
    parser.add_argument("--server", required=True)
    parser.add_argument("--backbone", required=True)
    parser.add_argument("--model", required=True)
    parser.add_argument("--ref-audio", required=True)
    parser.add_argument("--ref-text", required=True)
    parser.add_argument("--text", required=True)
    parser.add_argument("--output", required=True)
    parser.add_argument("--voice-dir", required=True)
    parser.add_argument(
        "--settings", required=True,
        help="自己的 JSON 設定檔；voice_is_self_or_written_consent 必須是 true。請先讀 CONSENT.md。",
    )
    parser.add_argument("--gpu", action="store_true")
    parser.add_argument("--port", type=int, default=8765)
    args = parser.parse_args()

    try:
        settings = json.loads(Path(args.settings).read_text(encoding="utf-8-sig"))
    except (OSError, UnicodeError, json.JSONDecodeError):
        fail("設定檔讀不起來，請提供 UTF-8 JSON 設定檔，並先讀 CONSENT.md。")
    if not isinstance(settings, dict) or settings.get("voice_is_self_or_written_consent") is not True:
        fail(
            "尚未確認同意，請讀 CONSENT.md。把 fix-my-recording/settings.example.json "
            "複製成自己的 settings.json，確認本人或書面同意後，"
            "將 voice_is_self_or_written_consent 設為 true。不要改範例檔。"
        )

    server = Path(args.server).resolve()
    backbone = Path(args.backbone).resolve()
    model = Path(args.model).resolve()
    ref_audio = Path(args.ref_audio).resolve()
    ref_text_path = Path(args.ref_text).resolve()
    text_path = Path(args.text).resolve()
    output = Path(args.output).resolve()
    voice_dir = Path(args.voice_dir).resolve()
    for path in (server, backbone, model, ref_audio, ref_text_path, text_path):
        if not path.is_file():
            fail("找不到檔案：" + path.name)
    if output.exists():
        fail("輸出檔已存在。請換新檔名，不要覆蓋。")
    voice_dir.mkdir(parents=True, exist_ok=True)
    check_wav(ref_audio)
    ref_text = read_utf8(ref_text_path)
    spoken = read_utf8(text_path)
    port = pick_port(args.port)

    cmd = [
        str(server),
        "--backbone",
        str(backbone),
        "--model",
        str(model),
        "--host",
        "127.0.0.1",
        "--port",
        str(port),
        "--voice-dir",
        str(voice_dir),
        "--allow-voice-create",
    ]
    if args.gpu:
        cmd.append("--gpu")

    log_handle = None
    proc = None
    try:
        log_handle = open(str(voice_dir / "server.log"), "wb")
        proc = subprocess.Popen(cmd, cwd=str(voice_dir), stdout=log_handle, stderr=subprocess.STDOUT)
        print("server_started pid=%s port=%s" % (proc.pid, port), flush=True)
        wait_health(port, proc, time.monotonic() + 480)
        body, boundary = multipart({"name": "ref", "ref_text": ref_text}, "ref.wav", ref_audio.read_bytes())
        created = post(
            "http://127.0.0.1:%d/v1/audio/voices" % port,
            body,
            {"Content-Type": "multipart/form-data; boundary=%s" % boundary},
            300,
        )
        info = json.loads(created.decode("utf-8"))
        voice_id = info.get("id")
        if not voice_id:
            fail("建立聲音的回應沒有 id。")
        print("voice_ready", flush=True)
        payload = json.dumps(
            {
                "model": "tts",
                "input": spoken,
                "voice": {"id": voice_id},
                "response_format": "wav",
            },
            ensure_ascii=False,
        ).encode("utf-8")
        audio = post(
            "http://127.0.0.1:%d/v1/audio/speech" % port,
            payload,
            {"Content-Type": "application/json; charset=utf-8"},
            900,
        )
        if not audio.startswith(b"RIFF") or b"WAVE" not in audio[:16]:
            fail("回應不是 wav。")
        output.write_bytes(fix_wav_header(audio))
        seconds = wav_seconds(output)
        print("wrote %s seconds=%.2f text_chars=%d" % (output.name, seconds, len(spoken)), flush=True)
    finally:
        stop_server(proc)
        if log_handle is not None:
            log_handle.close()


if __name__ == "__main__":
    main()
