#!/usr/bin/env python3
"""Caveman-style lossless-technical text & markdown compressor for NoteCaller.

Strips conversational filler, articles/hedges, and redundant whitespace while
preserving 100% of code fences, inline code spans, file paths, markdown links,
line references, YAML frontmatter, and technical identifiers.
"""

from __future__ import annotations

import argparse
import json
import re
import sys
from pathlib import Path

PROTECTED_RE = re.compile(
    r"(```[\s\S]*?```|`[^`\n]+`|\[[^\]]+\]\([^)]+\)|(?:https?|notecaller|file)://[^\s)]+)"
)

EN_FILLER_RE = re.compile(
    r"\b(?:in order to|it is important to note that|please note that|"
    r"as mentioned earlier|for the sake of|in addition to this|"
    r"keep in mind that|make sure that|basically|essentially|actually|"
    r"simply put|just wanted to let you know|certainly|absolutely|"
    r"of course)\b\s*,?\s*",
    re.IGNORECASE,
)

TR_FILLER_RE = re.compile(
    r"\b(?:bu bağlamda|öncelikle belirtmek gerekir ki|dikkat edilmesi gereken nokta|"
    r"gördüğünüz üzere|bildiğiniz gibi|şunu da belirtmek isterim ki|"
    r"açıkçası|kısacası özetlemek gerekirse|elbette)\b\s*,?\s*",
    re.IGNORECASE,
)

ULTRA_ARTICLE_RE = re.compile(r"\b(?:the|a|an|very|quite|really|rather|somewhat)\b\s+", re.IGNORECASE)
ULTRA_PHRASE_MAP: list[tuple[re.Pattern[str], str]] = [
    (re.compile(r"\bwith respect to\b", re.IGNORECASE), "re:"),
    (re.compile(r"\bfor example\b", re.IGNORECASE), "e.g."),
    (re.compile(r"\bsuch as\b", re.IGNORECASE), "e.g."),
    (re.compile(r"\binstead of\b", re.IGNORECASE), "vs"),
    (re.compile(r"\bshould be\b", re.IGNORECASE), "must be"),
    (re.compile(r"\bwe need to\b", re.IGNORECASE), "must"),
    (re.compile(r"\byou should\b", re.IGNORECASE), "must"),
    (re.compile(r"\bbecause of\b", re.IGNORECASE), "due to"),
]


