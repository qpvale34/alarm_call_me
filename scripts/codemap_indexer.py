#!/usr/bin/env python3
"""Hybrid AST/Regex Structural Codemap + SQLite FTS5/BM25 Indexer for NoteCaller.

Replaces brute-force vector RAG with an exact, zero-dependency local symbol graph,
file outlines with line ranges, cross-layer architectural links, and FTS5/BM25 search.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import sqlite3
import sys
import time
from dataclasses import asdict, dataclass
from pathlib import Path
from typing import Any

ROOT_DIR = Path(__file__).resolve().parent.parent
CODEMAP_DIR = ROOT_DIR / ".agents" / "codemap"
INDEX_JSON_PATH = CODEMAP_DIR / "index.json"
SYMBOLS_DB_PATH = CODEMAP_DIR / "symbols.db"
CODEMAP_MD_PATH = CODEMAP_DIR / "CODEMAP.md"

SOURCE_GLOBS: list[tuple[str, str]] = [
    ("lib", "*.dart"),
    ("android/app/src/main/kotlin", "*.kt"),
    ("android/app/src/main/res/layout", "*.xml"),
    ("packages/alarm/lib", "*.dart"),
    ("test", "*_test.dart"),
]

DART_TYPE_RE = re.compile(
    r"^\s*(?:abstract\s+|sealed\s+|final\s+|base\s+|interface\s+|mixin\s+)*"
    r"(class|mixin|enum|extension)\s+([A-Za-z_][A-Za-z0-9_]*)"
)
DART_METHOD_RE = re.compile(
    r"^\s{0,4}(?:static\s+|Future<[^>]+>\s+|Stream<[^>]+>\s+|void\s+|bool\s+|int\s+|double\s+|String\??\s+|List<[^>]+>\s+|Map<[^>]+>\s+|Set<[^>]+>\s+|Widget\s+|State<[^>]+>\s+|NoteModel\??\s+|AlarmSettings\??\s+|DateTime\??\s+|dynamic\s+|@[A-Za-z0-9_.]+\s+)*"
    r"(?:Future<[^>]+>\s+|Stream<[^>]+>\s+|void\s+|bool\s+|int\s+|double\s+|String\??\s+|List<[^>]+>\s+|Map<[^>]+>\s+|Set<[^>]+>\s+|Widget\s+|State<[^>]+>\s+|NoteModel\??\s+|AlarmSettings\??\s+|DateTime\??\s+|dynamic\s+|get\s+|set\s+)"
    r"([A-Za-z_][A-Za-z0-9_]*)\s*(?:\(|=>|\{)"
)
DART_KEYWORDS = {
    "if",
    "for",
    "while",
    "switch",
    "catch",
    "return",
    "else",
    "try",
    "do",
    "super",
    "this",
    "throw",
    "assert",
    "await",
    "case",
    "default",
    "new",
    "Function",
    "Widget",
    "State",
}

KT_TYPE_RE = re.compile(
    r"^\s*(?:abstract\s+|open\s+|data\s+|sealed\s+|inner\s+)*"
    r"(class|object|interface)\s+([A-Za-z_][A-Za-z0-9_]*)"
)
KT_FUN_RE = re.compile(
    r"^\s*(?:override\s+|private\s+|public\s+|internal\s+|protected\s+|suspend\s+)*"
    r"fun\s+(?:<[^>]+>\s+)?([A-Za-z_][A-Za-z0-9_]*)\s*\("
)
XML_ID_RE = re.compile(r'android:id="@+id/([A-Za-z0-9_]+)"')

CHANNEL_RE = re.compile(r"""MethodChannel\s*\([^)]*['"]([^'"]+)['"]|['"](com\.example\.notecaller/[A-Za-z0-9_]+)['"]""")
DEEP_LINK_RE = re.compile(r"""notecaller://[A-Za-z0-9_/-]+""")
PREF_KEY_RE = re.compile(
    r"""(?:getWidgetData|saveWidgetData|prefs\.getString|prefs\.contains|putString|widgetData\.getString)\s*(?:<[^>]+>)?\s*\(\s*['"]([A-Za-z0-9_]+)['"]"""
)
TABLE_RE = re.compile(r"""CREATE\s+TABLE(?:\s+IF\s+NOT\s+EXISTS)?\s+([A-Za-z_][A-Za-z0-9_]*)""", re.IGNORECASE)
ACTION_RE = re.compile(r"""ACTION_[A-Z0-9_]+\s*=\s*["']([^"']+)["']""")


