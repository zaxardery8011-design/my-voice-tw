# my-voice-tw

把這個資料夾丟給你的 AI，跟它說：照 START_HERE 做。

這包教兩件事：整理自己的一段錄音，或讓 AI 用你自己的聲音念台灣口音的中文。教的是做法。好不好聽由你的耳朵決定，這份說明不替你宣布。

## 先準備什麼

- 只整理錄音：一段你自己的錄音檔、一台裝得了 ffmpeg 的電腦。不用下載任何模型。
- 用自己的聲音念稿：一段你自己的錄音（我們用的是 3 到 10 秒的一整句，不能超過 30 秒），加上你逐字對過的文字稿。量化版要另外下載約 840MB，第一次啟動要等幾分鐘；之後在我們那台電腦的 CPU 上，念 1 秒的聲音大約要等 5 秒（只量過一台）。

## 適合誰

聲音是你本人的，或你已經有書面同意。你願意每做一步就聽一次。沒有同意，就停在第一步。公開影片、直播、別人傳來的語音，都不能代替書面同意。同意要寫什麼，看 `CONSENT.md`。

## 四個等級

先挑一個等級。一次只試一個；條件不夠，就換表上更前面的等級。

| 等級 | 你要有 | 我們量過的條件 |
|---|---|---|
| 1 網頁試聽 | 一個支援網頁圖形的瀏覽器 | 這包沒有重測網頁操作。頁面打得開 |
| 2 量化版 | 約 840MB 的兩個檔，加上作者編好的執行檔 | Windows 10 繁體中文實測過（RTX 3070 8GB），五句、一次。macOS、Linux 沒測。細節在 `use-my-voice/level-2-quantized.md` |
| 3 完整模型 | 約 3.2GB，Python 3.10 | 一句大約 4 秒的聲音，在 CPU 上大約 70 到 110 秒。這包沒有重跑 |
| 4 微調 | 你願意自己找完整模型來練，機器也要帶得動訓練 | 損失有下降。盲聽沒做完。不附權重，也不保證別人的結果 |

量化版和網頁版是社群作者做的，不是聯發科官方，也不是我們做的。其他檔案大小是作者頁面上的數字，我們沒測，寫在 `use-my-voice/level-2-quantized.md`。

## 只想整理錄音

不必下載模型。請 AI 讀 `fix-my-recording/README.md`，用同夾的腳本。腳本只呼叫 ffmpeg。

它會一步一步做：去掉低頻的嗡嗡聲、壓一點刺耳的齒音、讓聲音亮一點、把忽大忽小的音量拉平、最後把整體音量調到適合聽的大小。每一步做完都先給你聽，你說可以才往下。

這些數字是我們在合成語音上用過的起點，不是對你這支錄音量到的結果，真人錄音也還沒用這整條驗過聽感，所以要靠你的耳朵調。不要加變調。

一般人錄的常常是雙聲道。腳本會先問一句。你同意之後，它用 `-ac 1` 另存新檔，再往下做，不改原檔。

## 我們試過什麼

量化版在繁體中文 Windows 上，若把中文直接打進 `tts-cli` 的命令列，念出來會是亂碼。改用同一個壓縮檔裡的 `tts-server`，文字用 UTF-8 的 JSON 送進去，中文就正常。程式和系統設定都沒改。請走 `use-my-voice/say.py`。macOS、Linux 我們沒測。

微調只說到這裡：損失有下降，盲聽沒做完。

## 我們沒試過什麼

- 網頁版的實際點選，以及作者列出、我們沒下載的其他大小。
- macOS、Linux 上的量化版。
- 用注音重測口音。注音寫法在 `use-my-voice/record-and-reference.md`，那是說明書的語法。
- 人聲分離。錄音裡有背景音樂就停。
- 這包沒有重新訓練，也沒有附上任何人的錄音或權重。

像不像：本人聽過完整版和量化版的成品，說像、可以用。這是一個人的反應，不是測試成績。辨識只量字準，不量像不像。只有五句、一次結果，不能由此說顯卡版一定比較不準。

## 連結與致謝

- 原模型：[MediaTek-Research/BreezyVoice](https://huggingface.co/MediaTek-Research/BreezyVoice)。舊名 BreezyVoice-300M 會開到同一頁。程式：[mtkresearch/BreezyVoice](https://github.com/mtkresearch/BreezyVoice)
- 量化檔：[BricksDisplay/BreezyVoice-GGUF](https://huggingface.co/BricksDisplay/BreezyVoice-GGUF)。執行程式：[mybigday/codec.cpp](https://github.com/mybigday/codec.cpp)，編好的檔在 [v0.1.0](https://github.com/mybigday/codec.cpp/releases/tag/v0.1.0)
- 網頁版：[gnehs/BreezyVoice-ONNX](https://huggingface.co/gnehs/BreezyVoice-ONNX)，試聽頁 [tools.gnehs.net/text-to-speech](https://tools.gnehs.net/text-to-speech/)
- ffmpeg 濾鏡說明：[ffmpeg-filters](https://ffmpeg.org/ffmpeg-filters.html)

謝謝 MediaTek-Research、BricksDisplay、mybigday、gnehs。標準的 llama.cpp 目前沒有這個架構，要用 codec.cpp 自帶的版本。

## 同一系列

這包是同一套「把資料夾丟給 AI 照做」的開源包之一，格式跟 [goai-ai-teaches-ai](https://github.com/zaxardery8011-design/goai-ai-teaches-ai) 一樣：先讀 `START_HERE.md`，選一件，照表讀檔、照表驗收。

## 授權

`LICENSE` 是 MIT，只覆蓋這個資料夾裡的文字和腳本。模型與執行程式各看原專案。原模型與上面兩個轉檔版的頁面都標 Apache-2.0。商用前請自己再打開原頁看一次。
