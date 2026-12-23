#!/usr/bin/env python3
"""Generate CONNECTION.md from the live server + config/runtime.json.

This is the single source of truth for the per-machine connection info:
it reads host/port/api_key from config/runtime.json, asks the running
server for its real model id via GET /v1/models, and rewrites
CONNECTION.md with copy-paste-ready call examples using those values.
Re-run it any time the config or server changes (install.sh does so
automatically after starting the service):

    python3 scripts/write_connection_doc.py

If the server is not reachable, the document is still written from the
config file, with the model id marked as config-derived.
"""
import argparse
import datetime
import json
import os
import sys
import urllib.request

BASE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def fetch_model_id(host, port, api_key):
    """Return (model_id, source) where source is 'live' or 'config'."""
    req = urllib.request.Request(f"http://{host}:{port}/v1/models")
    if api_key:
        req.add_header("Authorization", f"Bearer {api_key}")
    try:
        with urllib.request.urlopen(req, timeout=10) as r:
            data = json.loads(r.read().decode("utf-8"))
        model_id = data["data"][0]["id"]
        return model_id, "live (/v1/models)"
    except Exception as e:
        return None, f"config (server unreachable: {e})"


TEMPLATE = """# 连接信息（本机实时生成，请勿提交到 Git）

> 本文件由 `scripts/write_connection_doc.py` 根据 `config/runtime.json`
> 与运行中服务器的 `GET /v1/models` 实时生成；每次运行 `./install.sh`
> 或 `python3 scripts/write_connection_doc.py` 都会覆盖更新。
> 其中包含本机 API Key，不要提交到 Git（安装脚本已对本文件设置
> `git update-index --skip-worktree`）。

- 生成时间：__GENERATED_AT__
- 模型 ID 来源：__MODEL_SOURCE__

| 项目 | 值 |
|---|---|
| Base URL | `__BASE_URL__` |
| Chat 接口 | `__BASE_URL__/v1/chat/completions` |
| 模型列表接口 | `__BASE_URL__/v1/models` |
| 健康检查 | `__BASE_URL__/health` |
| 模型名称（model 字段，就用这个值） | `__MODEL_ID__` |
| API Key | `__API_KEY_DISPLAY__` |

除 `/health` 外，所有接口都必须带请求头
`Authorization: Bearer <API Key>`，未带或 Key 错误返回 401。
模型在 `model` 字段里填上表中的值（本机实际值，通常是模型文件的
绝对路径）；也可以填任意字符串，llama.cpp 只使用本机加载的那一个模型。

## curl 调用

```bash
# 列出模型（确认模型名称）
curl -s __BASE_URL__/v1/models \\
  -H 'Authorization: Bearer __API_KEY__'

# 非流式翻译
curl -s __BASE_URL__/v1/chat/completions \\
  -H 'Content-Type: application/json' \\
  -H 'Authorization: Bearer __API_KEY__' \\
  -d '{"model":"__MODEL_ID__","messages":[{"role":"user","content":"请将以下文本翻译为简体中文，仅输出译文：\\n\\nThe bearing housing must be aligned."}],"max_tokens":128}'

# 流式
curl -N -s __BASE_URL__/v1/chat/completions \\
  -H 'Content-Type: application/json' \\
  -H 'Authorization: Bearer __API_KEY__' \\
  -d '{"model":"__MODEL_ID__","messages":[{"role":"user","content":"Translate to English: 服务器已就绪。"}],"stream":true}'
```

## Python 调用

```python
import json, urllib.request

BASE = "__BASE_URL__"
API_KEY = "__API_KEY__"
MODEL = "__MODEL_ID__"

def chat(messages, stream=False, max_tokens=512):
    body = {"model": MODEL, "messages": messages,
            "max_tokens": max_tokens, "stream": stream}
    req = urllib.request.Request(
        f"{BASE}/v1/chat/completions",
        data=json.dumps(body, ensure_ascii=False).encode("utf-8"),
        headers={"Content-Type": "application/json",
                 "Authorization": f"Bearer {API_KEY}"})
    with urllib.request.urlopen(req, timeout=600) as r:
        return json.loads(r.read().decode("utf-8"))

resp = chat([{"role": "user",
              "content": "请将以下文本翻译为简体中文，仅输出译文：\\n\\nHello world"}])
print(resp["choices"][0]["message"]["content"])
```

有 `openai` 包时也可以用官方 SDK（`base_url` 带 `/v1`，没有 `/chat/completions`）：

```python
from openai import OpenAI

client = OpenAI(base_url="__BASE_URL__/v1", api_key="__API_KEY__")
resp = client.chat.completions.create(
    model="__MODEL_ID__",
    messages=[{"role": "user", "content": "Translate to English: 服务器已就绪。"}],
)
print(resp.choices[0].message.content)
```

## 命令行翻译客户端

```bash
echo "Hello world" | python3 scripts/translate.py
python3 scripts/translate.py --file doc.md --stream
python3 scripts/translate.py --glossary "PINN=物理信息神经网络" --file paper.txt
```

`translate.py` 会自动从 `config/runtime.json`（或环境变量
`HYMT3_API_KEY`）读取 API Key。

## 服务管理

```bash
./scripts/start.sh              # 启动（已在运行则直接退出）
./scripts/stop.sh               # 停止
./scripts/autostart.sh status   # macOS 登录自启状态（仅 macOS）
./scripts/autostart.sh install  # 重新启用登录自启
./scripts/autostart.sh uninstall
python3 scripts/write_connection_doc.py   # 配置/模型变化后刷新本文件
```
"""


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--config", default=os.path.join(BASE, "config", "runtime.json"))
    ap.add_argument("--out", default=os.path.join(BASE, "CONNECTION.md"))
    args = ap.parse_args()

    if not os.path.isfile(args.config):
        sys.exit(f"error: config not found: {args.config} (run ./install.sh first)")
    cfg = json.load(open(args.config, encoding="utf-8"))
    host, port = cfg.get("host", "127.0.0.1"), int(cfg.get("port", 8080))
    api_key = cfg.get("api_key") or ""
    base_url = f"http://{host}:{port}"

    model_id, source = fetch_model_id(host, port, api_key)
    if not model_id:
        model_rel = cfg.get("model", "")
        model_id = model_rel if os.path.isabs(model_rel) else os.path.join(BASE, model_rel)

    doc = (TEMPLATE
           .replace("__GENERATED_AT__", datetime.datetime.now().astimezone().isoformat(timespec="seconds"))
           .replace("__MODEL_SOURCE__", source)
           .replace("__BASE_URL__", base_url)
           .replace("__MODEL_ID__", model_id)
           .replace("__API_KEY_DISPLAY__", api_key or "（未设置，无需鉴权）")
           .replace("__API_KEY__", api_key or "local"))
    with open(args.out, "w", encoding="utf-8") as fh:
        fh.write(doc)

    print(f"connection doc updated: {args.out}")
    print(f"  base_url : {base_url}")
    print(f"  model    : {model_id}  [{source}]")
    print(f"  api_key  : {'(from config/runtime.json)' if api_key else '(none configured)'}")


if __name__ == "__main__":
    main()
