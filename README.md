# HyMT3-Local

Hy-MT3-1.8B 本地翻译服务，基于 [llama.cpp](https://github.com/ggml-org/llama.cpp)，
完全离线运行。提供 OpenAI 兼容接口，可直接接入任何支持 OpenAI API 的客户端。

- 模型：`Hy-MT3-1.8B-Q3_K_S-embQ4K.gguf`（808,062,368 字节 / 770.6 MiB，
  SHA256 `39878e0776e5623776f0f323fab73929db590e5ca580cd11ff3d11e5829cc948`，
  来源 [bloo-i/Hy-MT3-1.8B-GGUF](https://huggingface.co/bloo-i/Hy-MT3-1.8B-GGUF)）
- 推理：llama.cpp b13409（macOS arm64 + Metal；Windows 脚本使用 CUDA/CPU 构建）
- 接口：OpenAI 兼容 `/v1/chat/completions`、`/v1/models`，支持流式与非流式
- 鉴权：启动时自动生成本机 API Key（存放在已被 gitignore 的
  `config/runtime.json`），除 `/health` 外所有接口都需要
  `Authorization: Bearer <API Key>`，错误返回 401
- 空闲 30 秒自动卸载模型，收到请求自动恢复（本机实测唤醒约 0.2–0.4 s 到首字）

## 一键安装

macOS / Linux（克隆后一条命令：下载 llama.cpp 与模型 → 生成本机配置
（含随机 API Key）→ 启动服务 → macOS 安装登录自启 → 生成连接文档）：

```bash
git clone https://github.com/Skit1z/HyMT3-Local.git
cd HyMT3-Local
./install.sh
```

不需要先 clone，用一行命令安装到 `~/HyMT3-Local`（可用 `HYMT3_HOME` 改路径）：

```bash
curl -fsSL https://raw.githubusercontent.com/Skit1z/HyMT3-Local/main/install.sh | bash
```

Windows PowerShell：

```powershell
git clone https://github.com/Skit1z/HyMT3-Local.git
cd HyMT3-Local
powershell -ExecutionPolicy Bypass -File .\install.ps1
# 或一行命令:
# irm https://raw.githubusercontent.com/Skit1z/HyMT3-Local/main/install.ps1 | iex
```

安装脚本可重复执行：已存在的二进制、模型和配置会跳过（模型仍做
SHA256 校验），配置里已有的端口/API Key 不会被覆盖；每次运行都会
按当前配置与正在运行的服务重新生成 `CONNECTION.md`（见下）。

常用选项：

| 选项 / 环境变量 | 说明 |
|---|---|
| `./install.sh --no-start` | 只装好文件与配置，不启动服务 |
| `./install.sh --no-autostart` | 启动服务，但不安装 macOS 登录自启 |
| `HF_ENDPOINT=https://hf-mirror.com` | 模型下载镜像端点 |
| `HYMT3_API_KEY=...` | 指定本机 API Key（默认随机生成 64 位十六进制） |
| `HYMT3_PORT=8081` | 指定服务端口 |
| Windows: `.\install.ps1 -CpuOnly` | 只装 CPU 版 llama.cpp，不用 CUDA |

## 安装完成后看什么：[CONNECTION.md](CONNECTION.md)

仓库里提交的 `CONNECTION.md` 只是一份占位示例。运行
`./install.sh`（或随时 `python3 scripts/write_connection_doc.py`）后，
脚本会用**本机实际配置 + 正在运行的服务实时返回的模型列表**
（`GET /v1/models`）覆盖它，生成你这台机器的准确信息：

| 字段 | 含义 |
|---|---|
| Base URL | 服务地址，如 `http://127.0.0.1:8080` |
| 模型名称 | `/v1/models` 返回的 `id` 全值（通常是模型文件的绝对路径），
  调用时填入请求体 `model` 字段 |
| API Key | 本机生成的 Key（只存在于本机的 `config/runtime.json` 与
  生成后的 `CONNECTION.md` 中，已做 gitignore / skip-worktree，切勿提交） |
| 调用示例 | 已填入上述真实值可直接复制的 curl / Python（urllib 与 OpenAI SDK）/ 流式示例 |

> 改了 `config/runtime.json`（如端口、Key）或模型后，重新运行
> `python3 scripts/write_connection_doc.py` 即可刷新
> `CONNECTION.md` 到当前实际值。

最小调用示例（把 Key 与模型名换成 `CONNECTION.md` 里的本机值）：

```bash
curl -s http://127.0.0.1:8080/v1/chat/completions \
  -H 'Content-Type: application/json' \
  -H 'Authorization: Bearer <API_KEY>' \
  -d '{"model":"<MODEL_ID>","messages":[{"role":"user","content":"请将以下文本翻译为简体中文，仅输出译文：\n\nThe bearing housing must be aligned."}],"max_tokens":128}'
```

命令行翻译客户端（自动读取本机 API Key，含长文本分段、术语表、流式输出）：

```bash
echo "Hello world" | python3 scripts/translate.py
python3 scripts/translate.py --file doc.md --stream
python3 scripts/translate.py --glossary "PINN=物理信息神经网络" --file paper.txt
```

`translate.py` 在超过上下文预算时按自然段/句子边界分段，每段独立
请求；任一段失败或被截断时整体报错，绝不静默输出残缺译文。

## 服务管理

```bash
./scripts/start.sh              # 后台启动，等待 /health 就绪，自动检测端口冲突
./scripts/stop.sh               # 停止（只结束本项目进程；含自启代理时一并卸载）
./scripts/autostart.sh status   # macOS 登录自启状态
./scripts/autostart.sh install  # 重新启用登录自启
./scripts/autostart.sh uninstall
python3 scripts/write_connection_doc.py   # 刷新 CONNECTION.md
```

Windows：`powershell -ExecutionPolicy Bypass -File scripts\start.ps1` / `scripts\stop.ps1`。

日志：`logs/server.log`（手动启动）、`logs/agent.out.log` / `logs/agent.err.log`（自启代理）。

## 内存占用（本机实测，macOS arm64）

| 状态 | 实测 |
|---|---|
| 翻译中（模型已加载） | ~1.04 GB RSS，CPU 0.1% |
| 空闲（模型已卸载休眠） | 物理占用 ~76 MB，CPU ≈ 0% |
| 唤醒 | 收到请求自动加载，首字 0.2–0.8 s |

## 目录结构

```
HyMT3-Local/
├── install.sh / install.ps1   一键安装：下载 + 生成配置 + 启动 + 生成 CONNECTION.md
├── README.md                  本文件：仓库介绍
├── CONNECTION.md              连接信息：默认占位示例；安装后由脚本生成本机实际值
├── config/
│   ├── runtime.example.json   配置模板（提交到仓库）
│   └── runtime.json           本机配置（含 API Key，gitignore，不提交）
├── scripts/                   install / start / stop / autostart（sh + ps1）
│                              translate.py、lib_args.py、write_connection_doc.py
├── tests/                     100 条固定测试集、参考译文、质量评测脚本
└── results/                   实测数据（report.md、benchmark.csv、quality.csv …）
```

`bin/`（llama.cpp 二进制）、`models/`（GGUF 模型）、`logs/`、`run/`
均为运行时/下载产物，已在 `.gitignore` 中，不会进入仓库。

## 配置（config/runtime.json）

首次安装时由 `config/runtime.example.json` 生成；改配置后重跑
`python3 scripts/write_connection_doc.py` 刷新连接文档。

| 字段 | 默认值 | 说明 |
|---|---|---|
| model | models/Hy-MT3-1.8B-Q3_K_S-embQ4K.gguf | 原始 GGUF，未再量化 |
| host / port | 127.0.0.1 / 8080 | 仅本机监听 |
| api_key | 安装时随机生成 | 接口鉴权；留空则安装时自动生成 |
| ctx_size | 2048 | 常用翻译任务的最小上下文 |
| n_gpu_layers | 99 | Metal/CUDA 全量 offload |
| threads | 2 | Metal 下与 4 线程同速但 CPU 时间少约 42%；纯 CPU 推理请改为 4 |
| batch_size / ubatch_size | 256 / 128 | 预填充速度接近最优 |
| parallel | 1 | 单路请求 |
| flash_attn | on | Flash Attention |
| cache_type_k / v | f16 | 默认 FP16 KV Cache |
| cache_ram_mb | 0 | 禁用额外 RAM Prompt Cache |
| sleep_idle_seconds | 30 | 空闲 30 秒卸载模型 |
| mmap / mlock | true / false | 默认 mmap，不锁定内存 |

## 依赖

- macOS 12+ / Windows 10+，约 1.2 GB 磁盘空间（模型 771 MB + llama.cpp）
- 脚本使用系统自带的 `bash` / PowerShell、`curl`、`git`、`python3`
  （仅用于解析/生成配置与连接文档）
- 不需要 Docker、PyTorch、Transformers、Ollama、LM Studio、Electron 或 vLLM

## 测试

```bash
./scripts/benchmark.sh                      # llama.cpp 参数矩阵 → results/benchmark.csv
python3 tests/run_quality.py --tag f16_sampling   # 需先启动服务；自动读取本机 API Key
python3 tests/run_quality.py --tag greedy --greedy
```

实测数据与分析见 `results/report.md`。

## 平台说明

- macOS arm64：已在本机完整验证（见 `results/report.md`）。
- Windows：脚本与配置已提供，但本次没有 Windows 设备，**尚未实测**，
  需在 RTX 3070 Ti 等机器上运行 `install.ps1` / `start.ps1` 并重新记录基准。
- Linux：`scripts/install.sh` 会下载 Ubuntu x64 版构建，未在本机验证。
