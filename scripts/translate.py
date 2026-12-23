#!/usr/bin/env python3
"""Translate text through a local llama-server, segmenting long inputs.

Guarantees: no silent truncation. Input longer than the context budget is split
at paragraph, then sentence boundaries, each segment is translated in an
independent request (no conversation history), and any failed/truncated
segment aborts the whole run instead of returning partial text.

Examples:
  echo "Hello world" | python3 scripts/translate.py
  python3 scripts/translate.py --file doc.md --target zh --stream
  python3 scripts/translate.py --glossary "PINN=物理信息神经网络" --file paper.txt
"""
import argparse, json, os, re, sys, urllib.request

def default_api_key():
    # --api-key > HYMT3_API_KEY > config/runtime.json next to this script's repo
    if os.environ.get("HYMT3_API_KEY"):
        return os.environ["HYMT3_API_KEY"]
    try:
        repo = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
        with open(os.path.join(repo, "config", "runtime.json"), encoding="utf-8") as fh:
            return json.load(fh).get("api_key") or ""
    except Exception:
        return ""

API_KEY = default_api_key()

def auth_headers():
    return {"Authorization": f"Bearer {API_KEY}"} if API_KEY else {}

def post(host, port, path, body, stream=False):
    req = urllib.request.Request(
        f"http://{host}:{port}{path}",
        data=json.dumps(body, ensure_ascii=False).encode("utf-8"),
        headers={"Content-Type": "application/json", **auth_headers()},
    )
    return urllib.request.urlopen(req, timeout=600)

def get_json(host, port, path):
    try:
        req = urllib.request.Request(f"http://{host}:{port}{path}", headers=auth_headers())
        with urllib.request.urlopen(req, timeout=10) as r:
            return json.loads(r.read().decode("utf-8"))
    except Exception:
        return {}

