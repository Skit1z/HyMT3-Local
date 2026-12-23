# HyMT3-Local

Hy-MT3-1.8B 本地翻译服务（llama.cpp，完全离线）：
OpenAI 兼容接口、API Key 鉴权、空闲 30 秒自动卸载模型省内存。

## 一键安装

```bash
git clone https://github.com/Skit1z/HyMT3-Local.git && cd HyMT3-Local && ./install.sh
# 或一行命令（自动 clone 到 ~/HyMT3-Local）：curl -fsSL https://raw.githubusercontent.com/Skit1z/HyMT3-Local/main/install.sh | bash
# Windows PowerShell：.\install.ps1（或 irm https://raw.githubusercontent.com/Skit1z/HyMT3-Local/main/install.ps1 | iex）
```

会依次：下载 llama.cpp+模型（SHA256 校验）→ 生成本机配置 `config/runtime.json`
（含随机 API Key，不入 Git）→ 启动服务 → macOS 装登录自启 → 生成 `CONNECTION.md`。
可重复执行，不覆盖已有配置；`HF_ENDPOINT` 可换模型镜像，
`--no-start` / `--no-autostart` 可跳过启动/自启。

## 连接与调用

安装后看 **[CONNECTION.md](CONNECTION.md)**：脚本按本机配置与运行中服务
（`GET /v1/models`）实时写入真实的 API 地址、模型名、API Key 和可直接
复制的调用示例；改配置后跑 `python3 scripts/write_connection_doc.py` 刷新。
最小示例（把尖括号换成本机 `CONNECTION.md` 的值）：

```bash
curl -s http://127.0.0.1:8080/v1/chat/completions \
  -H 'Content-Type: application/json' -H 'Authorization: Bearer <API_KEY>' \
  -d '{"model":"<MODEL_ID>","messages":[{"role":"user","content":"请将以下文本翻译为简体中文，仅输出译文：\n\nHello world"}],"max_tokens":128}'
echo "Hello world" | python3 scripts/translate.py   # 长文本自动分段、术语表、流式见 --help
```

## 吞吐与并发（推荐设置）

生成上限约 50 tok/s（llama-bench tg64，M4/arm64 实测；预填充约 680 tok/s），
所以请求数上限 ≈ 50 ÷ 单请求输出 token 数。实测（`results/report.md` 同机）：

| 推荐设置 | 适用 | 实测上限（段落级请求，输出 ~45 token） |
|---|---|---|
| 默认 `parallel: 1`（单槽串行） | 个人/单客户端 | ~1 req/s（短句输出 ~12 token 时 ~4 req/s）；并发只排队，聚合速率不变，第 N 个请求延迟 ≈ N×单请求耗时 |
| 单实例多槽 `parallel: 4` 且 `ctx_size: 8192`（每槽 = 总 ctx ÷ 槽数，保住每槽 2048） | 需要真并发时改这个 | ~1.9 req/s（4 并发）~2.3 req/s（8 并发），约单槽 2 倍；代价：单请求延迟变长、内存 1045→1412 MiB |
| 同机多副本（多个 llama-server 实例） | **不推荐** | 实测双实例同机聚合 ≈ 单实例（~0.9 req/s）、延迟翻倍、每副本 +~1 GB 内存——GPU/带宽争抢。副本只用于多机部署 |

客户端超时建议按 `并发数 × 单请求耗时` 放大（如段落级默认设置、8 并发排队时
预留 ≥30 秒），不要用短超时重试把队列打爆。

## 管理

```bash
./scripts/start.sh            # 启动（等 /health 就绪、查端口冲突）
./scripts/stop.sh             # 停止
./scripts/autostart.sh install|uninstall|status   # macOS 登录自启
```

## 配置与实测

- 配置模板 `config/runtime.example.json` → 本机 `config/runtime.json`，
  关键项：`model`/`host`/`port`/`api_key`（空则安装时生成）、
  `parallel`+`ctx_size`（见上表）、`threads`、`n_gpu_layers`、`sleep_idle_seconds`。
- 依赖：macOS 12+/Windows 10+，约 1.2 GB 磁盘，系统 `bash`/`curl`/`git`/`python3`，无需 Docker/PyTorch。
- 完整实测（质量 chrF++ 0.70、内存、能耗、参数扫描）：[`results/report.md`](results/report.md)；
  测试集与评测：`tests/`、性能矩阵：`./scripts/benchmark.sh`。
- 平台：macOS arm64 已实测；Windows 脚本未实测；Linux 未验证。
