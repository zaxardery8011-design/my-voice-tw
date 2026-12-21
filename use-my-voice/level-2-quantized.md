# 等級 2：量化版

用兩個較小的檔，加上作者編好的執行檔，讓一段參考音去念新的句子。一般使用者不要自己編譯。

量化檔的作者是 BricksDisplay，頁面是 [BreezyVoice-GGUF](https://huggingface.co/BricksDisplay/BreezyVoice-GGUF)。執行程式的作者是 mybigday，倉庫是 [codec.cpp](https://github.com/mybigday/codec.cpp)。兩位都不是聯發科官方，也不是我們。模型頁標 Apache-2.0。商用前請自己再看一次原頁。

標準的 llama.cpp 目前沒有這個架構。要用 codec.cpp 自帶、或它發行頁裡編好的那一版，不要換成別處下載的 llama.cpp。

## 下載哪兩個檔

作者建議、我們也實際跑過的一組：

- `breezyvoice-lm-f16.gguf`
- `breezyvoice-codec-q8_0.gguf`

兩檔合計約 840MB。放到使用者指定的資料夾，不要放進這個說明包。

作者頁面上還有別的大小。下面是作者寫的，我們沒測：較小的一組約 470MB（`breezyvoice-lm-q4_k_m.gguf` 配 `breezyvoice-codec-q4_k_m.gguf`）；較大的一組約 1.2GB（`breezyvoice-lm-f16.gguf` 配 `breezyvoice-codec-f16.gguf`）。同頁還列了 codec 的 f32 約 1.5GB、q5 約 331MB，以及 lm 的 q8 約 250MB。不要把這些沒測過的檔說成我們驗過。

下載後用作者發行的校驗值對一次。我們對過、而且本機檔案一致的是這兩個：

- `breezyvoice-lm-f16.gguf` 的 SHA256：`e6720cbeeda8409c5b67b9cd3187b9f38de5f9668a51270ccca3504de368ce66`
- `breezyvoice-codec-q8_0.gguf` 的 SHA256：`d4fa6c73a104814f3af0e189ec2942a54e47ad708207c19ddc202628df166872`

## 執行檔：用編好的，不要自己編

到 [codec.cpp v0.1.0](https://github.com/mybigday/codec.cpp/releases/tag/v0.1.0) 下載編好的壓縮檔。Windows、macOS、Linux 都有。我們只在 Windows 上跑過。解壓後，執行檔在 `bin/tts-server`（Windows 是 `bin\tts-server.exe`）。不要只把那一個檔拷走，同目錄的程式庫要留在一起。

我們跑過的兩個 Windows 壓縮檔：

- `codec-v0.1.0-bin-windows-x64-cpu.zip`
- `codec-v0.1.0-bin-windows-x64-vulkan.zip`

作者寫 x86-64 需要 AVX2。我們沒有另測舊處理器。我們曾經用舊的 MinGW 8.1 做配置，三次都失敗，沒有編完。細節在 `troubleshooting.md`。不要再走編譯，除非使用者明確要排編譯環境，而且先看過那一則。

## 繁體中文 Windows：不要用 tts-cli 打中文

`tts-cli` 若從命令列接收中文，在繁體中文 Windows 上會被系統編碼轉壞，念出來是亂碼。結束碼仍可能是 0。不要改系統語系，也不要連跑第三次。

改用同包的 `tts-server`。文字用 UTF-8 的 JSON 送。腳本 `say.py` 只做這件事，而且只用 Python 標準函式庫。macOS、Linux 我們沒測；那邊也不要假設命令列一定安全，同樣走 `say.py`。

## 怎麼跑

參考音要是 PCM 16-bit 的 WAV，長度不要超過 30 秒，並且有一份人耳對過的逐字稿。怎麼錄、怎麼切、怎麼對稿，讀 `record-and-reference.md`。兩個文字檔都存成 UTF-8。

先問過同意，也問過要不要下載。然後：

先照 `CONSENT.md` 準備 `settings.json`。

Windows PowerShell（一行一個參數，行尾的反引號 ` 是換行接續，要一起複製）：

```powershell
python say.py `
  --settings   "你的工作資料夾/settings.json" `
  --server     tts-server的路徑 `
  --backbone   breezyvoice-lm-f16.gguf `
  --model      breezyvoice-codec-q8_0.gguf `
  --ref-audio  參考音.wav `
  --ref-text   逐字稿.txt `
  --text       要念的.txt `
  --output     新檔.wav `
  --voice-dir  一個空資料夾
```

macOS 或 Linux（行尾是反斜線 \）：

```bash
python3 say.py \
  --settings   "你的工作資料夾/settings.json" \
  --server     tts-server的路徑 \
  --backbone   breezyvoice-lm-f16.gguf \
  --model      breezyvoice-codec-q8_0.gguf \
  --ref-audio  參考音.wav \
  --ref-text   逐字稿.txt \
  --text       要念的.txt \
  --output     新檔.wav \
  --voice-dir  一個空資料夾
```

路徑可以寫完整路徑，也可以寫相對於目前資料夾的路徑。

腳本只聽 `127.0.0.1`。它會找一個沒用的埠，用完把伺服器關掉。輸出檔已存在就停，不會覆蓋。它不傳溫度、top-k、top-p、min-p、種子。作者把建議值寫在模型檔裡：溫度 1.0、top-k 25、top-p 1.0、min-p 0。腳本不改這些。`--voice-dir` 裡會留下伺服器用參考音做出來的聲音檔（`voice_` 開頭的 `.gguf` 與 `.json`），它等於使用者的聲音，不要上傳、不要分享；撤回同意或不再使用時，刪掉這個資料夾。第一次啟動要先把兩個模型讀進記憶體，可能要數分鐘，看起來像沒反應。等它自己結束。不要同時再打開第二個伺服器。

顯卡版把 `--server` 換成 vulkan 那包的 `tts-server`，並加上 `--gpu`。先跑 CPU。使用者聽完還想試速度，再問他要不要跑顯卡版。

官方倉庫 `data/example.wav` 是一支公開範例音，長度在 30 秒以內。對應逐字稿寫在該專案說明的單句範例裡，欄位是參考音逐字稿，不要把別人的說明整段抄進這個資料夾。那是別人的示範，不是使用者的聲音。要用自己的聲音，就換上使用者的參考音和他自己對過的稿。

## 我們那一次的速度和字準

測試機：Windows 10 繁體中文，獨立顯卡 RTX 3070 8GB。合成時執行緒設成 8。這台處理器有 22 核、44 條邏輯處理器，那次沒有用滿。模型就是上面作者建議的兩個檔。五句，共 86 個字，只跑一次，不是平均值。那次把種子固定成 0，溫度那些沒有在命令列改寫。`say.py` 連種子也不傳，所以使用者跑出來的不必和下面相同。

- CPU：辨識差 3 個字。完整版另一次也是差 3 個字。1 秒聲音大約等 5 到 5.6 秒。記憶體大約 1.6GB。
- 顯卡（Vulkan）：辨識差 9 個字。第一句暖機大約 34 秒，之後 1 秒聲音大約 0.6 秒。記憶體大約 1.3GB。

只有五句，不能說顯卡版一定比較不準。辨識只量有沒有念錯字，不量像不像。像不像：本人聽過，說像、可以用，這是一個人的反應，不是測試成績。完整版在 CPU 上，一句大約 4 秒的聲音要 70 到 110 秒，拿來對照。

做完把 wav 放給使用者聽。聽得過去就停，不要進入微調。伺服器行程還在，就不要當成成功。
