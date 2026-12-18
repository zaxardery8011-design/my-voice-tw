#!/usr/bin/env bash
# Read settings, write new wav files, never overwrite the original.
set -euo pipefail

usage() {
  echo "usage: fix.sh --input FILE --settings FILE --work DIR [--step all|highpass|deesser|eq|compressor|loudnorm|limiter]" >&2
  exit 1
}

input_file=
settings_file=
work_dir=
step=all
while [ $# -gt 0 ]; do
  case "$1" in
    --input) input_file=${2:-}; shift 2 ;;
    --settings) settings_file=${2:-}; shift 2 ;;
    --work) work_dir=${2:-}; shift 2 ;;
    --step) step=${2:-}; shift 2 ;;
    *) echo "unknown arg: $1" >&2; usage ;;
  esac
done
[ -n "$input_file" ] && [ -n "$settings_file" ] && [ -n "$work_dir" ] || usage
case "$step" in
  all|highpass|deesser|eq|compressor|loudnorm|limiter) ;;
  *) echo "unknown step: $step" >&2; exit 1 ;;
esac

json_token() {
  local file="$1" key="$2" line token
  line=$(grep -E "\"${key}\"[[:space:]]*:" "$file" | head -n 1 || true)
  if [ -z "$line" ]; then
    echo "settings missing $key" >&2
    exit 1
  fi
  token=$(printf '%s\n' "$line" | sed -E 's/.*"[^"]+"[[:space:]]*:[[:space:]]*"?([^",}]*)"?.*/\1/' | tr -d '\r')
  token=$(printf '%s' "$token" | sed -E 's/^[[:space:]]+//;s/[[:space:]]+$//')
  if [ -z "$token" ]; then
    echo "settings empty $key" >&2
    exit 1
  fi
  printf '%s' "$token"
}

assert_num() {
  printf '%s' "$1" | grep -Eq '^-?[0-9]+(\.[0-9]+)?$' || {
    echo "not a number: $2" >&2
    exit 1
  }
}

assert_bool() {
  if [ "$1" != "true" ] && [ "$1" != "false" ]; then
    echo "not true or false: $2" >&2
    exit 1
  fi
}

if [ ! -f "$input_file" ]; then echo "input not found" >&2; exit 1; fi
if [ ! -f "$settings_file" ]; then echo "settings not found" >&2; exit 1; fi
mkdir -p -- "$work_dir"
work_dir=$(CDPATH= cd -- "$work_dir" && pwd)
input_dir=$(CDPATH= cd -- "$(dirname -- "$input_file")" && pwd)
input_file="$input_dir/$(basename -- "$input_file")"
case "$input_file/" in
  "$work_dir/"*) echo "input is inside the work folder. pick another work folder." >&2; exit 1 ;;
esac

if command -v sha256sum >/dev/null 2>&1; then
  hash_of() { sha256sum "$1" | awk '{print $1}'; }
elif command -v shasum >/dev/null 2>&1; then
  hash_of() { shasum -a 256 "$1" | awk '{print $1}'; }
else
  echo "no sha256 tool" >&2
  exit 1
fi

run_ffmpeg() {
  local log="$work_dir/$1"
  shift
  if [ -e "$log" ]; then echo "log already exists: $log" >&2; exit 1; fi
  if ! ffmpeg "$@" 2>"$log"; then
    echo "ffmpeg failed log=$log" >&2
    exit 1
  fi
  if grep -q "already exists" "$log" || grep -q "Error opening output file" "$log" || grep -q "Error" "$log"; then
    echo "ffmpeg message failed log=$log" >&2
    exit 1
  fi
}

assert_decodable() {
  local path="$1" name
  name=$(basename -- "$path")
  run_ffmpeg "decode_${name}.log" -hide_banner -nostats -nostdin -v error -i "$path" -f null -
}