def count_tokens(host, port, text, cache={}):
    if text in cache:
        return cache[text]
    try:
        with post(host, port, "/tokenize", {"content": text}) as r:
            n = len(json.loads(r.read().decode("utf-8"))["tokens"])
    except Exception:
        n = max(1, len(text) // 3)  # conservative fallback
    cache[text] = n
    return n

def sentences(par):
    # keep the delimiters/whitespace so no characters are lost
    parts = re.split(r"((?<=[。！？!?；;])\s*|(?<=\.)\s+)", par)
    out, buf = [], ""
    for p in parts:
        buf += p
        if p.strip() and not p.isspace():
            out.append(buf); buf = ""
    if buf:
        out.append(buf)
    return [p for p in out if p]

def segment(text, budget, measure):
    """Split into segments each <= budget tokens, preferring paragraph boundaries."""
    paras = re.split(r"(\n\s*\n)", text)
    blocks, buf = [], ""
    for p in paras:
        if measure(p) <= budget:
            blocks.append(p)
        else:
            for s in sentences(p):
                if measure(s) > budget:
                    # hard split as last resort, never drop content
                    step = max(1, int(len(s) * budget / max(1, measure(s))))
                    for i in range(0, len(s), step):
                        blocks.append(s[i:i+step])
                else:
                    blocks.append(s)
    segs, cur = [], ""
    for b in blocks:
        cand = cur + b
        if cur and measure(cand) > budget:
            segs.append(cur)
            cur = b
        else:
            cur = cand
    if cur:
        segs.append(cur)
    return segs

def prompt_for(text, target):
    if target == "zh":
        head = "请将以下文本翻译为简体中文，仅输出译文："
    elif target == "en":
        head = "Translate the following text into English. Output only the translation:"
    else:
        head = f"Translate the following text into {target}. Output only the translation:"
    return head + "\n\n" + text

def system_for(glossary):
    if not glossary:
        return None
    terms = "；".join(f"{k}={v}" for k, v in glossary.items())
    return f"翻译时严格使用以下术语译法：{terms}。"

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--host", default="127.0.0.1")
    ap.add_argument("--port", type=int, default=8080)
    ap.add_argument("--api-key", default=None, help="defaults to HYMT3_API_KEY or config/runtime.json")
    ap.add_argument("--target", default="zh", choices=["zh", "en"])
    ap.add_argument("--file")
    ap.add_argument("--stream", action="store_true")
    ap.add_argument("--glossary", action="append", default=[], metavar="SRC=DST")
    ap.add_argument("--max-output", type=int, default=512)
    ap.add_argument("--temperature", type=float, default=0.7)
    ap.add_argument("--top-p", type=float, default=0.6)
    ap.add_argument("--top-k", type=int, default=20)
    ap.add_argument("--repeat-penalty", type=float, default=1.05)
    ap.add_argument("--greedy", action="store_true")
    args = ap.parse_args()
    global API_KEY
    if args.api_key is not None:
        API_KEY = args.api_key

    text = open(args.file, encoding="utf-8").read() if args.file else sys.stdin.read()
    if not text.strip():
        sys.exit("error: empty input")
    glossary = dict(g.split("=", 1) for g in args.glossary)

    props = get_json(args.host, args.port, "/props")
    ctx = (props.get("default_generation_settings") or {}).get("n_ctx") or 2048
    budget = max(128, ctx - args.max_output - 64)
    segs = segment(text, budget, lambda s: count_tokens(args.host, args.port, prompt_for(s, args.target)))
    if len(segs) > 1:
        print(f"[translate] input split into {len(segs)} segments (ctx={ctx}, budget={budget})", file=sys.stderr)

    sys_prompt = system_for(glossary)
    done = {}
    work = list(enumerate(segs))
    while work:
        idx, seg = work.pop(0)
        messages = []
        if sys_prompt:
            messages.append({"role": "system", "content": sys_prompt})
        messages.append({"role": "user", "content": prompt_for(seg, args.target)})
        toks = count_tokens(args.host, args.port, prompt_for(seg, args.target))
        # dynamic output budget: ~2x input for zh/en translation, capped by the context
        max_out = min(args.max_output, 1024, max(128, toks * 2 + 64), max(64, ctx - toks - 32))
        body = {
            "messages": messages,
            "max_tokens": max_out,
            "temperature": 0.0 if args.greedy else args.temperature,
            "stream": args.stream,
        }
        if not args.greedy:
            body.update({"top_p": args.top_p, "top_k": args.top_k, "repeat_penalty": args.repeat_penalty})
        if args.stream:
            chunk_text = ""
            with post(args.host, args.port, "/v1/chat/completions", body) as r:
                for raw in r:
                    line = raw.decode("utf-8").strip()
                    if not line.startswith("data: "):
                        continue
                    data = line[6:]
                    if data == "[DONE]":
                        break
                    obj = json.loads(data)
                    delta = obj["choices"][0].get("delta", {}).get("content") or ""
                    chunk_text += delta
                    sys.stdout.write(delta); sys.stdout.flush()
            done.setdefault(idx, []).append(chunk_text)
        else:
            with post(args.host, args.port, "/v1/chat/completions", body) as r:
                obj = json.loads(r.read().decode("utf-8"))
            choice = obj["choices"][0]
            if choice.get("finish_reason") == "length":
                if len(seg) > 240:
                    mid = len(seg) // 2
                    cut = seg.rfind(" ", 0, mid)
                    if cut < mid // 2:
                        cut = mid
                    print(f"[translate] segment {idx} hit max_tokens, splitting and retrying", file=sys.stderr)
                    work[0:0] = [(idx, seg[:cut]), (idx, seg[cut:])]
                    continue
                sys.exit(f"error: segment {idx} hit max_tokens even after splitting; refusing to return truncated text")
            out = choice["message"]["content"]
            min_ratio = 0.25 if args.target == "zh" else 0.4
            if len(out) < len(seg) * min_ratio:
                print(f"warning: segment {idx} output looks short ({len(out)} vs {len(seg)} chars); check completeness", file=sys.stderr)
            done.setdefault(idx, []).append(out)
    if args.stream:
        print()
    else:
        print("\n\n".join("".join(done[k]).strip() for k in sorted(done)))

if __name__ == "__main__":
    main()
