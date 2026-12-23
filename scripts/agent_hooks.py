#!/usr/bin/env python3
"""Antigravity lifecycle hook handler for automatic codemap & context compression."""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path
from typing import Any

SCRIPTS_DIR = Path(__file__).resolve().parent
if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))

import codemap_indexer  # noqa: E402
import context_compressor  # noqa: E402

ROOT_DIR = SCRIPTS_DIR.parent
HOOK_STATE_PATH = ROOT_DIR / ".agents" / "codemap" / ".hook_state.json"

STEP_THRESHOLD = 45
BYTE_THRESHOLD = 45_000
REMINDER_STEP_INTERVAL = 25


def _read_stdin_json(raw_override: str | None = None) -> dict[str, Any]:
    raw = raw_override if raw_override is not None else sys.stdin.read()
    raw = raw.strip()
    if not raw:
        return {}
    try:
        parsed = json.loads(raw)
        return parsed if isinstance(parsed, dict) else {}
    except Exception:
        return {}


def _load_hook_state() -> dict[str, Any]:
    if not HOOK_STATE_PATH.exists():
        return {}
    try:
        return json.loads(HOOK_STATE_PATH.read_text(encoding="utf-8"))
    except Exception:
        return {}


def _save_hook_state(state: dict[str, Any]) -> None:
    HOOK_STATE_PATH.parent.mkdir(parents=True, exist_ok=True)
    HOOK_STATE_PATH.write_text(json.dumps(state, indent=2), encoding="utf-8")


def handle_session_start(payload: dict[str, Any]) -> dict[str, Any]:
    stats = codemap_indexer.build_index(if_stale=True)
    message = (
        f"[Auto-Codemap & Caveman Active] Indexed {stats.get('file_count', 0)} files / "
        f"{stats.get('symbol_count', 0)} symbols (.agents/codemap/CODEMAP.md & symbols.db). "
        "Query symbols via notecaller-codemap MCP or `python scripts/codemap_indexer.py --query <term>` "
        "before reading files, read only target line ranges, and keep output terse (Caveman rules)."
    )
    return {"injectSteps": [{"systemMessage": {"systemMessage": message}}]}


def handle_pre_invocation(payload: dict[str, Any]) -> dict[str, Any]:
    transcript_raw = str(payload.get("transcriptPath") or "").strip()
    if not transcript_raw:
        return {}
    transcript_path = Path(transcript_raw)
    summary = context_compressor.summarize_transcript(transcript_path)
    if not summary.get("exists"):
        return {}

    steps = int(summary.get("steps", 0))
    size_bytes = int(summary.get("bytes", 0))
    if steps < STEP_THRESHOLD and size_bytes < BYTE_THRESHOLD:
        return {}

    conv_id = str(payload.get("conversationId") or "default")
    state = _load_hook_state()
    last_warned_step = int(state.get(conv_id, 0))
    if last_warned_step > 0 and (steps - last_warned_step) < REMINDER_STEP_INTERVAL:
        return {}

    _, digest_meta = context_compressor.build_session_digest(
        transcript_path=transcript_path,
        write_file=True,
    )
    state[conv_id] = steps
    _save_hook_state(state)

    msg = (
        f"[Auto-Context-Compression] Transcript reached {steps} steps (~{summary.get('tokens_est', 0):,} est tokens). "
        f"Updated `.agents/codemap/session_digest.md` ({digest_meta.get('digest_tokens_est', 0)} est tokens). "
        "Prefer reading the digest + exact symbol slices rather than re-reading old logs, and suggest `/compact` if context gets tight."
    )
    return {"injectSteps": [{"systemMessage": {"systemMessage": msg}}]}


def run_selftest() -> int:
    start_out = handle_session_start({"conversationId": "selftest-conv"})
    assert "injectSteps" in start_out and len(start_out["injectSteps"]) == 1
    assert "systemMessage" in start_out["injectSteps"][0]["systemMessage"]

    small_out = handle_pre_invocation({"conversationId": "selftest-conv"})
    assert small_out == {}, f"Expected empty hook output without transcript, got {small_out}"

    import tempfile

    with tempfile.TemporaryDirectory() as tmp:
        tf = Path(tmp) / "transcript.jsonl"
        rows = [
            json.dumps({"step_index": i, "type": "USER_INPUT", "content": f"Step {i} payload text"})
            for i in range(STEP_THRESHOLD + 2)
        ]
        tf.write_text("\n".join(rows) + "\n", encoding="utf-8")
        # Reset selftest state key first
        st = _load_hook_state()
        st.pop("selftest-large", None)
        _save_hook_state(st)

        warn_out = handle_pre_invocation({"conversationId": "selftest-large", "transcriptPath": str(tf)})
        assert "injectSteps" in warn_out, f"Expected digest injection on large transcript, got {warn_out}"

        second_out = handle_pre_invocation({"conversationId": "selftest-large", "transcriptPath": str(tf)})
        assert second_out == {}, f"Expected cooldown suppression on repeat call, got {second_out}"

        # Clean selftest marker from state file
        st = _load_hook_state()
        st.pop("selftest-large", None)
        _save_hook_state(st)

    print(json.dumps({"selftest": "passed"}, indent=2))
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description="NoteCaller Agent Lifecycle Hook Runner")
    parser.add_argument("event", nargs="?", choices=["session-start", "pre-invocation"])
    parser.add_argument("--selftest", action="store_true", help="Run hook contract self-tests")
    args = parser.parse_args()

    if args.selftest:
        return run_selftest()
    if args.event == "session-start":
        out = handle_session_start(_read_stdin_json())
        sys.stdout.write(json.dumps(out, ensure_ascii=False))
        return 0
    if args.event == "pre-invocation":
        out = handle_pre_invocation(_read_stdin_json())
        sys.stdout.write(json.dumps(out, ensure_ascii=False))
        return 0

    parser.print_help()
    return 1


if __name__ == "__main__":
    sys.exit(main())
