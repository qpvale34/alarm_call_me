# Codebase Optimization, Caveman Token Saving & Context Compression Architecture

## 1. Why Hybrid Structural Codemap + SQLite FTS5/BM25 Beats Vector RAG for NoteCaller

| Criterion | Pure Vector RAG (Chunk Embeddings) | Hybrid Codemap + SQLite FTS5/BM25 (Implemented) |
|---|---|---|
| **Retrieval Precision** | Splits Dart/Kotlin classes mid-method into fixed token windows; misses exact boundaries | Extracts exact class, method, function, and XML `@+id` declarations with `#Lstart-Lend` |
| **Cross-Layer Tracing** | Fails to connect Dart `MethodChannel` calls to Kotlin `MainActivity` & Android `res/layout` XML IDs | Explicitly indexes `MethodChannel`, `notecaller://` deep links, `HomeWidgetPreferences` keys, SQLite tables, and broadcast actions |
| **Token Cost per Lookup** | ~2,000–6,000 tokens of redundant noisy chunks per search | **~80–300 tokens** for targeted symbol queries / outlines (~95%+ token reduction vs reading full files) |
| **Runtime & Infrastructure** | Needs embedding API keys, vector DB server, and re-embedding on edits | Pure Python stdlib + SQLite FTS5 (< 5 ms query, offline, zero API cost) |
| **Staleness Handling** | Slow full/partial re-embeddings | SHA-256 fingerprint diff rebuilds in < 200 ms via `--if-stale` on `SessionStart` |

### Generated Index Files
- [`.agents/codemap/CODEMAP.md`](../.agents/codemap/CODEMAP.md): Tracked compact architectural map across all 80+ files.
- `.agents/codemap/symbols.db`: Local SQLite FTS5/BM25 index (untracked, rebuilt automatically on demand or `SessionStart`).
- `.agents/codemap/index.json`: Structured JSON symbol metadata + fingerprint (untracked, regenerated automatically).
- [`scripts/codemap_indexer.py`](../scripts/codemap_indexer.py): CLI indexer & query tool (`--build`, `--if-stale`, `--query`, `--outline`, `--symbol`, `--arch`, `--stats`).

## 2. "Caveman" Token-Saving System
- **Skill**: [`.agents/skills/caveman-mode/SKILL.md`](../.agents/skills/caveman-mode/SKILL.md)
- **Navigator Skill**: [`.agents/skills/codebase-navigator/SKILL.md`](../.agents/skills/codebase-navigator/SKILL.md)
- **Compressor CLI**: [`scripts/caveman_compress.py`](../scripts/caveman_compress.py) (`lite`, `full`, `ultra` modes). Strips filler prose while preserving code fences, inline code, links, paths, and line ranges intact.
- **Always-On Enforcement**: [`GEMINI.md`](../GEMINI.md) and [`AGENTS.md`](../AGENTS.md) instruct every agent session to query symbols first and keep responses ultra-concise.

## 3. Automatic Context Compression & MCP / Hooks Wiring
- **MCP Server**: [`scripts/notecaller_mcp_server.py`](../scripts/notecaller_mcp_server.py) registered in [`.agents/mcp_config.json`](../.agents/mcp_config.json) as `notecaller-codemap`:
  - `search_symbols`
  - `get_file_outline`
  - `get_symbol_snippet`
  - `get_architecture_links`
  - `compress_text`
  *(Note: Workspace-scoped MCP configuration lives in `.agents/mcp_config.json`. To enable globally across all Antigravity conversations in the IDE UI, mirror the `mcpServers.notecaller-codemap` block into `~/.gemini/config/mcp_config.json`.)*
- **Lifecycle Hooks**: [`scripts/agent_hooks.py`](../scripts/agent_hooks.py) wired in [`.agents/hooks.json`](../.agents/hooks.json):
  - `SessionStart`: Refreshes stale codemap indexes (`--if-stale`) and injects a ~100-token pointer activating Codemap lookup + Caveman hygiene.
  - `PreInvocation`: Monitors `transcriptPath` size; once a session reaches >= 45 steps or >= 45 KB (with a 25-step cooldown), updates `.agents/codemap/session_digest.md` via [`scripts/context_compressor.py`](../scripts/context_compressor.py) and recommends `/compact`.
