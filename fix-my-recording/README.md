# 修自己的錄音

這條不用模型。腳本只呼叫 ffmpeg 和 ffprobe。先確認兩個都能跑：

```text
ffmpeg -version
ffprobe -version
```

有一個失敗：停，問使用者要不要安裝 ffmpeg。沒有明確同意就不要安裝。

## 聽、選、記

1. 複製 `settings.example.json` 成使用者自己的 `settings.json`。不要改範例檔。同意之後才把 `voice_is_self_or_written_consent` 設成 `true`。
2. 一次只改一個數字。工作夾由使用者指定，必須在這個說明包外，每次用新的子資料夾，例如 `<使用者工作根目錄>/highpass-80`。腳本不會覆寫已存在的輸出。
3. 跑腳本。它會確認原檔雜湊沒變，也會檢查新檔解得出來。
4. 請使用者聽。你不選邊。他選了，才把數字寫回他的 `settings.json`，並在試聽紀錄 `listening-log.md` 把那一行改成 `heard=true`。這個檔放在使用者指定的工作資料夾，每試一個數字寫一行：`參數｜數值｜輸出檔｜heard=false`。腳本會印出 `heard=false` 提醒你，但不會替你寫 `listening-log.md`，也不會把試聽狀態改成 true。`fix.ps1` 和 `fix.sh` 另會在工作夾寫 `last_run.json`，這是腳本的執行紀錄，不要手動修改；使用者是否聽過，只看 `listening-log.md`，不要去改 JSON 裡的 `heard=false`。

第一次走這圈時用單步，不要一開始就跑完整條。數字都定了、每一筆 heard 都是 true，才用預設的整條。

下面的指令假設目前的資料夾就是 `fix-my-recording`。Windows 請用 PowerShell 7（指令名稱是 `pwsh`）。腳本拒絕舊版 Windows PowerShell。

Windows：

```powershell
./fix.ps1 -InputFile 原檔 -SettingsFile .\settings.json -WorkDir '<使用者工作根目錄>\run1' -Step highpass
```

macOS 或 Linux：

```bash
bash ./fix.sh --input 原檔 --settings ./settings.json --work '<使用者工作根目錄>/run1' --step highpass
```

請先把 `<使用者工作根目錄>` 換成使用者指定、位於說明包外的實際路徑；`run1` 必須是新的工作資料夾。

`--step` 可以是 `highpass`、`deesser`、`eq`、`compressor`、`loudnorm`、`limiter`。省略就是 `all`，會按設定檔把整條跑完。單步時，`-InputFile` / `--input` 用上一支耳朵選中的 wav，不是永遠用最初那支。高通那一步才從原檔的複本開始。

原檔路徑由使用者給。腳本先複製成工作夾裡的 `00_input.wav`。目的地已存在就停。原檔不要放在工作夾裡面，腳本發現這樣會停。

## 雙聲道

`channels` 不是 1 時，腳本停下來問。一般錄音常是雙聲道。使用者同意後，把 `mono_agreed` 設成 `true`，再跑一次。腳本用 `-ac 1` 另存 `00_mono.wav`，不改原檔。沒有同意就停。

若編碼不是 `pcm_s16le`，腳本先另存 `00_pcm.wav`，再往下做。

## 參數往哪邊轉

數字的意義如下。沒有寫在這裡的，不要補。濾鏡 help 的名字或範圍和腳本對不上時，腳本會停。

高通 `highpass_hz`，起點 `80`。我們在合成語音上用過。調高，低頻更少，人聲變薄，過頭會空洞。調低，隆隆聲和風聲更多，過頭會悶。要對照就另開一個工作夾改成 `120`。`120` 只是一次只改一個參數的對照，不是比較好的建議。不要省略這個數字。這顆濾鏡的預設頻率會把人聲的主體拿掉。

