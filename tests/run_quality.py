#!/usr/bin/env python3
"""Run the fixed translation test set against a local llama-server and score it.

Usage:
  python3 tests/run_quality.py --tag f16_sampling [--temperature 0.7] [--greedy]

Only the Python standard library is required. chrF++ here is a local
implementation (char n-grams 1-6 + word n-grams 1-2, beta=2), suitable for
comparing configurations against each other.
"""
import argparse, json, math, os, sys, time, urllib.request, urllib.error

BASE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

def load_jsonl(name):
    out = []
    with open(os.path.join(BASE, "tests", name), encoding="utf-8") as fh:
        for line in fh:
            line = line.strip()
            if line:
                out.append(json.loads(line))
    return out

def ngrams(tokens, n):
    return [tuple(tokens[i:i+n]) for i in range(len(tokens) - n + 1)]

def f_score(hyp, ref, n, beta=2):
    h = ngrams(hyp, n); r = ngrams(ref, n)
    if not h or not r:
        return 0.0
    hs = {}
    for g in h: hs[g] = hs.get(g, 0) + 1
    rs = {}
    for g in r: rs[g] = rs.get(g, 0) + 1
    match = sum(min(c, rs.get(g, 0)) for g, c in hs.items())
    if match == 0:
        return 0.0
    p = match / len(h); rec = match / len(r)
    b2 = beta * beta
    return (1 + b2) * p * rec / (b2 * p + rec)

CJK = lambda ch: ("\u4e00" <= ch <= "\u9fff") or ("\u3400" <= ch <= "\u4dbf")

def words(text):
    """CJK-aware tokenizer: each CJK character is a token, Latin/digit runs stay whole."""
    out = []
    for tok in text.split():
        buf = ""
        for ch in tok:
            if CJK(ch):
                if buf: out.append(buf); buf = ""
                out.append(ch)
            else:
                buf += ch
        if buf: out.append(buf)
    return out

def chrf(hyp, ref):
    hc = list(hyp.replace(" ", "")); rc = list(ref.replace(" ", ""))
    n_max = max(1, min(6, len(rc)))
    return sum(f_score(hc, rc, n) for n in range(1, n_max + 1)) / n_max

def chrfpp(hyp, ref):
    char = chrf(hyp, ref)
    rw = words(ref)
    n_max = max(1, min(2, len(rw)))
    word = sum(f_score(words(hyp), rw, n) for n in range(1, n_max + 1)) / n_max
    return (char + word) / 2

def repeated(text, n=8, times=3):
    toks = text.split()
    if len(toks) < n * times:
        return False
    seen = {}
    for g in ngrams(toks, n):
        seen[g] = seen.get(g, 0) + 1
        if seen[g] >= times:
            return True
    return False

def prompt_for(case):
    src = case["source"]
    if case["target_lang"] == "zh":
        return "请将以下文本翻译为简体中文，仅输出译文：\n\n" + src
    return "Translate the following text into English. Output only the translation:\n\n" + src

def budget_for(case):
    n = len(case["source"])
    if case["target_lang"] == "zh":
        return max(96, min(1024, int(n * 1.2) + 32))
    return max(96, min(1024, int(n * 3.0) + 32))

def default_api_key():
    if os.environ.get("HYMT3_API_KEY"):
        return os.environ["HYMT3_API_KEY"]
    try:
        with open(os.path.join(BASE, "config", "runtime.json"), encoding="utf-8") as fh:
            return json.load(fh).get("api_key") or ""
    except Exception:
        return ""

