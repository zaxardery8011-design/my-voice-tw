# 等級 3：完整模型

這一級用原模型，大約 3.2GB，不是量化版那兩個檔。程式在 [mtkresearch/BreezyVoice](https://github.com/mtkresearch/BreezyVoice)。模型頁是 [MediaTek-Research/BreezyVoice](https://huggingface.co/MediaTek-Research/BreezyVoice)。舊名 BreezyVoice-300M 會開到同一頁。請在指令裡寫現在的名字。程式預設字串目前仍是舊名，不要假設沒寫參數就一定載到別的一顆；頁面是同一個。

模型頁標 Apache-2.0。商用前請自己再看一次原頁。這包不把授權說成已經可以商用。

我們沒有在做這包時重跑完整版。下面的秒數是先前 CPU 上的紀錄：一句大約 4 秒的聲音，大約 70 到 110 秒。量化版的對照寫在 `level-2-quantized.md`。

## 開工前

1. 同意仍在。沒有就停。
2. 問過使用者，他明確同意之後才克隆、才安裝。
3. 看 `python` 是不是 3.10。說明書寫 Python 3.10。我們在 Windows 上用 Python 3.12.10 照官方 requirements 安裝，那次失敗，沒有合成。不是 3.10 就停，不要改 requirements 硬裝，也不要連換版本試第三次。
4. 錄音、切句、逐字稿，讀 `record-and-reference.md`。逐字稿沒有人耳對過，不要送進合成。

## 單句

說明書要求執行前設定 `PYTHONUTF8=1`。先確認輸出檔不存在。單句程式會直接存檔，沒有「已存在就略過」。

Windows PowerShell：

```powershell
if (Test-Path -LiteralPath .\out\line_01.wav) { throw 'output already exists' }
$env:PYTHONUTF8 = '1'
python single_inference.py --content_to_synthesize "要念的那一句" --speaker_prompt_audio_path ".\reference.wav" --speaker_prompt_text_transcription "人耳對過的參考音逐字稿" --output_path ".\out\line_01.wav" --model_path "MediaTek-Research/BreezyVoice"
```

macOS 或 Linux 把環境變數寫成 `export PYTHONUTF8=1`，路徑用 `./`。

參數：

- `--content_to_synthesize`：要念的新文字。必填。
- `--speaker_prompt_audio_path`：參考音。必填。
- `--speaker_prompt_text_transcription`：參考音逐字稿。程式把它當成選填，不給就會自己辨識。這裡一定要給人耳對過的稿，不要省略。
- `--output_path`：一定要給新路徑。程式預設是 `results/output.wav`，不要用預設，避免撞上舊檔。
- `--model_path`：寫 `MediaTek-Research/BreezyVoice`。

目前程式把輸出 wav 寫成 22050 Hz。這包沒有重跑，不要把它說成這台機器已經合成成功。

## 很多句

CSV 實際讀四欄，檔名不含副檔名，程式自己加 `.wav`：

```csv
speaker_prompt_audio_filename,speaker_prompt_text_transcription,content_to_synthesize,output_audio_filename
reference,人耳對過的參考音逐字稿,要念的那一句,line_01
```

參考音放在指定資料夾，檔名是 `reference.wav`。輸出檔已存在時，批次程式會略過該列，不會覆寫。

```bash
export PYTHONUTF8=1
python batch_inference.py --csv_file ./lines.csv --speaker_prompt_audio_folder ./references --output_audio_folder ./out --model_path "MediaTek-Research/BreezyVoice"
```

Windows 把 `export PYTHONUTF8=1` 換成 `$env:PYTHONUTF8 = '1'`。這包沒有重跑批次。

## 聽完就停

先聽沒有手改注音的那一版。聽得過去就停，不要進入微調。注音寫法在 `record-and-reference.md`。某個字不對，只改那個字，輸出到新檔，再請使用者聽。

跑不通就看 `troubleshooting.md`。不要連改三次環境。
