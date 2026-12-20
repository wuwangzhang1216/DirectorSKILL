"""Validate Codex counters and read one cumulative result per ephemeral turn."""

import json


def usage(data):
    """Keep only measured, representable counts. Cache and reasoning are subsets."""
    required = ("input_tokens", "cached_input_tokens", "output_tokens")
    if not isinstance(data, dict) or not all(k in data for k in required):
        raise ValueError("缺少用量统计")
    result = {}
    for key in (*required, "reasoning_output_tokens", "cache_write_input_tokens"):
        if key in data:
            n = data[key]
            if type(n) is not int or not 0 <= n <= 2**63 - 1:
                raise ValueError("用量统计无效")
            result[key] = n
    if (
        result["cached_input_tokens"] > result["input_tokens"]
        or result.get("cache_write_input_tokens", 0) > result["input_tokens"]
        or result.get("reasoning_output_tokens", 0) > result["output_tokens"]
        or result["input_tokens"] + result["output_tokens"] >= 2**63
    ):
        raise ValueError("用量统计不一致")
    return result


def counters(lines):
    result = None
    for line in lines:
        try:
            event = json.loads(line)
            if isinstance(event, dict) and event.get("type") == "turn.completed":
                result = usage(event.get("usage"))
        except (ValueError, TypeError):
            continue
    return result