def call(host, port, case, temperature, top_p, top_k, repeat_penalty, timeout=120, api_key=""):
    body = {
        "model": "local",
        "messages": [{"role": "user", "content": prompt_for(case)}],
        "temperature": temperature,
        "max_tokens": budget_for(case),
        "stream": False,
    }
    if temperature > 0:
        body.update({"top_p": top_p, "top_k": top_k, "repeat_penalty": repeat_penalty})
    headers = {"Content-Type": "application/json"}
    if api_key:
        headers["Authorization"] = f"Bearer {api_key}"
    req = urllib.request.Request(
        f"http://{host}:{port}/v1/chat/completions",
        data=json.dumps(body, ensure_ascii=False).encode("utf-8"),
        headers=headers,
    )
    t0 = time.time()
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        data = json.loads(resp.read().decode("utf-8"))
    dt = time.time() - t0
    choice = data["choices"][0]
    return choice["message"]["content"], choice.get("finish_reason"), data.get("usage", {}), dt

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--tag", required=True)
    ap.add_argument("--host", default="127.0.0.1")
    ap.add_argument("--port", type=int, default=8080)
    ap.add_argument("--api-key", default=None, help="defaults to HYMT3_API_KEY or config/runtime.json")
    ap.add_argument("--temperature", type=float, default=0.7)
    ap.add_argument("--top-p", type=float, default=0.6)
    ap.add_argument("--top-k", type=int, default=20)
    ap.add_argument("--repeat-penalty", type=float, default=1.05)
    ap.add_argument("--greedy", action="store_true")
    ap.add_argument("--limit", type=int, default=0)
    args = ap.parse_args()

    temperature = 0.0 if args.greedy else args.temperature
    cases = load_jsonl("translation_cases.jsonl")
    refs = {r["id"]: r["reference"] for r in load_jsonl("reference_translations.jsonl")}
    if args.limit:
        cases = cases[:args.limit]

    out_path = os.path.join(BASE, "results", f"quality_{args.tag}.jsonl")
    rows = []
    scores = []
    char_scores = []
    issues = 0
    total_time = 0.0
    with open(out_path, "w", encoding="utf-8") as fh:
        for i, case in enumerate(cases, 1):
            try:
                hyp, finish, usage, dt = call(args.host, args.port, case,
                                              temperature, args.top_p, args.top_k, args.repeat_penalty,
                                              api_key=args.api_key if args.api_key is not None else default_api_key())
            except Exception as e:
                hyp, finish, usage, dt = "", f"error: {e}", {}, 0.0
            ref = refs[case["id"]]
            score = chrfpp(hyp, ref)
            char_score = chrf(hyp, ref)
            scores.append(score)
            char_scores.append(char_score)
            total_time += dt
            flags = []
            if not hyp.strip(): flags.append("empty")
            if "\ufffd" in hyp: flags.append("unicode_replacement")
            if repeated(hyp): flags.append("repetition")
            if finish == "length": flags.append("truncated")
            ratio = len(hyp) / max(1, len(ref))
            if ratio < 0.35: flags.append("too_short")
            if ratio > 3.0: flags.append("too_long")
            if flags: issues += 1
            row = {"id": case["id"], "category": case["category"], "source_lang": case["source_lang"],
                   "target_lang": case["target_lang"], "source": case["source"], "reference": ref,
                   "hypothesis": hyp, "chrfpp": round(score, 2), "chrf": round(char_score, 2), "finish_reason": finish,
                   "flags": flags, "seconds": round(dt, 3),
                   "prompt_tokens": usage.get("prompt_tokens"), "completion_tokens": usage.get("completion_tokens")}
            rows.append(row)
            fh.write(json.dumps(row, ensure_ascii=False) + "\n")
            print(f"[{i:3d}/{len(cases)}] {case['id']} {case['category']:12s} chrf++={score:6.2f} {','.join(flags)}", flush=True)

    avg = sum(scores) / len(scores) if scores else 0.0
    by_cat = {}
    for r in rows:
        by_cat.setdefault(r["category"], []).append(r["chrfpp"])
    summary = {
        "tag": args.tag, "n": len(rows), "chrfpp_avg": round(avg, 2),
        "chrf_avg": round(sum(char_scores) / len(char_scores), 2) if char_scores else 0.0,
        "issues": issues, "seconds_total": round(total_time, 1),
        "by_category": {k: round(sum(v)/len(v), 2) for k, v in by_cat.items()},
        "sampling": "greedy" if temperature == 0 else
                    f"T={args.temperature} top_p={args.top_p} top_k={args.top_k} rp={args.repeat_penalty}",
    }
    print(json.dumps(summary, ensure_ascii=False))
    with open(os.path.join(BASE, "results", f"quality_{args.tag}_summary.json"), "w", encoding="utf-8") as fh:
        json.dump(summary, fh, ensure_ascii=False, indent=2)

if __name__ == "__main__":
    main()
