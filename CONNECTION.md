# 连接信息（占位示例 —— 安装后由脚本生成本机实际值）

> 本文件提交到仓库的版本是占位示例（下面的地址、模型名、Key 都是假的）。
> 运行 `./install.sh` 后，脚本会根据 `config/runtime.json` 与正在运行的
> 服务（`GET /v1/models`）把它覆盖为你这台机器的真实值：
> Base URL、模型名称（model 字段要填的值）、API Key，以及已填好真实值
> 的可复制调用示例。随时可运行 `python3 scripts/write_connection_doc.py`
> 按当前配置与服务状态刷新。
>
> 生成后的文件包含本机 API Key，请勿提交到 Git —— 安装脚本已对其
> 设置 `git update-index --skip-worktree`，且 Key 本身只存放在被
> gitignore 的 `config/runtime.json` 里。

| 项目 | 占位示例值 |
|---|---|
| Base URL | `http://127.0.0.1:8080` |
| Chat 接口 | `http://127.0.0.1:8080/v1/chat/completions` |
| 模型列表接口 | `http://127.0.0.1:8080/v1/models` |
| 健康检查 | `http://127.0.0.1:8080/health` |
| 模型名称（model 字段） | 运行服务后 `GET /v1/models` 返回的 `id`（通常为模型文件绝对路径） |
| API Key | 安装时随机生成，见本机 `config/runtime.json` |

吞吐上限（Apple M4 实测）：生成约 50 tok/s，req/s 上限 ≈ 50 ÷ 单请求
输出 token 数。默认单槽 `parallel: 1` 段落级约 1 req/s、并发只排队；
要真并发改单实例多槽 `parallel: 4` + `ctx_size: 8192`（每槽 = 总 ctx ÷ 槽数），
约 2 req/s；同机多副本不推荐（实测无提升）。详见 [README.md](README.md#吞吐与并发推荐设置)。

还没安装？在仓库根目录运行 `./install.sh`，完成后回到本文件看真实值。

最小调用示例（把 `<API_KEY>` 与 `<MODEL_ID>` 换成本机生成后的值，
或直接抄安装后脚本写入本文件的完整版本）：

```bash
curl -s http://127.0.0.1:8080/v1/chat/completions \
  -H 'Content-Type: application/json' \
  -H 'Authorization: Bearer <API_KEY>' \
  -d '{"model":"<MODEL_ID>","messages":[{"role":"user","content":"请将以下文本翻译为简体中文，仅输出译文：\n\nHello world"}],"max_tokens":128}'
```

服务管理命令见 [README.md](README.md)。
