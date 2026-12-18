#!/usr/bin/env bash
# CI 與本機共用：用合成音測 fix-my-recording/fix.sh。不用任何人的錄音，不下載模型。
# 用法：bash tests/run_fix_tests.sh <暫存資料夾>（資料夾要是空的或不存在）
set -u

repo=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
tmp=${1:-}
[ -n "$tmp" ] || { echo "usage: run_fix_tests.sh TMPDIR" >&2; exit 2; }
mkdir -p -- "$tmp"
tmp=$(CDPATH= cd -- "$tmp" && pwd)
fix="$repo/fix-my-recording/fix.sh"
example="$repo/fix-my-recording/settings.example.json"
fails=0

pass() { echo "PASS: $1"; }
fail() { echo "FAIL: $1"; fails=$((fails + 1)); }

# 1. 合成測試音：正弦加粉紅雜訊，單聲道 16000 Hz pcm_s16le，5 秒；再做雙聲道版
mkdir -p "$tmp/in"
mono="$tmp/in/synth_mono.wav"
stereo="$tmp/in/synth_stereo.wav"
ffmpeg -hide_banner -nostats -nostdin -y \
  -f lavfi -i "sine=frequency=220:duration=5:sample_rate=16000" \
  -f lavfi -i "anoisesrc=duration=5:sample_rate=16000:amplitude=0.05:color=pink" \
  -filter_complex "[0:a][1:a]amix=inputs=2:duration=shortest[a]" \
  -map "[a]" -ac 1 -ar 16000 -c:a pcm_s16le "$mono" 2>"$tmp/gen_mono.log" \
  || { echo "FAIL: 產生單聲道測試音失敗"; tail -n 5 "$tmp/gen_mono.log"; exit 1; }
ffmpeg -hide_banner -nostats -nostdin -y -i "$mono" -ac 2 -c:a pcm_s16le "$stereo" 2>"$tmp/gen_stereo.log" \
  || { echo "FAIL: 產生雙聲道測試音失敗"; tail -n 5 "$tmp/gen_stereo.log"; exit 1; }
echo "mono:   $(ffprobe -v error -select_streams a:0 -show_entries stream=codec_name,sample_rate,channels,duration -of csv=p=0 "$mono")"
echo "stereo: $(ffprobe -v error -select_streams a:0 -show_entries stream=codec_name,sample_rate,channels,duration -of csv=p=0 "$stereo")"

# 2. 設定檔：複製範例到暫存，只改旗標
mkdir -p "$tmp/cfg"
set_flag() { # set_flag 檔 鍵 值
  sed -E "s/(\"$2\"[[:space:]]*:[[:space:]]*)(true|false)/\1$3/" "$1" >"$1.new" && mv -- "$1.new" "$1"
}
cp -- "$example" "$tmp/cfg/consent_no.json"
cp -- "$example" "$tmp/cfg/consent_yes.json"
set_flag "$tmp/cfg/consent_yes.json" voice_is_self_or_written_consent true
cp -- "$tmp/cfg/consent_yes.json" "$tmp/cfg/mono_yes.json"
set_flag "$tmp/cfg/mono_yes.json" mono_agreed true
grep -q '"voice_is_self_or_written_consent": true' "$tmp/cfg/consent_yes.json" || fail "同意旗標沒改成 true"
grep -q '"voice_is_self_or_written_consent": false' "$tmp/cfg/consent_no.json" || fail "範例的同意旗標不是 false"
cmp -s <(grep -v consent "$example") <(grep -v consent "$tmp/cfg/consent_yes.json") && pass "設定檔只差同意旗標" || fail "設定檔差異超過同意旗標"

# 3. 正向：單聲道、同意、--step all
before=$(sha256sum "$mono" | awk '{print $1}')
bash "$fix" --input "$mono" --settings "$tmp/cfg/consent_yes.json" --work "$tmp/w_ok" --step all >"$tmp/ok.out" 2>"$tmp/ok.err"
rc=$?
tail -n 8 "$tmp/ok.out"
[ "$rc" -eq 0 ] && pass "fix.sh all 結束碼 0" || { fail "fix.sh all 結束碼 $rc"; tail -n 10 "$tmp/ok.err"; }
grep -qx 'OK' "$tmp/ok.out" && pass "輸出有 OK" || fail "輸出沒有 OK"
after=$(sha256sum "$mono" | awk '{print $1}')
[ "$before" = "$after" ] && pass "原檔 sha256 前後相同" || fail "原檔 sha256 變了"
grep -q "^input_sha256=$before\$" "$tmp/ok.out" && pass "腳本印的 input_sha256 與外部算的相同" || fail "input_sha256 對不上"
out="$tmp/w_ok/06_loudnorm.wav"
if ffprobe -v error -select_streams a:0 -show_entries stream=codec_name,sample_rate,channels -of csv=p=0 "$out" >"$tmp/probe_out.txt" 2>&1 && [ -s "$tmp/probe_out.txt" ]; then
  pass "06_loudnorm.wav ffprobe 讀得到（$(cat "$tmp/probe_out.txt")）"
