---
review_status: unreviewed
approval_status: not_approved
date: 2026-12-10
sources: Source code of each named repository, read by delegated agents through shallow clones and the GitHub contents API on 2026-12-10, with links pinned to the commit read where available; Apple developer documentation and a probe run on macOS 27.2.1; the Upshot source and search index read on 2026-12-10. Claims about third-party repositories were not re-read after the delegated agents reported them.
---

# Media Library Metadata and Agent Query Interfaces

Star counts come from the GitHub API on 2026-12-10. Only repositories with at least 1,000 stars are included.

## Metadata Extracted from Images

- OCR text is the most common extracted field. Immich stores PP-OCRv5 output with box coordinates and scores in `asset_ocr` and searches it through a trigram index (`server/src/schema/tables/asset-ocr.table.ts`, `ocr-search.table.ts`). Screenpipe indexes OCR text with app name, window name, and browser URL in the FTS5 table `frames_fts`. Kensaku indexes PaddleOCR text in Tantivy.
- Image embeddings for text-to-image search appear in Immich (SigLIP2 by default, pgvector HNSW), LibrePhotos (OpenCLIP ViT-B/32), lap, rclip, and Ente.
- Dominant color is extracted by PhotoPrism (main color, color list, chroma, and luminance from the thumbnail, `internal/photoprism/colors.go`), LibrePhotos (most common color of a 16-color palette on a 100 by 100 thumbnail), Damselfly (dominant hue and average color), and Hydrus (blurhash-derived sort keys for hue, chroma, blue-yellow, and green-red). Immich, Ente, and lap extract no color.
- Object and scene labels come from ONNX ImageNet classifiers in PhotoPrism, stored per photo with an uncertainty value and ordered by it in label search (`internal/entity/photo_label.go`), YOLO11n in Damselfly, COCO-SSD in home-gallery, and OpenCLIP tags in LibrePhotos.
- Foxel turns images into search text by asking a vision model to describe each image, then writes the description to both its vector store and its keyword index (`domain/processors/builtin/vector_index.py`). PhotoPrism generates captions through Ollama or OpenAI vision engines.
- Screenshot detection is rule-based where it exists. LibrePhotos matches file name prefixes, a Screenshots folder, and PNG files without camera data. PhotoPrism matches keywords and media types. No traced application classifies an interface as iOS, Android, macOS, or web from pixels.
- Perceptual hashes for near-duplicates appear in Hydrus, LibrePhotos, and Kensaku.

## Agent Query Interfaces

- PhotoPrism serves MCP over HTTP at `/api/v1/mcp` and over stdio with `photoprism mcp serve` (`internal/mcp/server.go`). Its `search_media` tool takes a `query` string with qualifiers such as `label:beach year:2019`, plus `type`, `collection`, `person`, `taken_after`, `taken_before`, `order` (`newest`, `oldest`, `added`, `edited`, `relevance`), `limit`, `offset` with a returned `next_offset`, and `detail` (`brief` or `full`). Its `find_search_filters` tool and `photoprism search-filters` command return the catalog of qualifiers, including `color`, `mono`, `chroma`, `label`, `quality`, `portrait`, `landscape`, and `square`.
- Karakeep's MCP tool `search-bookmarks` takes `query`, `limit`, `nextCursor`, `sortOrder`, and `searchMode` (`fts`, `semantic`, `hybrid`). Its query parser accepts qualifiers such as `is:media`, `url:`, `title:`, `tag:`, `after:`, `before:`, and `age:` (`packages/shared/searchQueryParser.ts`).
- Screenpipe's MCP tool `search-content` takes `q`, `content_type`, `start_time`, `end_time`, `app_name`, `window_name`, `limit`, and `offset`. Its `search-elements` tool searches individual accessibility or OCR elements by `role`, such as `AXButton` or `AXLink`, and returns the frame that contains each.
- Kensaku's MCP tool `search` accepts qualifiers inside `query` (`ext:`, `in:`, `content:`, `re:`, `modified:`), a `cursor`, and `mode` (`ranked` or `exhaustive`). It exposes `read_snippet`, `index_state`, and `similar_images` as separate tools, and lists `reindex` only when configuration allows it.
- Spacedrive exposes every registered operation as an MCP tool through `sd-cli mcp`; its file search takes `--content-type`, `--date-field`, `--sort-field`, `--limit`, and `--offset`.
- Immich has no MCP server. Its REST API separates `POST search/metadata` from `POST search/smart` and accepts a nested filter structure with operators such as `eq`, `in`, `like`, `gt`, and `matches`, including an `ocr` field.
- Several of these interfaces share six features, which are qualifier syntax inside one query string, a tool that lists the available filters, a continuation cursor or offset, an explicit sort order, a switch between keyword, semantic, and hybrid search, and a brief or full detail level.

## Apple On-Device Frameworks

- `VNClassifyImageRequest` and `ClassifyImageRequest` label an image with a taxonomy of 1,303 identifiers on macOS 27.2.1. The taxonomy includes `screenshot`, `document`, `window`, `dashboard`, `chart`, `diagram`, and `whiteboard`, and names no operating system or platform.
- The Foundation Models framework accepts image input through `Attachment` from macOS 27.0, when `SystemLanguageModel.default.capabilities` contains `.vision`. It is the only on-device Apple option found that can name an interface platform. On macOS 26 the framework accepts text only.
- Core Image computes colors with `CIAreaAverage`, `CIAreaHistogram`, and `CIKMeans`. No Apple framework returns color names.
- `RecognizeDocumentsRequest`, from macOS 26.0, returns structured document content such as tables and lists.

## Upshot on 2026-12-10

- Each capture is indexed with OCR text and line boxes, app name, bundle identifier, window title, browser URL and domain, document path, Git repository and branch, a category, and a title and up to five keywords from the Foundation Models framework, which receives the image on macOS 27.
- The search index holds 1,084 screenshots and 9 recordings. Every screenshot has a title, and 1,052 have OCR text. No capture has a browser URL, because the installed app logs `accessibilityRequired`, and URL capture reads the browser through the Accessibility API.
- Upshot extracts no colors, Vision classification labels, interface platform, or visual description, and has no text-to-image embeddings.
- The MCP tools `list_captures` and `search_captures` take a query and structured filters with a `limit`, but no offset or cursor, sort order, search mode, filter catalog, or detail level.