def estimate_tokens(text: str) -> int:
    return max(1, (len(text.encode("utf-8")) + 3) // 4) if text else 0


def _compress_prose_segment(segment: str, mode: str) -> str:
    if not segment.strip():
        return segment

    lines = segment.splitlines()
    out_lines: list[str] = []
    for raw_line in lines:
        line = EN_FILLER_RE.sub("", raw_line)
        line = TR_FILLER_RE.sub("", line)

        if mode in ("full", "ultra"):
            for pat, repl in ULTRA_PHRASE_MAP:
                line = pat.sub(repl, line)
            line = re.sub(r"\bplease\s+", "", line, flags=re.IGNORECASE)

        if mode == "ultra":
            # Keep markdown heading / list prefixes intact while trimming English articles.
            prefix_match = re.match(r"^(\s*(?:#{1,6}\s+|[-*+]\s+|\d+\.\s+|>+\s+)?)(.*)$", line)
            if prefix_match:
                prefix, body = prefix_match.group(1), prefix_match.group(2)
                body = ULTRA_ARTICLE_RE.sub("", body)
                line = f"{prefix}{body}"

        # Collapse multiple inline spaces (preserving leading indentation).
        indent_m = re.match(r"^(\s*)(.*)$", line)
        if indent_m:
            indent, body = indent_m.group(1), indent_m.group(2)
            body = re.sub(r"[ \t]{2,}", " ", body).strip()
            line = f"{indent}{body}" if body else ""

        if line == "" and out_lines and out_lines[-1] == "":
            continue
        out_lines.append(line)

    result = "\n".join(out_lines)
    if segment.endswith("\n") and not result.endswith("\n"):
        result += "\n"
    return result


def compress_text(text: str, mode: str = "full") -> tuple[str, dict[str, int | float]]:
    if mode not in ("lite", "full", "ultra"):
        raise ValueError(f"Unsupported mode: {mode}")

    frontmatter = ""
    body = text
    if text.startswith("---\n") or text.startswith("---\r\n"):
        fm_match = re.match(r"^---\r?\n[\s\S]*?\r?\n---\r?\n", text)
        if fm_match:
            frontmatter = fm_match.group(0)
            body = text[len(frontmatter) :]

    parts: list[str] = []
    last = 0
    for m in PROTECTED_RE.finditer(body):
        if m.start() > last:
            parts.append(_compress_prose_segment(body[last : m.start()], mode))
        parts.append(m.group(0))
        last = m.end()
    if last < len(body):
        parts.append(_compress_prose_segment(body[last:], mode))

    compressed = frontmatter + "".join(parts)
    compressed = re.sub(r"\n{3,}", "\n\n", compressed).strip() + ("\n" if text.endswith("\n") else "")

    before_tok = estimate_tokens(text)
    after_tok = estimate_tokens(compressed)
    saved_pct = round(((before_tok - after_tok) / before_tok) * 100.0, 2) if before_tok > 0 else 0.0
    stats: dict[str, int | float] = {
        "before_tokens_est": before_tok,
        "after_tokens_est": after_tok,
        "saved_tokens_est": max(0, before_tok - after_tok),
        "saved_percent": saved_pct,
    }
    return compressed, stats


def run_selftest() -> int:
    sample = (
        "Please note that in order to update `[HomeNoteWidgetProvider.kt](file:///c:/x/HomeNoteWidgetProvider.kt#L17-L40)`, "
        "we need to keep the `targetSdk 34` configuration unchanged.\n\n"
        "```dart\nfinal x = 'the a an should not change inside code';\n```\n"
        "Bu bağlamda, elbette tüm testler çalıştırılmalıdır.\n"
    )
    compressed, stats = compress_text(sample, mode="ultra")
    assert "`targetSdk 34`" in compressed, "inline code lost"
    assert "[HomeNoteWidgetProvider.kt](file:///c:/x/HomeNoteWidgetProvider.kt#L17-L40)" in compressed, "link lost"
    assert "final x = 'the a an should not change inside code';" in compressed, "code fence modified"
    assert stats["after_tokens_est"] < stats["before_tokens_est"], "expected token reduction"
    print(json.dumps({"selftest": "passed", "stats": stats}, indent=2))
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description="Caveman Text/Markdown Compressor")
    parser.add_argument("--input", type=str, help="Input file path (reads stdin if omitted)")
    parser.add_argument("--output", type=str, help="Output file path")
    parser.add_argument("--in-place", action="store_true", help="Overwrite input file")
    parser.add_argument("--mode", choices=["lite", "full", "ultra"], default="full")
    parser.add_argument("--selftest", action="store_true", help="Run built-in self-test")
    parser.add_argument("--stats-json", action="store_true", help="Print JSON stats instead of body")
    args = parser.parse_args()

    if args.selftest:
        return run_selftest()

    if args.input:
        in_path = Path(args.input)
        raw = in_path.read_text(encoding="utf-8", errors="replace")
    else:
        raw = sys.stdin.read()

    compressed, stats = compress_text(raw, mode=args.mode)
    if args.in_place and args.input:
        Path(args.input).write_text(compressed, encoding="utf-8")
    elif args.output:
        Path(args.output).write_text(compressed, encoding="utf-8")

    if args.stats_json:
        print(json.dumps(stats, indent=2))
    elif not args.in_place and not args.output:
        sys.stdout.write(compressed)
    else:
        print(json.dumps(stats, indent=2))
    return 0


if __name__ == "__main__":
    sys.exit(main())
