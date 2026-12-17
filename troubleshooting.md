# 常見錯誤

只列我們碰過的訊息。對不到就停，不要連試第 4 次。同一個訊息連續 3 次，寫明卡在哪一步、試過哪三種做法。

| 看到什麼 | 代表什麼 | 先試什麼 |
|---|---|---|
| 繁體中文 Windows 上，`tts-cli` 把中文念成亂碼，結束碼仍可能是 0 | 命令列裡的中文被系統編碼轉壞 | 不要改系統語系。改用 `use-my-voice/say.py`，文字走 UTF-8。不要連跑第三次 |
| 舊的 MinGW 8.1 配 CMake，出現編譯器識別 unknown、簡單 C 程式失敗，或 `no known features for C compiler` | 我們用這套舊編譯器做配置，三次都失敗，沒有編完 | 改用 codec.cpp v0.1.0 編好的壓縮檔。不要為了量化版再編譯一次 |
| Windows 上 Python 3.12.10 照官方 requirements 安裝失敗 | 說明書寫的是 Python 3.10。requirements 裡有只限 Linux 的套件，也有 cp310 的 Linux wheel | 停。不要改用 3.12 連續重裝。問使用者要不要另外準備 Python 3.10 |
| `AttributeError: 'Loader' object has no attribute 'max_depth'` | 載入模型設定時，ruamel.yaml 0.19.1 和當時的載入方式不合 | 停。我們後來把 ruamel.yaml 換成 0.17.21，這則訊息消失，接著出現下面的 ONNX 錯誤。不要在同一次裡連換很多版 |
| `hyperpyyaml 1.2.2 requires ruamel.yaml>=0.17.28` | 0.17.21 低於當時 HyperPyYAML 宣告的下限 | 不要停在 0.17.21。我們後來用的是 0.17.40。這不是每一台機器的保證，換之前先問 |
| `ValueError: This ORT build has ['AzureExecutionProvider', 'CPUExecutionProvider'] enabled`，並要求建立 InferenceSession 時寫明 providers | 這份 ONNX Runtime 不允許省略 providers。當時發生在 G2PW 初始化 | 停下來問。我們後來是在不改原套件原始碼的前提下，讓那個 Session 明示 `providers=['CPUExecutionProvider']`，並且同時把 ruamel.yaml 換成 0.17.40。這兩件事是一起做的，不能說只換 YAML 就解決 |
| `[transformers] Disabling PyTorch because PyTorch >= 2.5 is required but found 2.3.1+cpu` | 警告。我們看過它和上面的錯誤同時出現 | 先看後面有沒有真正的例外。只有這一行時，不要認定聲音已經不能用，也不要認定可以忽略 |
| `load tokenizer failed`，以及 `break model index not valid` | 兩行都出現過 | 不要當成音質沒有受影響。影響未確認。把完整訊息留給使用者，不要連跑到第三次 |
| `ROCm/CUDA torch GPU unavailable`，或 `torch.cuda.is_available()` 是 False | 訓練腳本第一步就停。CPU 版 torch 會這樣 | 不要換訓練參數重跑。先確認即將使用的那個 python。靜態檢查通過不算能訓練 |
| 文字 token 長度 217 或 225，過濾上限 200 | 秒數篩選過了，tokenizer 之後仍可能被丟掉。我們看到的那一輪在存檔前中止，沒有留下權重 | 不要把該輪說成已經變好。先把超過上限的句子拆短或移出，再問要不要重跑 |
| `File '...' already exists` 而且結束碼是 0 | ffmpeg 帶 `-n` 時拒絕覆寫，但結束碼不是失敗碼。我們在 ffmpeg 9.0.1 上看過 | 不要拿掉 `-n`。換新檔名。再算一次舊檔雜湊，確認沒變 |
| 第二遍響度沒寫 `-ar`，輸出變成 192000 Hz | loudnorm 內部的真峰值取樣率漏進了檔案。我們在 ffmpeg 9.0.1 上看過 | 不要刪那支檔。另用帶 `-ar` 的新檔名重跑一次。用 ffprobe 核對新檔 |
| `silencedetect` 結束碼是 0，但沒有 `silence_start` | 門檻不像有聲音的那段。我們在公開範例上用預設附近的線性門檻看過 | 不要連跑同一個數字三次。改用分貝寫法，往更大聲調一階，再請人聽 |
| 濾鏡 help 的參數名和這包寫的不一樣 | 那台 ffmpeg 和我們讀過的 9.0.1 不相同 | 停。把 help 原文給使用者，不要改猜另一組名字 |