help_has() {
  local filter="$1" logname="$2"
  shift 2
  local log="$work_dir/$logname" pattern
  if [ -e "$log" ]; then echo "log already exists: $logname" >&2; exit 1; fi
  if ! ffmpeg -hide_banner -h "filter=$filter" >"$log" 2>&1; then
    echo "ffmpeg help failed for $filter" >&2
    exit 1
  fi
  for pattern in "$@"; do
    grep -Eq "$pattern" "$log" || { echo "filter help mismatch: $filter" >&2; exit 1; }
  done
}

probe_file() {
  local path="$1"
  local logname="$2"
  local log="$work_dir/$logname"
  if [ -e "$log" ]; then echo "log already exists: $logname" >&2; exit 1; fi
  if ! ffprobe -hide_banner -v error -select_streams a:0 -show_entries stream=codec_name,sample_rate,channels -of json "$path" >"$log"; then
    echo "ffprobe failed" >&2
    exit 1
  fi
}

probe_token() {
  json_token "$1" "$2"
}

max_volume() {
  local path="$1" logname="$2" line
  run_ffmpeg "$logname" -hide_banner -nostats -nostdin -i "$path" -af volumedetect -f null -
  line=$(grep -E 'max_volume:' "$work_dir/$logname" | tail -n 1 || true)
  if [ -z "$line" ]; then echo "max_volume missing" >&2; exit 1; fi
  printf '%s\n' "$line" | sed -E 's/.*max_volume:[[:space:]]*([-0-9.]+)[[:space:]]*dB.*/\1/'
}

measure_loudness() {
  local src="$1" stats="$2" logname="$3"
  if [ -e "$work_dir/$stats" ]; then echo "$stats already exists. use a new work folder." >&2; exit 1; fi
  run_ffmpeg "$logname" -hide_banner -nostats -nostdin -i "$src" \
    -af "loudnorm=I=${loud_i}:TP=${loud_tp}:LRA=${loud_lra}:print_format=json" \
    -f null -
  # loudnorm prints its JSON block to stderr (the log). keep the last { ... } block.
  tr -d '\r' < "$work_dir/$logname" | awk '
    /^[[:space:]]*\{[[:space:]]*$/ { buf = $0 "\n"; inb = 1; next }
    inb { buf = buf $0 "\n"; if ($0 ~ /^[[:space:]]*\}[[:space:]]*$/) { last = buf; inb = 0 } }
    END { printf "%s", last }
  ' > "$work_dir/$stats"
  if [ ! -s "$work_dir/$stats" ]; then echo "missing $stats" >&2; exit 1; fi
}

consent=$(json_token "$settings_file" voice_is_self_or_written_consent)
mono_agreed=$(json_token "$settings_file" mono_agreed)
assert_bool "$consent" voice_is_self_or_written_consent
assert_bool "$mono_agreed" mono_agreed
if [ "$consent" != "true" ]; then
  echo "no consent yet. read CONSENT.md. copy the example settings to your own settings.json and set voice_is_self_or_written_consent to true. do not edit the example file." >&2
  exit 1
fi

