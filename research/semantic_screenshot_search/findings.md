---
review_status: unreviewed
approval_status: not_approved
date: 2026-12-08
sources: GitHub search results in sources/github_repository_searches.ndjson, README files in sources/project_readmes/, and source code read from shallow clones and the GitHub contents API on 2026-12-08
---

# Semantic File Search and Screenshot Search Projects

Star counts and last push dates come from the GitHub API on 2026-12-08. A model or storage claim marked "code" was read in the project's source; a claim marked "README" was not checked against code.

## File Search and Finder Alternatives

- yjid/kensaku, 2,044 stars, MIT, Tauri and Rust desktop launcher for Windows, macOS, and Linux. Indexes file names, file text, and OCR text of screenshots. Text meaning search uses the static embedding table minishlab/potion-base-8M at 256 dimensions, stored as i8 vectors in memory, with an optional bge-small-en-v1.5 int8 ONNX pack (code). Its MCP server, started with `kensaku-cli mcp`, exposes `search`, `read_snippet`, `regex_search`, `find_symbol`, `similar_images`, `index_state`, `reindex`, and `health_check` (code). Its CLIP image encoder is scaffolding: production builds return no visual encoder, so the visual tier stays off (code, `src-tauri/src/embed/visual.rs`).
- spacedriveapp/spacedrive, 39,724 stars, Rust cross-platform file explorer over a virtual distributed file system. SQLite with an FTS5 index per source, and a CLI, SDK, skill, and MCP server that call the same operations (README). The README describes no vector or embedding search.
- dtsola/xiaoyaosearch, 1,024 stars, local desktop file search with voice, text, and image input. BAAI/bge-m3 text embeddings, OFA-Sys/chinese-clip-vit-base-patch16 for images, SQLite, an MCP server, and agent skills (README).
- gelenmedya/rustyfiles, 4,738 stars, Rust file manager for Windows and macOS described as a Finder alternative, with tabs, dual panes, and previews (description). No semantic search in its description.
- sist2app/sist2, 1,346 stars, file system indexer with Tesseract OCR and an Elasticsearch or SQLite backend (README).

## Image, Screenshot, and Design Reference Search

- yurijmikhalevich/rclip, 1,081 stars, command-line image search over folders in place, with `--json` output for scripts and agents (README). Uses open_clip ViT-B-32-256 trained on DataComp-1B, converted to ONNX and to Core ML for macOS, and stores the index in `db.sqlite3` (code).
- julyx10/lap, 4,714 stars, notarized local photo manager for macOS, Windows, and Linux with a Rust core and SQLite. Text and visual similarity search use the quantized Xenova/clip-vit-base-patch32 text and vision ONNX models (code, `scripts/download_models.sh`).
- immich-app/immich, 121,119 stars, self-hosted photo server. CLIP smart search; the documented default model is ViT-B-16-SigLIP2__webli, with OCR model PP-OCRv5_mobile (code, `docs/docs/install/config-file.md` and `server/src/constants.ts`).
- chn-lee-yumi/MaterialSearch, 2,005 stars, natural-language and image-to-image search of local photos and video frames, with OFA-Sys/chinese-clip-vit-base-patch16 by default (README).
- zanllp/infinite-image-browsing, 1,385 stars, image and video browser for generated images with tagging, near-duplicate grouping, and an agent skill. Its semantic clustering embeds prompt text through an OpenAI-compatible endpoint, including Ollama, rather than image pixels (code, `scripts/iib/topic_cluster.py`).
- karakeep-app/karakeep, 31,117 stars, self-hosted bookmark app for links, notes, and images with OCR, LLM tagging, Meilisearch full-text search, a CLI, and agent skills (README).
- screenpipe/screenpipe, 22,709 stars, continuous local screen and audio recorder with an MCP server, a REST API on localhost:3030, and an SDK (README). Its macOS accessibility walker reads the focused window's tree text with per-element messaging timeouts, a depth cap raised to 40 for terminals, a text length cap, and the window's `AXDocument` path and browser URL (code, `crates/screenpipe-a11y/src/tree/macos.rs`).
- xushengfeng/eSearch, 7,597 stars, screenshot tool with offline PaddleOCR, translation, and reverse image search (README).
- openrecall/openrecall, 2,980 stars, periodic screenshots with OCR and semantic search; last push 2025-09-24 (README).

## Model Repositories

- mlfoundations/open_clip, 14,316 stars, the CLIP implementation rclip converts from.
- apple-aiml-research/ml-mobileclip, 1,700 stars, MobileCLIP and MobileCLIP2 image-text models.
- google-research/big_vision, 3,583 stars, the SigLIP training code behind immich's default model.
- MinishLab/model2vec, 2,312 stars, the static embedding method behind kensaku's potion-base-8M table.

## Comparison With Upshot

- Upshot search today: SQLite FTS5 BM25 over OCR text, AI titles, keywords, app, window title, URL, repository, and transcripts, plus structured filters, plus Vision feature-print image similarity through `library similar` and `find_similar_captures`.
- Upshot has no text-to-image search. A query that describes how a screen looks, such as a dark dashboard with a left sidebar, matches only when the words appear in OCR text, the AI title, or keywords. rclip, lap, and immich answer such queries with CLIP or SigLIP image embeddings.
- Upshot has no text-embedding search over OCR text and titles. kensaku uses a static embedding table for this, which runs without a neural network at query time.
