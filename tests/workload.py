#!/usr/bin/env python3
"""Fixed translation workload for power measurements. Usage: workload.py PORT [REPS]"""
import json, sys, time, urllib.request

SENTENCES = [
    "The bearing housing must be aligned within 0.02 mm.",
    "请把会议纪要发到我的邮箱。",
    "The physics-informed loss combines the data misfit with the residual of the governing PDE.",
    "Save changes before closing this window?",
    "Tighten the flange bolts to 45 N·m in a diagonal pattern.",
    "由于内存不足，进程被操作系统终止了。",
]

def main():
    port = sys.argv[1]
    reps = int(sys.argv[2]) if len(sys.argv) > 2 else 3
    speeds = []
    for _ in range(reps):
        for s in SENTENCES:
            if s.isascii():
                prompt = "请将以下文本翻译为简体中文，仅输出译文：\n\n" + s
            else:
                prompt = "Translate the following text into English. Output only the translation:\n\n" + s
            body = {"messages": [{"role": "user", "content": prompt}], "max_tokens": 128, "temperature": 0}
            req = urllib.request.Request(f"http://127.0.0.1:{port}/v1/chat/completions",
                                         data=json.dumps(body).encode(),
                                         headers={"Content-Type": "application/json"})
            with urllib.request.urlopen(req, timeout=120) as r:
                d = json.loads(r.read())
            speeds.append(d["timings"]["predicted_per_second"])
    print(f"requests={len(speeds)} first_tg={speeds[0]:.1f} last_tg={speeds[-1]:.1f} median_tg={sorted(speeds)[len(speeds)//2]:.1f}")

if __name__ == "__main__":
    main()