highpass_hz=$(json_token "$settings_file" highpass_hz)
deesser_i=$(json_token "$settings_file" deesser_i)
deesser_m=$(json_token "$settings_file" deesser_m)
deesser_f=$(json_token "$settings_file" deesser_f)
eq_hz=$(json_token "$settings_file" eq_hz)
eq_w=$(json_token "$settings_file" eq_w_oct)
eq_g=$(json_token "$settings_file" eq_gain_db)
comp_threshold=$(json_token "$settings_file" compressor_threshold)
comp_ratio=$(json_token "$settings_file" compressor_ratio)
comp_attack=$(json_token "$settings_file" compressor_attack)
comp_release=$(json_token "$settings_file" compressor_release)
comp_makeup=$(json_token "$settings_file" compressor_makeup)
loud_i=$(json_token "$settings_file" loudnorm_I)
loud_tp=$(json_token "$settings_file" loudnorm_TP)
loud_lra=$(json_token "$settings_file" loudnorm_LRA)
sample_rate=$(json_token "$settings_file" sample_rate)
use_limiter=$(json_token "$settings_file" use_limiter)
limit_value=$(json_token "$settings_file" limiter_limit)
limit_attack=$(json_token "$settings_file" limiter_attack)
limit_release=$(json_token "$settings_file" limiter_release)
assert_num "$highpass_hz" highpass_hz
assert_num "$deesser_i" deesser_i
assert_num "$deesser_m" deesser_m
assert_num "$deesser_f" deesser_f
assert_num "$eq_hz" eq_hz
assert_num "$eq_w" eq_w_oct
assert_num "$eq_g" eq_gain_db
assert_num "$comp_threshold" compressor_threshold
assert_num "$comp_ratio" compressor_ratio
assert_num "$comp_attack" compressor_attack
assert_num "$comp_release" compressor_release
assert_num "$comp_makeup" compressor_makeup
assert_num "$loud_i" loudnorm_I
assert_num "$loud_tp" loudnorm_TP
assert_num "$loud_lra" loudnorm_LRA
assert_num "$sample_rate" sample_rate
assert_num "$limit_value" limiter_limit
assert_num "$limit_attack" limiter_attack
assert_num "$limit_release" limiter_release
assert_bool "$use_limiter" use_limiter
if [ "$step" = "limiter" ] && [ "$use_limiter" != "true" ]; then
  echo "use_limiter is false. ask the person before turning the limiter on." >&2
  exit 1
fi

hash_before=$(hash_of "$input_file")
copy_path="$work_dir/00_input.wav"
if [ -e "$copy_path" ]; then echo "00_input.wav already exists. use a new work folder." >&2; exit 1; fi
cp -- "$input_file" "$copy_path"
current="$copy_path"

probe_file "$current" probe_input.json
codec_name=$(probe_token "$work_dir/probe_input.json" codec_name)
channels=$(probe_token "$work_dir/probe_input.json" channels)
in_rate=$(probe_token "$work_dir/probe_input.json" sample_rate)
printf 'probe codec=%s channels=%s sample_rate=%s\n' "$codec_name" "$channels" "$in_rate"

if [ "$codec_name" != "pcm_s16le" ]; then
  pcm_path="$work_dir/00_pcm.wav"
  if [ -e "$pcm_path" ]; then echo "00_pcm.wav already exists" >&2; exit 1; fi
  run_ffmpeg pcm.log -hide_banner -nostats -nostdin -n -i "$current" -c:a pcm_s16le "$pcm_path"
  assert_decodable "$pcm_path"
  current="$pcm_path"
  echo "step=pcm"
fi

if [ "$channels" != "1" ]; then
  if [ "$mono_agreed" != "true" ]; then
    echo "this recording has ${channels} channels. stereo is common. ask once: may it be saved as mono? if yes, set mono_agreed to true. the script writes a new file with -ac 1 and does not change the original. if no, stop." >&2
    exit 1
  fi
  mono_path="$work_dir/00_mono.wav"
  if [ -e "$mono_path" ]; then echo "00_mono.wav already exists" >&2; exit 1; fi
  run_ffmpeg mono.log -hide_banner -nostats -nostdin -n -i "$current" -ac 1 -c:a pcm_s16le "$mono_path"
  assert_decodable "$mono_path"
  current="$mono_path"
  echo "step=mono"
fi

before_path="$current"
want() { [ "$step" = "all" ] || [ "$step" = "$1" ]; }

if [ "$step" = "all" ] || [ "$step" = "highpass" ]; then
  measure_loudness "$current" input_loudness.json input_loudness.log
  input_i=$(json_token "$work_dir/input_loudness.json" input_i)
  input_tp=$(json_token "$work_dir/input_loudness.json" input_tp)
  input_lra=$(json_token "$work_dir/input_loudness.json" input_lra)
  input_peak=$(max_volume "$current" input_peak.log)
  printf 'input_i=%s input_tp=%s input_lra=%s max_volume=%s\n' "$input_i" "$input_tp" "$input_lra" "$input_peak"