去齒音 `deesser_i`，起點 `0.4`，是起始猜測。我們在合成鏈上沒用過這顆。`deesser_m` 起點 `0.5`，`deesser_f` 起點 `0.5`。`deesser_f` 是 0 到 1 的位置，不是赫茲，不要填 6000。`i` 調高，齒音被壓得更多，過頭會悶、字頭含糊，或聽到抽吸。`i` 調低就回到沒有去齒音的那條鏈。腳本固定用 `s=o`，聽處理後的聲音。不要把只剩齒音的那檔當成品。

EQ：`eq_hz` 起點 `4000`，`eq_w_oct` 起點 `0.75`，`eq_gain_db` 起點 `3`。我們用過。寬度單位是八度，腳本會寫上，不要改成別的寬度單位。一次只動增益。調高更亮，過頭會刺，齒音也更明顯。調低或改 `0` 會變暗、變遠。中心頻率若要動，放在另一步，先在 3000 到 5000 之間聽。那是紀錄裡的亮度區間，不是掃頻圖。

壓縮：`compressor_threshold` 起點 `0.125`，`compressor_ratio` 起點 `2`，`compressor_attack` 起點 `20`，`compressor_release` 起點 `200`，`compressor_makeup` 保持 `1`。我們用過。`0.125` 用 20×log10 換算約 −18 dB，這是換算，不是對這支錄音量到的響度。attack、release 我們的紀錄當成毫秒。門檻調小會更早開始壓，過頭會喘。比例調高會壓得更狠，超過 4 很容易聽到抽吸。attack 調小，字頭變軟。release 調小，音量起伏變快。不要靠 makeup 追響度。

響度：`loudnorm_I` 起點 `-16`，`loudnorm_TP` 起點 `-1`，`loudnorm_LRA` 起點 `11`。單位是 LUFS、dBTP、LRA。第一遍只測量。第二遍填回這一支檔自己的五個值，並寫上線性模式。`sample_rate` 只有兩種填法：沿用我們合成語音的起點就用 `32000`；要留原取樣率，就填 ffprobe 讀到的數字，例如 `16000`。不要省略。畫面裡出現的 192000 是這顆濾鏡內部用來算真峰值的取樣率，不是原檔的取樣率，不要寫進成品。腳本會再量一次。整合響度差零點幾就停下來給人聽，不要自動再加一筆增益。重測的 LRA 可以明顯小於 11，那不一定是失敗。`I` 往 `-14` 是更大聲，往 `-20` 是更安靜。我們用過 `-16`。

限制器預設不做。`use_limiter` 是 `false`。真峰值上限在上一節的 `TP`，不是另一顆限制器。只有使用者聽完 `06_loudnorm.wav`、親口說還有爆音，或重測的真峰值比目標更靠近 0，才問要不要開。他說不要，就停在響度那一步。若要開，把 `use_limiter` 設成 `true` 再跑 `limiter`。`limiter_limit` 起點 `0.891`，約是 −1 dBFS 的線性振幅，不是響度那節的真峰值。attack、release 用這顆濾鏡 help 的預設 `5` 和 `50`。這三個都是起始猜測。腳本會把自動電平關掉，避免把剛剛的響度再抬一次。若樣本峰值已經不高於這個 limit，聽起來會幾乎沒變。那只代表沒有再被推一把，不是比較好聽。

## 前後對照

整條跑完時，腳本另寫 `compare_before_then_after.wav`：處理前的那段、半秒靜音、然後是成品。預設成品是 `06_loudnorm.wav`。只有 `use_limiter` 為 true 時，後段才改接限制器。對照檔為了接在一起，會把取樣率轉成設定裡的那個數字。原檔不改。你不要說後段比較好。

## 做完要核對

- 原檔還在，雜湊和開工時相同。腳本結束時會再算一次，不對就停。
- 每支要給人聽的 wav 都解碼通過。
- 響度數字來自該檔的 JSON 或 volumedetect 的 `max_volume`。`max_volume` 是樣本峰值，不是真峰值。`n_samples: 0` 那一行不是峰值。
- 試聽紀錄裡被採用的數字，heard 都是 true。沒聽過的仍是 false。
