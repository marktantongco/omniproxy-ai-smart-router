#!/usr/bin/env python3
"""Smoke test: llm-wiki-agent's call_llm() -> litellm -> oc-proxy gateway."""
import os
import sys

os.environ.setdefault("OPENAI_API_BASE", "https://web--oc-proxy--kn9sfsrmdk4x.code.run/v1")
sys.path.insert(0, "/home/z/my-project/llm-wiki-agent")
from tools._utils import call_llm  # noqa: E402

for label, env, default in [
    ("MAIN", "LLM_MODEL", "openai/deepseek-v4.1-flash-free"),
    ("FAST", "LLM_MODEL_FAST", "openai/mimo-v2.6-flash-free"),
]:
    out = call_llm("Reply with exactly one word: the name of the ocean you are thinking of.",
                   model_env=env, default_model=default, max_tokens=32)
    print(f"{label} [{os.getenv(env, default)}] -> {out.strip()[:80]!r}")

print("SMOKE PASS")