fi

if want highpass; then
  help_has highpass help_highpass.txt '^[[:space:]]+f[[:space:]]+<'
  highpass_path="$work_dir/01_highpass_f${highpass_hz}.wav"
  if [ -e "$highpass_path" ]; then echo "highpass output already exists" >&2; exit 1; fi
  run_ffmpeg highpass.log -hide_banner -nostats -nostdin -n -i "$current" -af "highpass=f=${highpass_hz}" -c:a pcm_s16le "$highpass_path"
  assert_decodable "$highpass_path"
  current="$highpass_path"
  echo "step=highpass file=$(basename -- "$highpass_path")"
  echo "heard=false"
fi

if want deesser; then
  help_has deesser help_deesser.txt '^[[:space:]]+i[[:space:]]+<' '^[[:space:]]+m[[:space:]]+<' '^[[:space:]]+f[[:space:]]+<' '^[[:space:]]+s[[:space:]]+<'
  deesser_path="$work_dir/02_deesser_i${deesser_i}.wav"
  if [ -e "$deesser_path" ]; then echo "deesser output already exists" >&2; exit 1; fi
  run_ffmpeg deesser.log -hide_banner -nostats -nostdin -n -i "$current" \
    -af "deesser=i=${deesser_i}:m=${deesser_m}:f=${deesser_f}:s=o" -c:a pcm_s16le "$deesser_path"
  assert_decodable "$deesser_path"
  current="$deesser_path"
  echo "step=deesser file=$(basename -- "$deesser_path")"
  echo "heard=false"
fi

if want eq; then
  eq_path="$work_dir/03_eq_g${eq_g}.wav"
  if [ -e "$eq_path" ]; then echo "eq output already exists" >&2; exit 1; fi
  run_ffmpeg eq.log -hide_banner -nostats -nostdin -n -i "$current" \
    -af "equalizer=f=${eq_hz}:t=o:w=${eq_w}:g=${eq_g}" -c:a pcm_s16le "$eq_path"
  assert_decodable "$eq_path"
  current="$eq_path"
  echo "step=eq file=$(basename -- "$eq_path")"
  echo "heard=false"
fi

if want compressor; then
  comp_path="$work_dir/04_compressor.wav"
  if [ -e "$comp_path" ]; then echo "compressor output already exists" >&2; exit 1; fi
  run_ffmpeg compressor.log -hide_banner -nostats -nostdin -n -i "$current" \
    -af "acompressor=threshold=${comp_threshold}:ratio=${comp_ratio}:attack=${comp_attack}:release=${comp_release}:makeup=${comp_makeup}" \
    -c:a pcm_s16le "$comp_path"
  assert_decodable "$comp_path"
  current="$comp_path"
  echo "step=compressor"
  echo "heard=false"
fi