@dataclass
class SymbolEntry:
    name: str
    kind: str
    file_path: str
    start_line: int
    end_line: int
    signature: str
    layer: str


@dataclass
class ArchLink:
    category: str
    identifier: str
    file_path: str
    line: int
    detail: str


def _layer_for_path(rel_path: str) -> str:
    if rel_path.startswith("lib/view_model"):
        return "state_db"
    if rel_path.startswith("lib/services"):
        return "service"
    if rel_path.startswith("lib/model"):
        return "model"
    if rel_path.startswith("lib/view"):
        return "ui"
    if rel_path.startswith("lib/"):
        return "core"
    if rel_path.startswith("android/app/src/main/kotlin"):
        return "android_native"
    if rel_path.startswith("android/app/src/main/res/layout"):
        return "android_layout"
    if rel_path.startswith("packages/alarm"):
        return "alarm_plugin"
    if rel_path.startswith("test"):
        return "test"
    return "other"


def _estimate_tokens(byte_count: int) -> int:
    return max(1, (byte_count + 3) // 4)


def _find_block_end(lines: list[str], start_idx: int, max_scan: int = 400) -> int:
    """Estimate closing brace line for Dart/Kotlin declarations."""
    depth = 0
    seen_open = False
    limit = min(len(lines), start_idx + max_scan)
    for idx in range(start_idx, limit):
        line = lines[idx]
        # Strip quoted strings conservatively for brace counting.
        cleaned = re.sub(r'"[^"\n]*"|\'[^\'\n]*\'', "", line)
        opens = cleaned.count("{")
        closes = cleaned.count("}")
        if opens > 0:
            seen_open = True
        depth += opens - closes
        if seen_open and depth <= 0:
            return idx + 1
        if not seen_open and ";" in cleaned and idx > start_idx:
            return idx + 1
        if not seen_open and idx == start_idx and ("=>" in cleaned and ";" in cleaned):
            return idx + 1
    return min(len(lines), start_idx + 1)


def _clean_sig(line: str) -> str:
    sig = re.sub(r"\s+", " ", line.strip())
    if len(sig) > 110:
        sig = sig[:107] + "..."
    return sig


def _extract_dart_symbols(rel_path: str, lines: list[str], layer: str) -> list[SymbolEntry]:
    symbols: list[SymbolEntry] = []
    for idx, line in enumerate(lines):
        stripped = line.strip()
        if not stripped or stripped.startswith("//") or stripped.startswith("/*"):
            continue
        m_type = DART_TYPE_RE.match(line)
        if m_type:
            kind, name = m_type.group(1), m_type.group(2)
            end_line = _find_block_end(lines, idx, max_scan=3000)
            symbols.append(
                SymbolEntry(
                    name=name,
                    kind=kind,
                    file_path=rel_path,
                    start_line=idx + 1,
                    end_line=end_line,
                    signature=_clean_sig(line),
                    layer=layer,
                )
            )
            continue

        m_fn = DART_METHOD_RE.match(line)
        if m_fn:
            name = m_fn.group(1)
            if name in DART_KEYWORDS or name.startswith("_") and len(symbols) > 80:
                pass
            if name in DART_KEYWORDS:
                continue
            end_line = _find_block_end(lines, idx, max_scan=260)
            symbols.append(
                SymbolEntry(
                    name=name,
                    kind="function",
                    file_path=rel_path,
                    start_line=idx + 1,
                    end_line=end_line,
                    signature=_clean_sig(line),
                    layer=layer,
                )
            )
    return symbols


def _extract_kotlin_symbols(rel_path: str, lines: list[str], layer: str) -> list[SymbolEntry]:
    symbols: list[SymbolEntry] = []
    for idx, line in enumerate(lines):
        stripped = line.strip()
        if not stripped or stripped.startswith("//") or stripped.startswith("/*"):
            continue
        m_type = KT_TYPE_RE.match(line)
        if m_type:
            kind, name = m_type.group(1), m_type.group(2)
            end_line = _find_block_end(lines, idx, max_scan=800)
            symbols.append(
                SymbolEntry(
                    name=name,
                    kind=kind,
                    file_path=rel_path,
                    start_line=idx + 1,
                    end_line=end_line,
                    signature=_clean_sig(line),
                    layer=layer,
                )
            )
            continue
        m_fun = KT_FUN_RE.match(line)
        if m_fun:
            name = m_fun.group(1)
            end_line = _find_block_end(lines, idx, max_scan=240)
            symbols.append(
                SymbolEntry(
                    name=name,
                    kind="fun",
                    file_path=rel_path,
                    start_line=idx + 1,
                    end_line=end_line,
                    signature=_clean_sig(line),
                    layer=layer,
                )
            )
    return symbols


def _extract_xml_symbols(rel_path: str, lines: list[str], layer: str) -> list[SymbolEntry]:
    symbols: list[SymbolEntry] = []
    for idx, line in enumerate(lines):
        for match in XML_ID_RE.finditer(line):
            symbols.append(
                SymbolEntry(
                    name=match.group(1),
                    kind="xml_id",
                    file_path=rel_path,
                    start_line=idx + 1,
                    end_line=idx + 1,
                    signature=f"@+id/{match.group(1)}",
                    layer=layer,
                )
            )
    return symbols


def _extract_arch_links(rel_path: str, lines: list[str]) -> list[ArchLink]:
    links: list[ArchLink] = []
    seen: set[tuple[str, str, str]] = set()
    for idx, line in enumerate(lines):
        lineno = idx + 1
        for m in CHANNEL_RE.finditer(line):
            ident = m.group(1) or m.group(2)
            if ident and ("notecaller" in ident or "alarm" in ident or "widget" in ident):
                key = ("method_channel", ident, rel_path)
                if key not in seen:
                    seen.add(key)
                    links.append(ArchLink("method_channel", ident, rel_path, lineno, _clean_sig(line)))
        for m in DEEP_LINK_RE.finditer(line):
            ident = m.group(0)
            key = ("deep_link", ident, rel_path)
            if key not in seen:
                seen.add(key)
                links.append(ArchLink("deep_link", ident, rel_path, lineno, _clean_sig(line)))
        for m in PREF_KEY_RE.finditer(line):
            ident = m.group(1)
            key = ("widget_pref", ident, rel_path)
            if key not in seen:
                seen.add(key)
                links.append(ArchLink("widget_pref", ident, rel_path, lineno, _clean_sig(line)))
        for m in TABLE_RE.finditer(line):
            ident = m.group(1)
            key = ("sqlite_table", ident, rel_path)
            if key not in seen:
                seen.add(key)
                links.append(ArchLink("sqlite_table", ident, rel_path, lineno, _clean_sig(line)))
        for m in ACTION_RE.finditer(line):
            ident = m.group(1)
            key = ("broadcast_action", ident, rel_path)
            if key not in seen:
                seen.add(key)
                links.append(ArchLink("broadcast_action", ident, rel_path, lineno, _clean_sig(line)))
    return links


def collect_source_files() -> list[Path]:
    skip_dirs = {"old_version_with_etkileşimli_anaekran_widgeti"}
    files: list[Path] = []
    for base_rel, pattern in SOURCE_GLOBS:
        base_dir = ROOT_DIR / base_rel
        if not base_dir.exists():
            continue
        for p in sorted(base_dir.rglob(pattern)):
            if any(part in skip_dirs for part in p.parts):
                continue
            if p.is_file():
                files.append(p)
    return files


def compute_tree_fingerprint(files: list[Path]) -> str:
    h = hashlib.sha256()
    for p in files:
        st = p.stat()
        rel = p.relative_to(ROOT_DIR).as_posix()
        h.update(f"{rel}:{st.st_size}:{st.st_mtime_ns}\n".encode("utf-8"))
    return h.hexdigest()


def is_index_stale(files: list[Path]) -> bool:
    if not (INDEX_JSON_PATH.exists() and SYMBOLS_DB_PATH.exists() and CODEMAP_MD_PATH.exists()):
        return True
    try:
        data = json.loads(INDEX_JSON_PATH.read_text(encoding="utf-8"))
        return data.get("fingerprint") != compute_tree_fingerprint(files)
    except Exception:
        return True


def build_index(if_stale: bool = False) -> dict[str, Any]:
    CODEMAP_DIR.mkdir(parents=True, exist_ok=True)
    files = collect_source_files()
    if if_stale and not is_index_stale(files):
        return json.loads(INDEX_JSON_PATH.read_text(encoding="utf-8"))["stats"]

    file_records: list[dict[str, Any]] = []
    symbols: list[SymbolEntry] = []
    arch_links: list[ArchLink] = []
    total_bytes = 0
    total_lines = 0

    for p in files:
        rel_path = p.relative_to(ROOT_DIR).as_posix()
        layer = _layer_for_path(rel_path)
        raw = p.read_text(encoding="utf-8", errors="replace")
        size_bytes = len(raw.encode("utf-8"))
        lines = raw.splitlines()
        total_bytes += size_bytes
        total_lines += len(lines)

        if rel_path.endswith(".dart"):
            file_syms = _extract_dart_symbols(rel_path, lines, layer)
        elif rel_path.endswith(".kt"):
            file_syms = _extract_kotlin_symbols(rel_path, lines, layer)
        elif rel_path.endswith(".xml"):
            file_syms = _extract_xml_symbols(rel_path, lines, layer)
        else:
            file_syms = []

        symbols.extend(file_syms)
        arch_links.extend(_extract_arch_links(rel_path, lines))
        file_records.append(
            {
                "path": rel_path,
                "layer": layer,
                "lines": len(lines),
                "bytes": size_bytes,
                "tokens_est": _estimate_tokens(size_bytes),
                "symbol_count": len(file_syms),
            }
        )

    fingerprint = compute_tree_fingerprint(files)
    _write_sqlite_db(file_records, symbols, arch_links)
    _write_codemap_md(file_records, symbols, arch_links, total_bytes, total_lines)

    codemap_bytes = CODEMAP_MD_PATH.stat().st_size if CODEMAP_MD_PATH.exists() else 0
    stats = {
        "generated_at": time.strftime("%Y-%m-%dT%H:%M:%S"),
        "file_count": len(file_records),
        "symbol_count": len(symbols),
        "arch_link_count": len(arch_links),
        "total_source_lines": total_lines,
        "total_source_bytes": total_bytes,
        "raw_source_tokens_est": _estimate_tokens(total_bytes),
        "codemap_bytes": codemap_bytes,
        "codemap_tokens_est": _estimate_tokens(codemap_bytes),
    }

    payload = {
        "fingerprint": fingerprint,
        "stats": stats,
        "files": file_records,
        "symbols": [asdict(s) for s in symbols],
        "arch_links": [asdict(a) for a in arch_links],
    }
    INDEX_JSON_PATH.write_text(json.dumps(payload, indent=2, ensure_ascii=False), encoding="utf-8")
    return stats


def _write_sqlite_db(
    files: list[dict[str, Any]],
    symbols: list[SymbolEntry],
    arch_links: list[ArchLink],
) -> None:
    tmp_db = SYMBOLS_DB_PATH.with_suffix(".db.tmp")
    if tmp_db.exists():
        tmp_db.unlink()
    conn = sqlite3.connect(str(tmp_db))
    try:
        cur = conn.cursor()
        cur.execute(
            """
            CREATE TABLE files (
                path TEXT PRIMARY KEY,
                layer TEXT NOT NULL,
                lines INTEGER NOT NULL,
                bytes INTEGER NOT NULL,
                tokens_est INTEGER NOT NULL,
                symbol_count INTEGER NOT NULL
            )
            """
        )
        cur.execute(
            """
            CREATE TABLE symbols (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                name TEXT NOT NULL,
                kind TEXT NOT NULL,
                file_path TEXT NOT NULL,
                start_line INTEGER NOT NULL,
                end_line INTEGER NOT NULL,
                signature TEXT NOT NULL,
                layer TEXT NOT NULL
            )
            """
        )
        cur.execute(
            """
            CREATE TABLE arch_links (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                category TEXT NOT NULL,
                identifier TEXT NOT NULL,
                file_path TEXT NOT NULL,
                line INTEGER NOT NULL,
                detail TEXT NOT NULL
            )
            """
        )
        cur.execute(
            """
            CREATE VIRTUAL TABLE symbols_fts USING fts5(
                name,
                signature,
                file_path,
                kind,
                layer,
                tokenize='unicode61 tokenchars _'
            )
            """
        )
        cur.executemany(
            "INSERT INTO files VALUES (?, ?, ?, ?, ?, ?)",
            [
                (f["path"], f["layer"], f["lines"], f["bytes"], f["tokens_est"], f["symbol_count"])
                for f in files
            ],
        )
        cur.executemany(
            "INSERT INTO symbols (name, kind, file_path, start_line, end_line, signature, layer) VALUES (?, ?, ?, ?, ?, ?, ?)",
            [
                (s.name, s.kind, s.file_path, s.start_line, s.end_line, s.signature, s.layer)
                for s in symbols
            ],
        )
        cur.executemany(
            "INSERT INTO symbols_fts (rowid, name, signature, file_path, kind, layer) VALUES (?, ?, ?, ?, ?, ?)",
            [
                (i + 1, s.name, s.signature, s.file_path, s.kind, s.layer)
                for i, s in enumerate(symbols)
            ],
        )
        cur.executemany(
            "INSERT INTO arch_links (category, identifier, file_path, line, detail) VALUES (?, ?, ?, ?, ?)",
            [(a.category, a.identifier, a.file_path, a.line, a.detail) for a in arch_links],
        )
        conn.commit()
    finally:
        conn.close()
    os.replace(tmp_db, SYMBOLS_DB_PATH)


def _write_codemap_md(
    files: list[dict[str, Any]],
    symbols: list[SymbolEntry],
    arch_links: list[ArchLink],
    total_bytes: int,
    total_lines: int,
) -> None:
    by_file: dict[str, list[SymbolEntry]] = {}
    for sym in symbols:
        by_file.setdefault(sym.file_path, []).append(sym)

    out: list[str] = [
        "# NoteCaller Structural Codemap (Auto-Generated)",
        "",
        f"- **Scope**: {len(files)} source files | {total_lines} lines | ~{_estimate_tokens(total_bytes):,} raw tokens | {len(symbols)} symbols",
        "- **Rule**: Read this map or query `notecaller-codemap` MCP / `scripts/codemap_indexer.py --query <term>` first, then open ONLY exact `StartLine..EndLine` slices with `read_file`.",
        "",
        "## Cross-Layer Architecture Links",
        "| Category | Identifier | Location |",
        "|---|---|---|",
    ]
    for link in arch_links[:60]:
        out.append(f"| `{link.category}` | `{link.identifier}` | `{link.file_path}#L{link.line}` |")

    layer_order = [
        ("state_db", "State Management & Encrypted SQLite (`lib/view_model`)"),
        ("service", "Core Services (`lib/services`)"),
        ("model", "Models (`lib/model`)"),
        ("core", "Entrypoint & Core Utils (`lib/`)"),
        ("ui", "UI Screens & Widgets (`lib/view`)"),
        ("android_native", "Native Android Kotlin (`android/.../notecaller`)"),
        ("android_layout", "Native Android Widget Layouts (`res/layout`)"),
        ("alarm_plugin", "Vendored Alarm Plugin (`packages/alarm/lib`)"),
        ("test", "Unit & Integration Tests (`test/`)"),
    ]

    for layer_key, heading in layer_order:
        layer_files = [f for f in files if f["layer"] == layer_key]
        if not layer_files:
            continue
        out.append("")
        out.append(f"## {heading}")
        for f in layer_files:
            path = f["path"]
            f_syms = by_file.get(path, [])
            type_syms = [s for s in f_syms if s.kind in ("class", "object", "interface", "enum", "mixin", "extension")]
            fn_syms = [s for s in f_syms if s.kind in ("function", "fun")]
            xml_syms = [s for s in f_syms if s.kind == "xml_id"]

            head_parts: list[str] = []
            for s in type_syms[:4]:
                head_parts.append(f"`{s.name}`(L{s.start_line}-L{s.end_line})")
            if not head_parts and xml_syms:
                head_parts = [f"`#{s.name}`(L{s.start_line})" for s in xml_syms[:6]]
            fn_preview = ", ".join(f"`{s.name}`:L{s.start_line}-{s.end_line}" for s in fn_syms[:8])
            if len(fn_syms) > 8:
                fn_preview += f", +{len(fn_syms) - 8} more"
            summary = " ".join(head_parts)
            if fn_preview:
                summary = f"{summary} -> {fn_preview}".strip()
            out.append(f"- **`{path}`** ({f['lines']}L): {summary}")

    CODEMAP_MD_PATH.write_text("\n".join(out) + "\n", encoding="utf-8")


def query_symbols(term: str, limit: int = 15) -> list[dict[str, Any]]:
    if not SYMBOLS_DB_PATH.exists():
        build_index()
    conn = sqlite3.connect(str(SYMBOLS_DB_PATH))
    conn.row_factory = sqlite3.Row
    try:
        tokens = [t for t in re.findall(r"[A-Za-z0-9_]+", term) if t]
        if not tokens:
            return []
        fts_expr = " OR ".join(f'"{t}"*' for t in tokens)
        rows = conn.execute(
            """
            SELECT s.name, s.kind, s.file_path, s.start_line, s.end_line, s.signature, s.layer,
                   bm25(symbols_fts, 4.0, 2.0, 1.5, 0.5, 0.5) AS rank
            FROM symbols_fts
            JOIN symbols s ON s.id = symbols_fts.rowid
            WHERE symbols_fts MATCH ?
            ORDER BY rank
            LIMIT ?
            """,
            (fts_expr, limit),
        ).fetchall()
        if not rows:
            like = f"%{term}%"
            rows = conn.execute(
                """
                SELECT name, kind, file_path, start_line, end_line, signature, layer, 0.0 AS rank
                FROM symbols
                WHERE name LIKE ? OR signature LIKE ? OR file_path LIKE ?
                LIMIT ?
                """,
                (like, like, like, limit),
            ).fetchall()
        return [dict(r) for r in rows]
    finally:
        conn.close()


def get_file_outline(file_query: str) -> list[dict[str, Any]]:
    if not SYMBOLS_DB_PATH.exists():
        build_index()
    norm = file_query.replace("\\", "/")
    conn = sqlite3.connect(str(SYMBOLS_DB_PATH))
    conn.row_factory = sqlite3.Row
    try:
        rows = conn.execute(
            """
            SELECT name, kind, file_path, start_line, end_line, signature
            FROM symbols
            WHERE file_path = ? OR file_path LIKE ?
            ORDER BY start_line ASC
            """,
            (norm, f"%{norm}"),
        ).fetchall()
        return [dict(r) for r in rows]
    finally:
        conn.close()


def get_symbol_snippet(name: str, max_lines: int = 120) -> list[dict[str, Any]]:
    if not SYMBOLS_DB_PATH.exists():
        build_index()
    conn = sqlite3.connect(str(SYMBOLS_DB_PATH))
    conn.row_factory = sqlite3.Row
    try:
        rows = conn.execute(
            """
            SELECT name, kind, file_path, start_line, end_line, signature
            FROM symbols
            WHERE name = ? OR name LIKE ?
            ORDER BY (CASE WHEN name = ? THEN 0 ELSE 1 END), start_line ASC
            LIMIT 5
            """,
            (name, f"%{name}%", name),
        ).fetchall()
        results: list[dict[str, Any]] = []
        for r in rows:
            fpath = ROOT_DIR / r["file_path"]
            lines = fpath.read_text(encoding="utf-8", errors="replace").splitlines()
            start = max(1, int(r["start_line"]))
            end = min(len(lines), int(r["end_line"]), start + max_lines - 1)
            snippet = "\n".join(f"{ln}: {lines[ln - 1]}" for ln in range(start, end + 1))
            results.append({**dict(r), "returned_end_line": end, "code": snippet})
        return results
    finally:
        conn.close()


def get_arch_links(category: str | None = None) -> list[dict[str, Any]]:
    if not SYMBOLS_DB_PATH.exists():
        build_index()
    conn = sqlite3.connect(str(SYMBOLS_DB_PATH))
    conn.row_factory = sqlite3.Row
    try:
        if category:
            rows = conn.execute(
                "SELECT category, identifier, file_path, line, detail FROM arch_links WHERE category = ? ORDER BY file_path, line",
                (category,),
            ).fetchall()
        else:
            rows = conn.execute(
                "SELECT category, identifier, file_path, line, detail FROM arch_links ORDER BY category, file_path, line"
            ).fetchall()
        return [dict(r) for r in rows]
    finally:
        conn.close()


def main() -> int:
    parser = argparse.ArgumentParser(description="NoteCaller Hybrid Codemap & FTS5 Indexer")
    parser.add_argument("--build", action="store_true", help="Build codemap + FTS5 SQLite index")
    parser.add_argument("--if-stale", action="store_true", help="Rebuild only when source files changed")
    parser.add_argument("--query", type=str, help="Search symbols using BM25/FTS5")
    parser.add_argument("--outline", type=str, help="Print symbol outline for a file path")
    parser.add_argument("--symbol", type=str, help="Print exact code snippet for a symbol name")
    parser.add_argument("--arch", nargs="?", const="ALL", help="Print cross-layer architectural links")
    parser.add_argument("--stats", action="store_true", help="Print index statistics")
    parser.add_argument("--limit", type=int, default=15, help="Max query results")
    args = parser.parse_args()

    if args.build:
        stats = build_index(if_stale=args.if_stale)
        print(json.dumps(stats, indent=2, ensure_ascii=False))
        return 0
    if args.query:
        for r in query_symbols(args.query, limit=args.limit):
            print(f"{r['file_path']}#L{r['start_line']}-L{r['end_line']} [{r['kind']}] {r['name']} :: {r['signature']}")
        return 0
    if args.outline:
        for r in get_file_outline(args.outline):
            print(f"L{r['start_line']}-L{r['end_line']} [{r['kind']}] {r['name']} :: {r['signature']}")
        return 0
    if args.symbol:
        for r in get_symbol_snippet(args.symbol):
            print(f"=== {r['file_path']}#L{r['start_line']}-L{r['returned_end_line']} ({r['name']}) ===")
            print(r["code"])
        return 0
    if args.arch:
        cat = None if args.arch == "ALL" else args.arch
        for r in get_arch_links(cat):
            print(f"[{r['category']}] {r['identifier']} -> {r['file_path']}#L{r['line']}")
        return 0
    if args.stats:
        if not INDEX_JSON_PATH.exists():
            stats = build_index()
        else:
            stats = json.loads(INDEX_JSON_PATH.read_text(encoding="utf-8"))["stats"]
        print(json.dumps(stats, indent=2, ensure_ascii=False))
        return 0

    parser.print_help()
    return 1


if __name__ == "__main__":
    sys.exit(main())
