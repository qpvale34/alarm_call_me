#!/usr/bin/env python3
"""Context compressor and rolling session digest generator for NoteCaller.

Builds `.agents/codemap/session_digest.md` from git state, codemap telemetry,
and optional Antigravity transcript JSONL logs without external dependencies.
"""

from __future__ import annotations

import argparse
import json
import subprocess
import sys
import tempfile
import time
from pathlib import Path
from typing import Any

SCRIPTS_DIR = Path(__file__).resolve().parent
if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))

import caveman_compress  # noqa: E402
import codemap_indexer  # noqa: E402

ROOT_DIR = SCRIPTS_DIR.parent
DIGEST_PATH = ROOT_DIR / ".agents" / "codemap" / "session_digest.md"


def _run_git(args: list[str]) -> str:
    try:
        proc = subprocess.run(
            ["git", *args],
            cwd=str(ROOT_DIR),
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
            timeout=5,
            check=False,
        )
        return proc.stdout.strip()
    except Exception:
        return ""


def summarize_transcript(transcript_path: Path, max_recent_inputs: int = 4) -> dict[str, Any]:
    if not transcript_path.exists():
        return {"exists": False, "steps": 0, "bytes": 0, "tokens_est": 0, "recent_user_inputs": []}

    raw = transcript_path.read_text(encoding="utf-8", errors="replace")
    lines = [ln for ln in raw.splitlines() if ln.strip()]
    user_inputs: list[str] = []
    tool_counts: dict[str, int] = {}

    for ln in lines:
        try:
            obj = json.loads(ln)
        except Exception:
            continue
        step_type = str(obj.get("type", ""))
        if step_type == "USER_INPUT":
            content = str(obj.get("content", "")).strip()
            if content:
                compressed, _ = caveman_compress.compress_text(content, mode="full")
                one_line = " ".join(compressed.split())
                if len(one_line) > 160:
                    one_line = one_line[:157] + "..."
                user_inputs.append(one_line)
        for tc in obj.get("tool_calls") or []:
            tname = str(tc.get("name", "unknown"))
            tool_counts[tname] = tool_counts.get(tname, 0) + 1

    size_bytes = len(raw.encode("utf-8"))
    return {
        "exists": True,
        "steps": len(lines),
        "bytes": size_bytes,
        "tokens_est": caveman_compress.estimate_tokens(raw),
        "recent_user_inputs": user_inputs[-max_recent_inputs:],
        "top_tools": sorted(tool_counts.items(), key=lambda x: x[1], reverse=True)[:5],
    }


def build_session_digest(
    transcript_path: Path | None = None,
    write_file: bool = True,
) -> tuple[str, dict[str, Any]]:
    DIGEST_PATH.parent.mkdir(parents=True, exist_ok=True)
    codemap_stats = codemap_indexer.build_index(if_stale=True)

    branch = _run_git(["rev-parse", "--abbrev-ref", "HEAD"]) or "unknown"
    head_sha = _run_git(["rev-parse", "--short", "HEAD"]) or "unknown"
    status_lines = [ln for ln in _run_git(["status", "--short"]).splitlines() if ln.strip()]
    recent_commits = [
        ln for ln in _run_git(["log", "-n", "5", "--oneline"]).splitlines() if ln.strip()
    ]

    transcript_info = (
        summarize_transcript(transcript_path) if transcript_path else {"exists": False, "steps": 0}
    )

    lines: list[str] = [
        "# NoteCaller Rolling Session Digest",
        f"- Updated: `{time.strftime('%Y-%m-%dT%H:%M:%S')}` | Branch: `{branch}` @ `{head_sha}`",
        (
            f"- Codemap: `{codemap_stats.get('file_count', 0)}` files, "
            f"`{codemap_stats.get('symbol_count', 0)}` symbols "
            f"(~`{codemap_stats.get('codemap_tokens_est', 0)}` tokens vs "
            f"~`{codemap_stats.get('raw_source_tokens_est', 0):,}` raw)"
        ),
        "",
        "## Dirty Working Tree",
    ]
    if status_lines:
        lines.extend(f"- `{ln}`" for ln in status_lines[:30])
        if len(status_lines) > 30:
            lines.append(f"- ... +{len(status_lines) - 30} more")
    else:
        lines.append("- clean")

    if recent_commits:
        lines.append("")
        lines.append("## Recent Commits")
        lines.extend(f"- `{c}`" for c in recent_commits)

    if transcript_info.get("exists"):
        lines.append("")
        lines.append(
            f"## Transcript Snapshot ({transcript_info['steps']} steps, "
            f"~{transcript_info['tokens_est']:,} est tokens)"
        )
        for req in transcript_info.get("recent_user_inputs", []):
            lines.append(f"- User: {req}")
        top_tools = transcript_info.get("top_tools", [])
        if top_tools:
            tool_summary = ", ".join(f"`{k}`x{v}" for k, v in top_tools)
            lines.append(f"- Tools: {tool_summary}")

    digest = "\n".join(lines) + "\n"
    if write_file:
        DIGEST_PATH.write_text(digest, encoding="utf-8")

    return digest, {
        "digest_path": str(DIGEST_PATH),
        "digest_tokens_est": caveman_compress.estimate_tokens(digest),
        "dirty_files": len(status_lines),
        "transcript": transcript_info,
    }


def run_selftest() -> int:
    with tempfile.TemporaryDirectory() as tmp:
        tf = Path(tmp) / "transcript.jsonl"
        sample_rows = [
            json.dumps({"step_index": 0, "type": "USER_INPUT", "content": "Please note that in order to fix widget interactivity, inspect HomeNoteWidgetProvider."}),
            json.dumps({"step_index": 1, "type": "PLANNER_RESPONSE", "tool_calls": [{"name": "read_file"}]}),
        ]
        tf.write_text("\n".join(sample_rows) + "\n", encoding="utf-8")
        info = summarize_transcript(tf)
        assert info["exists"] and info["steps"] == 2, f"unexpected transcript info: {info}"
        assert len(info["recent_user_inputs"]) == 1, "missing user input extraction"
    digest, meta = build_session_digest(write_file=True)
    assert "# NoteCaller Rolling Session Digest" in digest
    assert DIGEST_PATH.exists()
    print(json.dumps({"selftest": "passed", "meta": meta}, indent=2, ensure_ascii=False))
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description="NoteCaller Context Compressor & Digest Builder")
    parser.add_argument("--digest", action="store_true", help="Generate .agents/codemap/session_digest.md")
    parser.add_argument("--transcript", type=str, help="Summarize a transcript.jsonl file")
    parser.add_argument("--selftest", action="store_true", help="Run built-in self-test")
    args = parser.parse_args()

    if args.selftest:
        return run_selftest()
    if args.transcript:
        tpath = Path(args.transcript)
        if args.digest:
            digest, _ = build_session_digest(transcript_path=tpath, write_file=True)
            sys.stdout.write(digest)
        else:
            print(json.dumps(summarize_transcript(tpath), indent=2, ensure_ascii=False))
        return 0
    if args.digest:
        digest, _ = build_session_digest(write_file=True)
        sys.stdout.write(digest)
        return 0

    parser.print_help()
    return 1


if __name__ == "__main__":
    sys.exit(main())