product=
if want loudnorm; then
  measure_loudness "$current" pass1.json pass1.log
  measured_i=$(json_token "$work_dir/pass1.json" input_i)
  measured_tp=$(json_token "$work_dir/pass1.json" input_tp)
  measured_lra=$(json_token "$work_dir/pass1.json" input_lra)
  measured_thresh=$(json_token "$work_dir/pass1.json" input_thresh)
  measured_offset=$(json_token "$work_dir/pass1.json" target_offset)
  loud_path="$work_dir/06_loudnorm.wav"
  if [ -e "$loud_path" ]; then echo "06_loudnorm.wav already exists" >&2; exit 1; fi
  filter="loudnorm=I=${loud_i}:TP=${loud_tp}:LRA=${loud_lra}:measured_I=${measured_i}:measured_TP=${measured_tp}:measured_LRA=${measured_lra}:measured_thresh=${measured_thresh}:offset=${measured_offset}:linear=true"
  run_ffmpeg loudnorm.log -hide_banner -nostats -nostdin -n -i "$current" -af "$filter" -ar "$sample_rate" -c:a pcm_s16le "$loud_path"
  assert_decodable "$loud_path"
  probe_file "$loud_path" probe_loudnorm.json
  out_rate=$(probe_token "$work_dir/probe_loudnorm.json" sample_rate)
  if [ "$out_rate" != "$sample_rate" ]; then
    echo "sample rate is $out_rate, expected $sample_rate" >&2
    exit 1
  fi
  measure_loudness "$loud_path" loudnorm_out.json loudnorm_out.log
  result_i=$(json_token "$work_dir/loudnorm_out.json" input_i)
  result_tp=$(json_token "$work_dir/loudnorm_out.json" input_tp)
  result_peak=$(max_volume "$loud_path" loudnorm_peak.log)
  printf 'step=loudnorm measured_I=%s measured_TP=%s measured_LRA=%s measured_thresh=%s offset=%s\n' \
    "$measured_i" "$measured_tp" "$measured_lra" "$measured_thresh" "$measured_offset"
  printf 'out_i=%s out_tp=%s max_volume=%s sample_rate=%s\n' "$result_i" "$result_tp" "$result_peak" "$out_rate"
  echo "heard=false"
  current="$loud_path"
  product="$loud_path"
fi

if want limiter && { [ "$step" = "limiter" ] || [ "$use_limiter" = "true" ]; }; then
  help_has alimiter help_alimiter.txt '^[[:space:]]+limit[[:space:]]+<' '^[[:space:]]+attack[[:space:]]+<' '^[[:space:]]+release[[:space:]]+<' '^[[:space:]]+level[[:space:]]+<'
  limit_path="$work_dir/07_limiter.wav"
  if [ -e "$limit_path" ]; then echo "07_limiter.wav already exists" >&2; exit 1; fi
  run_ffmpeg limiter.log -hide_banner -nostats -nostdin -n -i "$current" \
    -af "alimiter=limit=${limit_value}:attack=${limit_attack}:release=${limit_release}:level=false" \
    -c:a pcm_s16le "$limit_path"
  assert_decodable "$limit_path"
  echo "step=limiter"
  echo "heard=false"
  product="$limit_path"
fi

if [ "$step" = "all" ] && [ -n "$product" ]; then
  compare_path="$work_dir/compare_before_then_after.wav"
  if [ -e "$compare_path" ]; then echo "compare file already exists" >&2; exit 1; fi
  graph="[0:a]aresample=${sample_rate},apad=pad_dur=0.5[a0];[1:a]aresample=${sample_rate}[a1];[a0][a1]concat=n=2:v=0:a=1[a]"
  run_ffmpeg compare.log -hide_banner -nostats -nostdin -n -i "$before_path" -i "$product" \
    -filter_complex "$graph" -map "[a]" -ar "$sample_rate" -c:a pcm_s16le "$compare_path"
  assert_decodable "$compare_path"
  echo "step=compare"
  echo "heard=false"
fi

hash_after=$(hash_of "$input_file")
if [ "$hash_after" != "$hash_before" ]; then echo "input hash changed" >&2; exit 1; fi

note="$work_dir/last_run.json"
if [ -e "$note" ]; then echo "last_run.json already exists" >&2; exit 1; fi
cat >"$note" <<EOF
{
  "heard": false,
  "input_sha256": "$hash_before",
  "step": "$step",
  "highpass_hz": "$highpass_hz",
  "deesser_i": "$deesser_i",
  "eq_gain_db": "$eq_g",
  "sample_rate": "$sample_rate",
  "use_limiter": $use_limiter
}
EOF
echo "input_sha256=$hash_before"
echo "heard=false"
if [ "$step" = "all" ] || [ "$step" = "loudnorm" ]; then
  final_i=$(json_token "$work_dir/loudnorm_out.json" input_i)
  echo "RESULT_I=$final_i"
fi
echo "OK"