else
  fail "06_loudnorm.wav ffprobe 讀不到"
fi
res=$(grep '^RESULT_I=' "$tmp/ok.out" | tail -n 1 | cut -d= -f2)
if [ -n "$res" ] && awk -v v="$res" 'BEGIN{ exit !(v >= -17 && v <= -15) }'; then
  pass "整合響度 RESULT_I=$res 在 -16 +/- 1 LU"
else
  fail "整合響度 RESULT_I='$res' 不在 -16 +/- 1 LU"
fi
[ -f "$tmp/w_ok/compare_before_then_after.wav" ] && pass "有前後對照檔" || fail "沒有前後對照檔"

# 4. 負向 A：沒同意必須非 0，且不能產生工作檔
bash "$fix" --input "$mono" --settings "$tmp/cfg/consent_no.json" --work "$tmp/w_noconsent" --step all >"$tmp/nc.out" 2>"$tmp/nc.err"
rc=$?
echo "no-consent rc=$rc; stderr: $(head -c 160 "$tmp/nc.err")"
[ "$rc" -ne 0 ] && pass "同意旗標 false 時非 0 結束" || fail "同意旗標 false 卻結束碼 0"
if ls "$tmp/w_noconsent"/0*.wav >/dev/null 2>&1; then fail "沒同意卻已產生處理檔"; else pass "沒同意時沒有產生處理檔"; fi
grep -qx 'OK' "$tmp/nc.out" && fail "沒同意卻印了 OK" || pass "沒同意時沒有印 OK"

# 5. 負向 B：雙聲道、mono_agreed=false 必須停下、非 0
sbefore=$(sha256sum "$stereo" | awk '{print $1}')
bash "$fix" --input "$stereo" --settings "$tmp/cfg/consent_yes.json" --work "$tmp/w_stereo_no" --step all >"$tmp/st.out" 2>"$tmp/st.err"
rc=$?
echo "stereo-no-mono rc=$rc; stderr: $(head -c 160 "$tmp/st.err")"
[ "$rc" -ne 0 ] && pass "雙聲道且 mono_agreed=false 時非 0 結束" || fail "雙聲道且 mono_agreed=false 卻結束碼 0"
[ -f "$tmp/w_stereo_no/00_mono.wav" ] && fail "沒同意卻產生 00_mono.wav" || pass "沒同意時沒有 00_mono.wav"
[ -f "$tmp/w_stereo_no/06_loudnorm.wav" ] && fail "雙聲道沒同意卻跑到響度" || pass "雙聲道沒同意時沒有成品"
grep -qx 'OK' "$tmp/st.out" && fail "雙聲道沒同意卻印了 OK" || pass "雙聲道沒同意時沒有印 OK"

# 6. 補充：雙聲道且同意轉單聲道，應成功，且原檔不變
bash "$fix" --input "$stereo" --settings "$tmp/cfg/mono_yes.json" --work "$tmp/w_stereo_yes" --step all >"$tmp/sy.out" 2>"$tmp/sy.err"
rc=$?
[ "$rc" -eq 0 ] && grep -qx 'OK' "$tmp/sy.out" && pass "雙聲道且 mono_agreed=true 成功" || { fail "雙聲道且 mono_agreed=true 失敗 rc=$rc"; tail -n 10 "$tmp/sy.err"; }
[ -f "$tmp/w_stereo_yes/00_mono.wav" ] && pass "有另存 00_mono.wav" || fail "沒有 00_mono.wav"
safter=$(sha256sum "$stereo" | awk '{print $1}')
[ "$sbefore" = "$safter" ] && pass "雙聲道原檔 sha256 不變" || fail "雙聲道原檔 sha256 變了"

echo "failures=$fails"
[ "$fails" -eq 0 ]
