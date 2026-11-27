# Breeze-TTS-2 Windows 本机语音说明

## 一句话结论

Windows 端通过 **[HoppouAI/Breeze-TTS-2.cpp](https://github.com/HoppouAI/Breeze-TTS-2.cpp)**（Vulkan / CPU C++ 推理引擎 + GGUF 量化权重）在本地 `http://127.0.0.1:8080` 提供与 Mac 版 `BreezeMLX` **完全一致的 HTTP 接口**：

- `GET /health`：`{"status":"ok","sample_rate":24000,"ws_port":8081,"loaded":true,...}`
- `POST /v1/audio/speech`：流式返回 `audio/pcm`（24 kHz、单声道、`s16le`），可直接被 Web 版 [`outputs/02-语音家教体验小样.html`](02-语音家教体验小样.html) 调用。
- 支持 Voice Design（语气描述）、Voice Clone 与情感标签，不需要 API Key。

---

## 为什么仓库里不直接提交 `.gguf` 和 `.exe`？

`Breeze-TTS-2` 的 GGUF 权重体积在 **2.54 GB – 6.28 GB** 之间（`q8_0` 约 **3.57 GB**，`q4_k` 约 **2.54 GB**），远超 GitHub 单文件 100 MB 硬限制。  
因此与 macOS 版 `work/BreezeMLX/` 保持一致：**仓库内存放启动器与一键安装脚本（`work/BreezeWin/`），二进制运行时与模型权重按需自动下载并忽略出 Git**。

---

## 硬件要求与量化版本选择

| 量化版本 | 文件名 | 文件体积 | 建议显存 / 内存 | 适用场景 |
| :--- | :--- | :---: | :---: | :--- |
| **`q8_0`（默认推荐）** | `breeze-tts-2-q8_0.gguf` | ~3.57 GB | ~4 GB VRAM | 音质接近原版，与 Mac 8-bit 相当 |
| `q6_k` | `breeze-tts-2-q6_k.gguf` | ~3.07 GB | ~3.5 GB VRAM | 兼顾音质与显存占用 |
| `q4_k` | `breeze-tts-2-q4_k.gguf` | ~2.54 GB | ~3 GB VRAM | 小显存显卡或纯 CPU 兜底首选 |
| `f16` | `breeze-tts-2-f16.gguf` | ~6.28 GB | ~7 GB VRAM | 高显存参考音质 |

- **GPU 加速**：官方预编译包采用 **Vulkan** 后端，免装庞大 CUDA Toolkit，支持 NVIDIA、AMD 与 Intel 核显/独显（需要较新的显卡驱动）。
- **CPU 兜底**：无合适 GPU 时可自动或通过 `-Cpu` / `BREEZE_CPU=1` 回退 CPU（需支持 AVX2 的 x64 处理器，2013 年后主流 CPU 均支持；长句生成速度会低于 GPU）。

---

## 安装与启动步骤（Windows 10 / 11）

### 1. 一键下载预编译引擎与 GGUF 模型
在仓库根目录双击 `work\BreezeWin\download_model.bat`，或在 PowerShell 中执行：

```powershell
# 默认安装 v0.1.7 Windows Vulkan 运行时 + q8_0 权重（优先走 hf-mirror）
powershell -ExecutionPolicy Bypass -File work\BreezeWin\download_model.ps1

# 如果显存 <= 4 GB 或想节省空间，可切换 q4_k 轻量版：
powershell -ExecutionPolicy Bypass -File work\BreezeWin\download_model.ps1 -Variant q4_k

# 如果下载中途中断，重新执行同一命令即可自动断点续传（curl -C -）
```

如有本地已下载好的离线包，也可直接导入：
```powershell
powershell -ExecutionPolicy Bypass -File work\BreezeWin\download_model.ps1 `
  -ImportRuntime C:\Downloads\breeze-tts-2-v0.1.7-windows-x64-vulkan.zip `
  -ImportModel C:\Downloads\breeze-tts-2-q8_0.gguf
```

### 2. 一键启动桌面应用窗口（推荐）
双击 `work\BreezeWin\start_tutor_win.bat`，或在 PowerShell 中运行：
```powershell
powershell -ExecutionPolicy Bypass -File work\BreezeWin\start_tutor_win.ps1
```
该脚本会自动完成三件事：
1. 若已安装 Windows Breeze-TTS-2，则在后台启动 `http://127.0.0.1:8080` 语音服务（未安装时自动提示并由浏览器系统语音兜底）。
2. 若本机安装了 Python 3.9+，则在后台启动 `TutorBackend`（`http://127.0.0.1:8787`，自动启用 `TUTOR_ALLOW_DEV_ANON=1`）。
3. 自动使用 Edge 或 Chrome 的 `--app` 独立窗口模式打开同桌老师界面。

### 3. 仅单独启动 Breeze 语音服务
```powershell
# 默认 Vulkan 模式
work\BreezeWin\start.bat

# 或强制使用 CPU 模式
powershell -ExecutionPolicy Bypass -File work\BreezeWin\start.ps1 -Cpu
```
也可以通过 Python 启动器查看完整拼接命令：
```powershell
python work\BreezeWin\bin\launch_server.py --dry-run
python work\BreezeWin\bin\launch_server.py
```

---

## 仓库文件一览

- `work/BreezeWin/download_model.ps1` / `download_model.bat`：一键拉取或导入 Windows Vulkan 运行时（`breeze-server.exe`）与 GGUF 权重
- `work/BreezeWin/start.ps1` / `start.bat`：后台启动 `breeze-server.exe` 并轮询 `/health` 就绪状态
- `work/BreezeWin/start_tutor_win.ps1` / `start_tutor_win.bat`：一站式拉起 `8080` 语音 + `8787` Agent 后端 + Edge/Chrome 独立应用窗口
- `work/BreezeWin/bin/launch_server.py`：跨平台可测试的 Windows 服务端路径解析与启动包装器

---

## 许可与合规提醒

`HoppouAI/Breeze-TTS-2.cpp` 推理引擎代码采用 **Apache 2.0** 协议；**Breeze-TTS-2 模型权重及自托管输出音频仍受上游 BreezeBlue Research and Non-Commercial License 约束（仅限研究与个人非商业学习使用）**。如需商业部署，请在设置中切换为商用授权语音接口。
