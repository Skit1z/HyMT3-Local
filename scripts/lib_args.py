#!/usr/bin/env python3
"""Print the llama-server arguments derived from config/runtime.json.

Usage: lib_args.py CONFIG MODEL
"""
import json
import sys

cfg = json.load(open(sys.argv[1], encoding="utf-8"))
args = ["-m", sys.argv[2],
        "--host", str(cfg["host"]), "--port", str(cfg["port"]),
        "-ngl", str(cfg["n_gpu_layers"]), "-c", str(cfg["ctx_size"]),
        "-b", str(cfg["batch_size"]), "-ub", str(cfg["ubatch_size"]),
        "-np", str(cfg["parallel"]), "-t", str(cfg["threads"]),
        "-fa", str(cfg["flash_attn"]),
        "-ctk", str(cfg["cache_type_k"]), "-ctv", str(cfg["cache_type_v"]),
        "--cache-ram", str(cfg["cache_ram_mb"]),
        "--sleep-idle-seconds", str(cfg["sleep_idle_seconds"]),
        "--load-mode", "mmap" if cfg.get("mmap", True) else "none"]
if cfg.get("mlock"):
    args.append("--mlock")
if cfg.get("api_key"):
    args += ["--api-key", cfg["api_key"]]
args += cfg.get("extra_args", [])
print("\n".join(args))
