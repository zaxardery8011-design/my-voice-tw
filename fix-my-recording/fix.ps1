#Requires -Version 7.0
param(
    [Parameter(Mandatory = $true)]
    [string]$InputFile,
    [Parameter(Mandatory = $true)]
    [string]$SettingsFile,
    [Parameter(Mandatory = $true)]
    [string]$WorkDir,
    [string]$Step = 'all'
)
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false

$allowedSteps = @('all', 'highpass', 'deesser', 'eq', 'compressor', 'loudnorm', 'limiter')
if ($allowedSteps -notcontains $Step) {
    throw "unknown step: $Step"
}

function Get-JsonToken {
    param([string]$Path, [string]$Key)
    $raw = [System.IO.File]::ReadAllText($Path)
    $pattern = '"' + [regex]::Escape($Key) + '"\s*:\s*"?([^",}\r\n]*)"?'
    $found = [regex]::Match($raw, $pattern)
    if (-not $found.Success) { throw "settings missing $Key" }
    $token = $found.Groups[1].Value.Trim()
    if ($token -eq '') { throw "settings empty $Key" }
    return $token
}

function Assert-Number {
    param([string]$Value, [string]$Key)
    if ($Value -notmatch '^-?[0-9]+(\.[0-9]+)?$') { throw "not a number: $Key" }
}

function Assert-Bool {
    param([string]$Value, [string]$Key)
    if ($Value -ne 'true' -and $Value -ne 'false') { throw "not true or false: $Key" }
}

