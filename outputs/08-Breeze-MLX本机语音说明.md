# Breeze MLX 本机语音说明

## 直接结论

`mlx-community/Breeze-TTS-2-mlx-8bit` **在这台 Apple Silicon Mac 上能用**。已下载真实 8bit 权重（不是 LFS 指针），通过 `Shoofio/gust-breeze-tts-2-mlx-server` 的 MLX 后端启动，验证结果：

- `GET /health`：`{"status":"ok","sample_rate":24000,"ws_port":8081}`
- 服务日志：`backend: mlx`、`weights: 8bit`、`device: mlx:gpu`
- `GET /v1/audio/speech.wav` 生成了 15.6 秒中文 WAV：`outputs/Breeze-MLX-中文试听.wav`
- `POST /v1/audio/speech` 返回 `audio/pcm`、24 kHz、单声道、s16le；这是原生应用实际使用的接口

不需要 API Key、不联网、不需要 NVIDIA GPU。旧的官方 CUDA 部署包、Piper 本地神经语音、OpenAI Key 语音设置已经删除；网页体验小样和原生 SwiftUI 桌面应用保留。

## 项目文件在哪

- 原生应用：`outputs/同桌老师原生版.app`
- 应用图标：`outputs/同桌老师-图标.png`（已绑定为 `AppIcon.icns`）
- 网页版小样：`outputs/02-语音家教体验小样.html`
- 中文试听：`outputs/Breeze-MLX-中文试听.wav`
- 原生源码：`work/TutorVoiceNative/Sources/main.swift`
- 编译脚本：`work/TutorVoiceNative/build.sh`
- MLX 服务源码：`work/gust-breeze-tts-2-mlx-server/`
- MLX 权重缓存：`work/BreezeMLX/cache/hub/models--mlx-community--Breeze-TTS-2-mlx-8bit/`
- 启动脚本：`work/BreezeMLX/start.command`
- 服务入口：`work/BreezeMLX/bin/launch_server.py`

## 怎么启动 / 停止

通常不需要手动启动：打开 `outputs/同桌老师原生版.app` 后，应用会检查 `/health`，未运行则自动拉起本机服务；首次加载模型约 5–8 秒，应用也会在说话前等 ready。

如需预热或排障，可双击 `work/BreezeMLX/start.command`，或在终端执行：

```bash
cd /Users/Admin1/Documents/Codex/2026-11-11/ai-workbuddy-ai-hm-dianping-agent
bash work/BreezeMLX/start.command
```

脚本会检查 `http://127.0.0.1:8080/health`；若服务未启动，会在终端后台拉起 MLX 服务并等待 ready。日志在 `/private/tmp/breeze-mlx-server.log`。应用自动启动的服务会随应用退出而关闭；手动脚本启动的服务保持该终端窗口开着即可。

停止服务：

```bash
pkill -f 'work/BreezeMLX/bin/launch_server.py'
```

健康检查：

```bash
curl http://127.0.0.1:8080/health
```

## 原生应用怎么用

1. 打开 `outputs/同桌老师原生版.app`；首次说话时应用会自动检查并拉起本机服务。
2. 点 ▶ 开始上课；左侧球体在说话时波动，右侧是题目、文章、讲义与学习资料。
3. 点 ⚙ 可以改「老师语气设计」并试听一句；默认服务地址是 `http://127.0.0.1:8080`。

也可以先手动运行 `work/BreezeMLX/start.command` 预热服务。

应用只调用本机 `POST /v1/audio/speech`，把返回的 24 kHz s16le PCM 包成 WAV 播放。设置保存在 `~/Library/Application Support/同桌老师/voice-settings.json`，里面不再有 API Key。

## 兼容性与自然度

这版用的是用户指定的 8bit MLX 权重，适合 16 GB 内存的 Apple Silicon Mac，体积约 4.3 GB。服务本身支持 Voice Design：设置面板里的语气描述会决定音色、节奏和情绪，比 macOS 自带 TTS 与 Piper 更接近 ChatGPT 语音的自然表达。

它仍是「整句合成后播放」的 TTS，不是 ChatGPT 语音那种全双工实时会话；球体波动、讲完停顿、学生输入、老师追问由原生应用状态机驱动。8bit 权重比上游默认 mixed/bf16 精度低；若以后想追求更高音质，可把权重换为 `Shoof/Gust-Breeze-TTS-2-MLX-Realtime`，但那不是这次用户指定的 8bit 仓库。

## 许可提醒

`gust-breeze-tts-2-mlx-server` 源码为 Apache 2.0；**Breeze TTS 2 权重、派生模型和自托管输出仅限研究和非商业使用**。当前项目可作为个人学习体验。若以后要商业化，需要向 BreezeBlue 获取商业授权，或换用允许商用的语音模型。

## 已验证

- 8bit MLX 权重可加载，MLX GPU 后端可用。
- `GET /v1/audio/speech.wav` 与 `POST /v1/audio/speech` 均可生成中文语音。
- 原生 SwiftUI 应用重新编译通过，旧的 Piper / OpenAI Key / 系统 TTS 代码路径已移除。
- 网页版小样、图标、左右布局与教学资料区保留。
- AI 生成语音在设置面板明确标注「AI 生成语音，不是真人声音」。