function Test-InsideFolder {
    param([string]$Parent, [string]$Child)
    $parentFull = [System.IO.Path]::GetFullPath($Parent).TrimEnd('\')
    $childFull = [System.IO.Path]::GetFullPath($Child).TrimEnd('\')
    if ($childFull.Equals($parentFull, [System.StringComparison]::OrdinalIgnoreCase)) { return $true }
    return $childFull.StartsWith($parentFull + '\', [System.StringComparison]::OrdinalIgnoreCase)
}

function Invoke-Ffmpeg {
    param([string[]]$ToolArgs, [string]$LogName)
    $log = Join-Path $workFull $LogName
    if (Test-Path -LiteralPath $log) { throw "log already exists: $LogName" }
    & ffmpeg @ToolArgs 2> $log
    $code = $LASTEXITCODE
    $text = ''
    if (Test-Path -LiteralPath $log) { $text = [System.IO.File]::ReadAllText($log) }
    if ($text.Contains('already exists') -or $text.Contains('Error opening output file')) {
        throw "output already exists. keep -n and use a new work folder. log=$LogName"
    }
    if ($code -ne 0 -or $text.Contains('Error')) {
        throw "ffmpeg failed code=$code log=$LogName"
    }
}

function Assert-Decodable {
    param([string]$Path)
    $name = [System.IO.Path]::GetFileName($Path)
    Invoke-Ffmpeg -LogName ("decode_" + $name + ".log") -ToolArgs @(
        '-hide_banner', '-nostats', '-nostdin', '-v', 'error', '-i', $Path, '-f', 'null', '-'
    )
}

function Assert-HelpHas {
    param([string]$FilterName, [string[]]$Patterns, [string]$LogName)
    $log = Join-Path $workFull $LogName
    if (Test-Path -LiteralPath $log) { throw "log already exists: $LogName" }
    & ffmpeg -hide_banner -h "filter=$FilterName" > $log 2>&1
    $code = $LASTEXITCODE
    $text = [System.IO.File]::ReadAllText($log)
    if ($code -ne 0) { throw "ffmpeg help failed for $FilterName code=$code" }
    foreach ($pattern in $Patterns) {
        if ($text -notmatch $pattern) { throw "filter help mismatch: $FilterName" }
    }
}

function Read-Probe {
    param([string]$Path, [string]$LogName)
    $log = Join-Path $workFull $LogName
    if (Test-Path -LiteralPath $log) { throw "log already exists: $LogName" }
    & ffprobe -hide_banner -v error -select_streams a:0 -show_entries stream=codec_name,sample_rate,channels -of json $Path > $log
    $code = $LASTEXITCODE
    if ($code -ne 0) { throw "ffprobe failed code=$code" }
    return [System.IO.File]::ReadAllText($log)
}

function Get-ProbeToken {
    param([string]$JsonText, [string]$Key)
    $pattern = '"' + [regex]::Escape($Key) + '"\s*:\s*"?([^",}\r\n]*)"?'
    $found = [regex]::Match($JsonText, $pattern)
    if (-not $found.Success) { throw "probe missing $Key" }
    return $found.Groups[1].Value.Trim()
}

function Get-MaxVolume {
    param([string]$Path, [string]$LogName)
    Invoke-Ffmpeg -LogName $LogName -ToolArgs @(
        '-hide_banner', '-nostats', '-nostdin', '-i', $Path, '-af', 'volumedetect', '-f', 'null', '-'
    )
    $text = [System.IO.File]::ReadAllText((Join-Path $workFull $LogName))
    $matchesFound = [regex]::Matches($text, 'max_volume:\s*([-0-9.]+)\s*dB')
    if ($matchesFound.Count -lt 1) { throw "max_volume missing in $LogName" }
    return $matchesFound[$matchesFound.Count - 1].Groups[1].Value
}

if (-not (Test-Path -LiteralPath $InputFile)) { throw "input not found" }
if (-not (Test-Path -LiteralPath $SettingsFile)) { throw "settings not found" }
$workFull = [System.IO.Path]::GetFullPath($WorkDir)
$inputFull = (Resolve-Path -LiteralPath $InputFile).Path
if (Test-InsideFolder -Parent $workFull -Child $inputFull) {
    throw "input is inside the work folder. pick another work folder."
}
if (-not (Test-Path -LiteralPath $workFull)) {
    New-Item -ItemType Directory -Path $workFull | Out-Null
}

$consent = Get-JsonToken -Path $SettingsFile -Key 'voice_is_self_or_written_consent'
$monoAgreed = Get-JsonToken -Path $SettingsFile -Key 'mono_agreed'
Assert-Bool -Value $consent -Key 'voice_is_self_or_written_consent'
Assert-Bool -Value $monoAgreed -Key 'mono_agreed'
if ($consent -ne 'true') {
    throw "no consent yet. read CONSENT.md. copy the example settings to your own settings.json and set voice_is_self_or_written_consent to true. do not edit the example file."
}

$highpassHz = Get-JsonToken -Path $SettingsFile -Key 'highpass_hz'
$deesserI = Get-JsonToken -Path $SettingsFile -Key 'deesser_i'
$deesserM = Get-JsonToken -Path $SettingsFile -Key 'deesser_m'
$deesserF = Get-JsonToken -Path $SettingsFile -Key 'deesser_f'
$eqHz = Get-JsonToken -Path $SettingsFile -Key 'eq_hz'
$eqW = Get-JsonToken -Path $SettingsFile -Key 'eq_w_oct'
$eqG = Get-JsonToken -Path $SettingsFile -Key 'eq_gain_db'
$compThreshold = Get-JsonToken -Path $SettingsFile -Key 'compressor_threshold'
$compRatio = Get-JsonToken -Path $SettingsFile -Key 'compressor_ratio'
$compAttack = Get-JsonToken -Path $SettingsFile -Key 'compressor_attack'
$compRelease = Get-JsonToken -Path $SettingsFile -Key 'compressor_release'
$compMakeup = Get-JsonToken -Path $SettingsFile -Key 'compressor_makeup'
$loudI = Get-JsonToken -Path $SettingsFile -Key 'loudnorm_I'
$loudTp = Get-JsonToken -Path $SettingsFile -Key 'loudnorm_TP'
$loudLra = Get-JsonToken -Path $SettingsFile -Key 'loudnorm_LRA'
$sampleRate = Get-JsonToken -Path $SettingsFile -Key 'sample_rate'
$useLimiter = Get-JsonToken -Path $SettingsFile -Key 'use_limiter'
$limitValue = Get-JsonToken -Path $SettingsFile -Key 'limiter_limit'
$limitAttack = Get-JsonToken -Path $SettingsFile -Key 'limiter_attack'
$limitRelease = Get-JsonToken -Path $SettingsFile -Key 'limiter_release'
Assert-Number -Value $highpassHz -Key 'highpass_hz'
Assert-Number -Value $deesserI -Key 'deesser_i'
Assert-Number -Value $deesserM -Key 'deesser_m'
Assert-Number -Value $deesserF -Key 'deesser_f'
Assert-Number -Value $eqHz -Key 'eq_hz'
Assert-Number -Value $eqW -Key 'eq_w_oct'
Assert-Number -Value $eqG -Key 'eq_gain_db'
Assert-Number -Value $compThreshold -Key 'compressor_threshold'
Assert-Number -Value $compRatio -Key 'compressor_ratio'
Assert-Number -Value $compAttack -Key 'compressor_attack'
Assert-Number -Value $compRelease -Key 'compressor_release'
Assert-Number -Value $compMakeup -Key 'compressor_makeup'
Assert-Number -Value $loudI -Key 'loudnorm_I'
Assert-Number -Value $loudTp -Key 'loudnorm_TP'
Assert-Number -Value $loudLra -Key 'loudnorm_LRA'
Assert-Number -Value $sampleRate -Key 'sample_rate'
Assert-Number -Value $limitValue -Key 'limiter_limit'
Assert-Number -Value $limitAttack -Key 'limiter_attack'
Assert-Number -Value $limitRelease -Key 'limiter_release'
Assert-Bool -Value $useLimiter -Key 'use_limiter'
if ($Step -eq 'limiter' -and $useLimiter -ne 'true') {
    throw "use_limiter is false. ask the person before turning the limiter on."
}

$hashBefore = (Get-FileHash -Algorithm SHA256 -LiteralPath $inputFull).Hash
$copyPath = Join-Path $workFull '00_input.wav'
if (Test-Path -LiteralPath $copyPath) { throw "00_input.wav already exists. use a new work folder." }
Copy-Item -LiteralPath $inputFull -Destination $copyPath
$current = $copyPath

$probeText = Read-Probe -Path $current -LogName 'probe_input.json'
$codecName = Get-ProbeToken -JsonText $probeText -Key 'codec_name'
$channels = Get-ProbeToken -JsonText $probeText -Key 'channels'
Write-Output "probe codec=$codecName channels=$channels sample_rate=$(Get-ProbeToken -JsonText $probeText -Key 'sample_rate')"

if ($codecName -ne 'pcm_s16le') {
    $pcmPath = Join-Path $workFull '00_pcm.wav'
    if (Test-Path -LiteralPath $pcmPath) { throw "00_pcm.wav already exists" }
    Invoke-Ffmpeg -LogName 'pcm.log' -ToolArgs @(
        '-hide_banner', '-nostats', '-nostdin', '-n', '-i', $current, '-c:a', 'pcm_s16le', $pcmPath
    )
    Assert-Decodable -Path $pcmPath
    $current = $pcmPath
    Write-Output "step=pcm"
}

if ($channels -ne '1') {
    if ($monoAgreed -ne 'true') {
        throw "this recording has $channels channels. stereo is common. ask once: may it be saved as mono? if yes, set mono_agreed to true. the script writes a new file with -ac 1 and does not change the original. if no, stop."
    }
    $monoPath = Join-Path $workFull '00_mono.wav'
    if (Test-Path -LiteralPath $monoPath) { throw "00_mono.wav already exists" }
    Invoke-Ffmpeg -LogName 'mono.log' -ToolArgs @(
        '-hide_banner', '-nostats', '-nostdin', '-n', '-i', $current, '-ac', '1', '-c:a', 'pcm_s16le', $monoPath
    )
    Assert-Decodable -Path $monoPath
    $current = $monoPath
    Write-Output "step=mono"
}

$beforePath = $current

function Want-Step {
    param([string]$Name)
    return ($Step -eq 'all' -or $Step -eq $Name)
}

function Measure-Loudness {
    param([string]$Path, [string]$StatsName, [string]$LogName)
    $statsPath = Join-Path $workFull $StatsName
    if (Test-Path -LiteralPath $statsPath) { throw "$StatsName already exists. use a new work folder." }
    Invoke-Ffmpeg -LogName $LogName -ToolArgs @(
        '-hide_banner', '-nostats', '-nostdin', '-i', $Path,
        '-af', "loudnorm=I=${loudI}:TP=${loudTp}:LRA=${loudLra}:print_format=json",
        '-f', 'null', '-'
    )
    # loudnorm prints its JSON block to stderr (the log). keep the last { ... } block.
    $last = $null
    $buf = $null
    foreach ($line in [System.IO.File]::ReadAllLines((Join-Path $workFull $LogName))) {
        $t = $line.Trim()
        if ($t -eq '{') { $buf = New-Object System.Collections.Generic.List[string]; $buf.Add($t); continue }
        if ($null -ne $buf) {
            $buf.Add($line)
            if ($t -eq '}') { $last = $buf; $buf = $null }
        }
    }
    if ($null -eq $last) { throw "missing $StatsName" }
    [System.IO.File]::WriteAllText($statsPath, (($last -join "`n") + "`n"), (New-Object System.Text.UTF8Encoding($false)))
}

if ($Step -eq 'all' -or $Step -eq 'highpass') {
    Measure-Loudness -Path $current -StatsName 'input_loudness.json' -LogName 'input_loudness.log'
    $inputI = Get-JsonToken -Path (Join-Path $workFull 'input_loudness.json') -Key 'input_i'
    $inputTp = Get-JsonToken -Path (Join-Path $workFull 'input_loudness.json') -Key 'input_tp'
    $inputLra = Get-JsonToken -Path (Join-Path $workFull 'input_loudness.json') -Key 'input_lra'
    $inputPeak = Get-MaxVolume -Path $current -LogName 'input_peak.log'
    Write-Output "input_i=$inputI input_tp=$inputTp input_lra=$inputLra max_volume=$inputPeak"
}

if (Want-Step 'highpass') {
    Assert-HelpHas -FilterName 'highpass' -LogName 'help_highpass.txt' -Patterns @('(?m)^\s+f\s+<')
    $highpassPath = Join-Path $workFull ("01_highpass_f" + $highpassHz + ".wav")
    if (Test-Path -LiteralPath $highpassPath) { throw "highpass output already exists" }
    Invoke-Ffmpeg -LogName 'highpass.log' -ToolArgs @(
        '-hide_banner', '-nostats', '-nostdin', '-n', '-i', $current,
        '-af', "highpass=f=$highpassHz", '-c:a', 'pcm_s16le', $highpassPath
    )
    Assert-Decodable -Path $highpassPath
    $current = $highpassPath
    Write-Output "step=highpass file=$([System.IO.Path]::GetFileName($highpassPath))"
    Write-Output "heard=false"
}

if (Want-Step 'deesser') {
    Assert-HelpHas -FilterName 'deesser' -LogName 'help_deesser.txt' -Patterns @(
        '(?m)^\s+i\s+<', '(?m)^\s+m\s+<', '(?m)^\s+f\s+<', '(?m)^\s+s\s+<'
    )
    $deesserPath = Join-Path $workFull ("02_deesser_i" + $deesserI + ".wav")
    if (Test-Path -LiteralPath $deesserPath) { throw "deesser output already exists" }
    Invoke-Ffmpeg -LogName 'deesser.log' -ToolArgs @(
        '-hide_banner', '-nostats', '-nostdin', '-n', '-i', $current,
        '-af', "deesser=i=${deesserI}:m=${deesserM}:f=${deesserF}:s=o",
        '-c:a', 'pcm_s16le', $deesserPath
    )
    Assert-Decodable -Path $deesserPath
    $current = $deesserPath
    Write-Output "step=deesser file=$([System.IO.Path]::GetFileName($deesserPath))"
    Write-Output "heard=false"
}

if (Want-Step 'eq') {
    $eqPath = Join-Path $workFull ("03_eq_g" + $eqG + ".wav")
    if (Test-Path -LiteralPath $eqPath) { throw "eq output already exists" }
    Invoke-Ffmpeg -LogName 'eq.log' -ToolArgs @(
        '-hide_banner', '-nostats', '-nostdin', '-n', '-i', $current,
        '-af', "equalizer=f=${eqHz}:t=o:w=${eqW}:g=${eqG}",
        '-c:a', 'pcm_s16le', $eqPath
    )
    Assert-Decodable -Path $eqPath
    $current = $eqPath
    Write-Output "step=eq file=$([System.IO.Path]::GetFileName($eqPath))"
    Write-Output "heard=false"
}

if (Want-Step 'compressor') {
    $compPath = Join-Path $workFull '04_compressor.wav'
    if (Test-Path -LiteralPath $compPath) { throw "compressor output already exists" }
    Invoke-Ffmpeg -LogName 'compressor.log' -ToolArgs @(
        '-hide_banner', '-nostats', '-nostdin', '-n', '-i', $current,
        '-af', "acompressor=threshold=${compThreshold}:ratio=${compRatio}:attack=${compAttack}:release=${compRelease}:makeup=${compMakeup}",
        '-c:a', 'pcm_s16le', $compPath
    )
    Assert-Decodable -Path $compPath
    $current = $compPath
    Write-Output "step=compressor"
    Write-Output "heard=false"
}

$product = $null
if (Want-Step 'loudnorm') {
    Measure-Loudness -Path $current -StatsName 'pass1.json' -LogName 'pass1.log'
    $pass1 = Join-Path $workFull 'pass1.json'
    $measuredI = Get-JsonToken -Path $pass1 -Key 'input_i'
    $measuredTp = Get-JsonToken -Path $pass1 -Key 'input_tp'
    $measuredLra = Get-JsonToken -Path $pass1 -Key 'input_lra'
    $measuredThresh = Get-JsonToken -Path $pass1 -Key 'input_thresh'
    $measuredOffset = Get-JsonToken -Path $pass1 -Key 'target_offset'
    $loudPath = Join-Path $workFull '06_loudnorm.wav'
    if (Test-Path -LiteralPath $loudPath) { throw "06_loudnorm.wav already exists" }
    $filter = "loudnorm=I=${loudI}:TP=${loudTp}:LRA=${loudLra}:measured_I=${measuredI}:measured_TP=${measuredTp}:measured_LRA=${measuredLra}:measured_thresh=${measuredThresh}:offset=${measuredOffset}:linear=true"
    Invoke-Ffmpeg -LogName 'loudnorm.log' -ToolArgs @(
        '-hide_banner', '-nostats', '-nostdin', '-n', '-i', $current,
        '-af', $filter, '-ar', $sampleRate, '-c:a', 'pcm_s16le', $loudPath
    )
    Assert-Decodable -Path $loudPath
    $outProbe = Read-Probe -Path $loudPath -LogName 'probe_loudnorm.json'
    $outRate = Get-ProbeToken -JsonText $outProbe -Key 'sample_rate'
    if ($outRate -ne $sampleRate) { throw "sample rate is $outRate, expected $sampleRate" }
    Measure-Loudness -Path $loudPath -StatsName 'loudnorm_out.json' -LogName 'loudnorm_out.log'
    $resultI = Get-JsonToken -Path (Join-Path $workFull 'loudnorm_out.json') -Key 'input_i'
    $resultTp = Get-JsonToken -Path (Join-Path $workFull 'loudnorm_out.json') -Key 'input_tp'
    $resultPeak = Get-MaxVolume -Path $loudPath -LogName 'loudnorm_peak.log'
    Write-Output "step=loudnorm measured_I=$measuredI measured_TP=$measuredTp measured_LRA=$measuredLra measured_thresh=$measuredThresh offset=$measuredOffset"
    Write-Output "out_i=$resultI out_tp=$resultTp max_volume=$resultPeak sample_rate=$outRate"
    Write-Output "heard=false"
    $current = $loudPath
    $product = $loudPath
}

$runLimiter = (($Step -eq 'all') -or ($Step -eq 'limiter')) -and ($useLimiter -eq 'true')
if ($runLimiter) {
    Assert-HelpHas -FilterName 'alimiter' -LogName 'help_alimiter.txt' -Patterns @(
        '(?m)^\s+limit\s+<', '(?m)^\s+attack\s+<', '(?m)^\s+release\s+<', '(?m)^\s+level\s+<'
    )
    $limitPath = Join-Path $workFull '07_limiter.wav'
    if (Test-Path -LiteralPath $limitPath) { throw "07_limiter.wav already exists" }
    Invoke-Ffmpeg -LogName 'limiter.log' -ToolArgs @(
        '-hide_banner', '-nostats', '-nostdin', '-n', '-i', $current,
        '-af', "alimiter=limit=${limitValue}:attack=${limitAttack}:release=${limitRelease}:level=false",
        '-c:a', 'pcm_s16le', $limitPath
    )
    Assert-Decodable -Path $limitPath
    Write-Output "step=limiter"
    Write-Output "heard=false"
    $product = $limitPath
}

if ($Step -eq 'all' -and $null -ne $product) {
    $comparePath = Join-Path $workFull 'compare_before_then_after.wav'
    if (Test-Path -LiteralPath $comparePath) { throw "compare file already exists" }
    $graph = "[0:a]aresample=${sampleRate},apad=pad_dur=0.5[a0];[1:a]aresample=${sampleRate}[a1];[a0][a1]concat=n=2:v=0:a=1[a]"
    Invoke-Ffmpeg -LogName 'compare.log' -ToolArgs @(
        '-hide_banner', '-nostats', '-nostdin', '-n', '-i', $beforePath, '-i', $product,
        '-filter_complex', $graph, '-map', '[a]', '-ar', $sampleRate, '-c:a', 'pcm_s16le', $comparePath
    )
    Assert-Decodable -Path $comparePath
    Write-Output "step=compare"
    Write-Output "heard=false"
}

$hashAfter = (Get-FileHash -Algorithm SHA256 -LiteralPath $inputFull).Hash
if ($hashAfter -ne $hashBefore) { throw "input hash changed" }

$utf8 = New-Object System.Text.UTF8Encoding $false
$notePath = Join-Path $workFull 'last_run.json'
if (Test-Path -LiteralPath $notePath) { throw "last_run.json already exists" }
$note = @"
{
  "heard": false,
  "input_sha256": "$hashBefore",
  "step": "$Step",
  "highpass_hz": "$highpassHz",
  "deesser_i": "$deesserI",
  "eq_gain_db": "$eqG",
  "sample_rate": "$sampleRate",
  "use_limiter": $useLimiter
}
"@
[System.IO.File]::WriteAllText($notePath, $note.Trim() + "`n", $utf8)
Write-Output "input_sha256=$hashBefore"
Write-Output "heard=false"
if ($Step -eq 'all' -or $Step -eq 'loudnorm') {
    $finalI = Get-JsonToken -Path (Join-Path $workFull 'loudnorm_out.json') -Key 'input_i'
    Write-Output "RESULT_I=$finalI"
}
Write-Output "OK"
