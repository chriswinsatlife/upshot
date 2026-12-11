---
review_status: agent_reviewed
approval_status: not_approved
date: 2026-12-11
sources: Source code read through the GitHub API on 2026-12-11, each link pinned to the commit read; public documentation for Fenn; local Upshot source files read on 2026-12-11.
inclusion: Repositories above 1,000 stars, plus repositories below 1,000 stars only when they are a native macOS semantic file search application or a design-reference service's own published MCP server or agent skill.
---

# Agent Search Tools for Design References and Curated Context

## Scope and Sources

This report examines tools that let coding and design agents search saved design references, local media libraries, and curated personal context, together with vector-backed macOS Finder alternatives. Every mechanism below was read in repository source code on 2026-12-11, except Fenn, which is closed source and described from its public documentation.

## Systems Surveyed

### Vector-Enabled macOS Finder Alternatives

- [hanxiao/omni-macos](https://github.com/hanxiao/omni-macos), with 354 stars, is a native Apple Silicon semantic search application that indexes text, code, PDFs, slides, spreadsheets, images, audio, video, Apple Photos, and its own periodic screenshots into one MLX-Swift embedding space (`jina-embeddings-v5-omni-nano`). It exposes REST, CLI, agent skill, and Streamable HTTP MCP interfaces. Its screenshot recording makes it the closest inspected analogue to Upshot's agent interface.
- [jackn11/explorer](https://github.com/jackn11/explorer), with 85 stars, is a native Swift Finder replacement with local semantic search over documents, images, scanned PDFs, and video frames, using Core ML models on the Apple Neural Engine.
- [Fenn](https://usefenn.com) is a commercial Apple Silicon semantic search application that indexes over 50 file formats on device and opens matching PDF pages, slides, or audio and video timestamps. No source code is public.

### Design-Reference Services for Agents

- [ethanplusai/designtaste](https://github.com/ethanplusai/designtaste), with 333 stars, is an MCP server, MCP Apps gallery, shareable moodboard list service, and agent skill for curated website design references.
- [mobbin/mobbin-mcp-server](https://github.com/mobbin/mobbin-mcp-server), with 78 stars, and [mobbin/skills](https://github.com/mobbin/skills), with 117 stars, are Mobbin's own hosted MCP server and agent skills for querying production iOS and web screens, flows, and marketing sections.

### Curated Personal Context, Bookmarks, and Local Media Organizers

- [tobi/qmd](https://github.com/tobi/qmd), with 31,994 stars, is a local CLI and MCP hybrid search engine for Markdown collections that combines SQLite FTS5 BM25, `sqlite-vec` embeddings, query expansion, LLM reranking, hierarchical context notes, and typed metadata filters.
- [karakeep-app/karakeep](https://github.com/karakeep-app/karakeep), with 31,183 stars, is a self-hosted bookmark and media manager with LLM tagging of text, PDFs, and images, tag reuse from vector neighbors, user-authored prompts, and an MCP server.
- [TagStudioDev/TagStudio](https://github.com/TagStudioDev/TagStudio), with 7,362 stars, and [allusion-app/Allusion](https://github.com/allusion-app/Allusion), with 914 stars, are local visual-reference and media tagging applications with tag aliases, hierarchical parent tags, and boolean query languages.

## Data Enrichment

### On-Device Embeddings on Apple Silicon

- omni-macos runs `jina-embeddings-v5-omni-nano` in process through MLX-Swift. Text, code, slides, scanned PDFs, screenshots, audio, and video produce 1,024-dimensional normalized vectors in one shared space, with query and document roles kept separate in [SchemaAdapters.swift](https://github.com/hanxiao/omni-macos/blob/2a8bb57667d7bd766c4b57355d5b431c139a9d33/App/Serving/SchemaAdapters.swift).
- explorer splits retrieval across two Core ML models on the Neural Engine, Snowflake `arctic-embed-m-v1.5` for text and Google `EmbeddingGemma 2` for images, as described in its [model notes](https://github.com/jackn11/explorer/blob/5ba74b8c5a8e5c9e5e6d843cb0d4f394cf384b31/scripts/semantic/README.md). During search, an image takes the higher of its OCR-text score and its pixel score ([SemanticIndex.swift](https://github.com/jackn11/explorer/blob/5ba74b8c5a8e5c9e5e6d843cb0d4f394cf384b31/Sources/ExplorerSystem/SemanticIndex.swift)).
- explorer extracts tokens that contain digits or that the tokenizer splits into a `RareWords` index that boosts exact matches, because dense embeddings lose numbers and identifiers. It also stores a per-model `closeScore` floor (0.33 for `arctic-embed-m-v1.5`) that marks low-scoring neighbors as weak matches.
- explorer prepends parent folder names and the file name to each passage before embedding. omni-macos indexes slides both as extracted text and as rendered pictures, and repeats the header row in each spreadsheet chunk.

### Open-Vocabulary Image Tagging without a Second Model

[OmniTagger.swift](https://github.com/hanxiao/omni-macos/blob/2a8bb57667d7bd766c4b57355d5b431c139a9d33/Sources/OmniKit/OmniTagger.swift) produces up to five tags per image from the embedding model it already loads:

- It filters the embedding model's tokenizer vocabulary to about 25,000 whole words and pre-encodes them as text vectors.
- It scores image patches against those label vectors across five crops and fuses the patch score with the global score at a weight of 0.7. Source comments report a COCO-150 patch mAP of 0.635 against 0.264 for the global score alone.
- It subtracts a per-label mean score accumulated over the user's own images, frozen after 64 images. On a homogeneous library such as screenshots, this prevents generic labels from appearing on every image.
- It drops candidate labels whose text vectors exceed a cosine similarity of 0.6 with an already selected tag, which removes synonyms.

### Controlled-Vocabulary LLM Tagging

- Before tagging a new item, Karakeep's [tagging worker](https://github.com/karakeep-app/karakeep/blob/7e5d87b0fb374492f11983385f5d2826f45cbf48/apps/workers/workers/inference/tagging.ts) queries its vector store for up to 10 similar items at a similarity of at least 0.75, collects their tags, and passes them to the prompt with the user's curated tags. The model reuses existing vocabulary in place of new synonyms.
- Karakeep loads user-authored prompts scoped to all tagging, text, or images, and expands `$tags`, `$aiTags`, and `$userTags` from the database by whether a person or the model attached each tag.
- Karakeep's [prompts](https://github.com/karakeep-app/karakeep/blob/7e5d87b0fb374492f11983385f5d2826f45cbf48/packages/shared/prompts.ts) instruct the model to return no tags for error pages, CAPTCHA interstitials, cookie walls, login walls, blank images, and page chrome.
- qmd's [processors](https://github.com/tobi/qmd/blob/335195b753096a232a6a0171ec9c1e11f0d51719/src/processors.ts) are opt-in external commands that receive a source file as JSON on standard input and return derived Markdown and metadata. Each processor specification is fingerprinted with SHA-256 so the index detects pipeline changes.

## Tagging, Taxonomy, and Filtering

### Separate Axes for Design References

designtaste's [MCP reference](https://github.com/ethanplusai/designtaste/blob/0b262c777c625125e2030b3c36334064ff8be240/skills/design-taste/references/designtaste-mcp.md) separates the product category from visual style tags, and documents mappings from subjective briefs to tag sets, such as "calm and premium" to `Minimal`, `Editorial`, and `Light`.

### Tag Provenance and Maintenance

- Karakeep records whether a person or the model attached each tag and normalizes case and separator variants with `toLowerCase().replace(/[ \-_]/g, "")`.

### Tag Graphs and Filter Languages

- TagStudio's [models](https://github.com/TagStudioDev/TagStudio/blob/4744eab08827d8811c36d141fa4feb664523de2a/src/tagstudio/core/library/alchemy/models.py) give each tag alias rows that resolve synonyms to one tag, many-to-many parent tags, category exclusions, and a disambiguation reference. Its query language ([ast.py](https://github.com/TagStudioDev/TagStudio/blob/4744eab08827d8811c36d141fa4feb664523de2a/src/tagstudio/core/query_lang/ast.py), [parser.py](https://github.com/TagStudioDev/TagStudio/blob/4744eab08827d8811c36d141fa4feb664523de2a/src/tagstudio/core/query_lang/parser.py)) parses `AND`, `OR`, `NOT`, parenthesized groups, and typed constraints such as `tag:`, `mediatype:`, `filetype:`, `path:`, and `field:`.
- Allusion's [search criteria](https://github.com/allusion-app/Allusion/blob/631cfb5fb9c3bb62677e5fd37be28dbfaf4b8e2f/src/api/search-criteria.ts) distinguish matching a tag directly from matching it or any of its descendants.
- qmd's [metadata filter](https://github.com/tobi/qmd/blob/335195b753096a232a6a0171ec9c1e11f0d51719/src/metadata-filter.ts) defines one recursive JSON predicate tree (`and`, `or`, `not`, comparison, membership, containment, prefix, suffix, and existence operators) shared by the CLI, SDK, MCP server, and HTTP server. Operands match only values of the same type, and the tree compiles to parameterized SQL.

## Agent Query Ergonomics

### Discovery of Available Values

Agents fail on curated libraries by guessing tag names, collection names, or metadata keys that do not exist. The surveyed tools prevent guessing in three ways:

- qmd's [MCP server](https://github.com/tobi/qmd/blob/335195b753096a232a6a0171ec9c1e11f0d51719/src/mcp/server.ts) builds its MCP `instructions` from the live index, including the document count, collection names, and gaps such as documents without embeddings.
- qmd's `status` tool lists each collection's metadata keys with their value types and points the agent to its `metadata` tool. The `metadata` tool pages keys and values, sorts by count or value, applies a minimum count, and accepts the same filters as search, so the agent sees real values and frequencies before it filters. designtaste offers `list_categories` for the same purpose.
- omni-macos's [MCP adapter](https://github.com/hanxiao/omni-macos/blob/2a8bb57667d7bd766c4b57355d5b431c139a9d33/App/Serving/MCPAdapter.swift) ends each search with a summary line giving the exact number of further results and the top folders and file kinds among the top 30, such as `More: offset=10 (20+ more). Top 30: Documents/Work 12, Design 8; image 14, pdf 10.` A source comment cites IndexAct (arXiv 2610.07960, 74.0 against 62.0) for exact counts outperforming a bare notice that more results exist.

### Images for Agents

- omni-macos returns one 800-pixel JPEG when a search finds a single image, and combines two or more image results into numbered contact sheets labeled with the result number, file name or app and window title, time, and dimensions ([ContactSheet.swift](https://github.com/hanxiao/omni-macos/blob/2a8bb57667d7bd766c4b57355d5b431c139a9d33/Sources/OmniKit/ContactSheet.swift)). The contact sheets exist only in the agent interfaces.
- omni-macos's `read_file` returns an image at 1,568 pixels on the long edge by default, up to the display's size on request, and accepts a `region` rectangle in pixels or fractions so an agent can read small text in part of a screenshot at full resolution.

### Text Budgets and Result Counts

- omni-macos compared snippet widths with agents across 125 queries and kept a window of about 49 tokens over about 111 tokens, after observing the same number of calls and the same answer rate.
- qmd returns short document handles, accepts line ranges in `get`, caps `multi_get` by size while telling the agent to fetch skipped files individually, and returns `similarFiles` suggestions on a not-found error.

### Query Design

- qmd's [query syntax](https://github.com/tobi/qmd/blob/335195b753096a232a6a0171ec9c1e11f0d51719/docs/SYNTAX.md) accepts a `searches` array that mixes `lex` (BM25 with exact phrases and exclusions), `vec` (dense vectors), and `hyde` (a hypothetical passage), with the first sub-query weighted double in reciprocal rank fusion. A separate `intent` field disambiguates terms and steers expansion, reranking, and snippet selection without acting as a search term.
- Mobbin's [search skill](https://github.com/mobbin/skills/blob/29833bd81a9d40dc35b95f5a591b4561787f040a/skills/search/SKILL.md) tells agents to query one screen or flow per call, keep at most three constraints, use plain phrases in place of keyword lists, and drop or reword constraints in place of raising the result limit when results are weak.
- designtaste's [MCP server](https://github.com/ethanplusai/designtaste/blob/0b262c777c625125e2030b3c36334064ff8be240/api/mcp.js) includes `discover_random` to break repeated top results, and `create_saved_list` and `get_saved_list` so an agent can propose four to eight references as a shared board and read back the user's edited selection.

### Validation and Consistency across Interfaces

- omni-macos's [SearchArgs.swift](https://github.com/hanxiao/omni-macos/blob/2a8bb57667d7bd766c4b57355d5b431c139a9d33/App/Serving/SearchArgs.swift) rejects unknown properties, normalizes paths and extensions, and returns errors that name the fix when a folder does not exist, a file is given as a folder, or a number is out of range. It treats a silent empty result as a defect, because an agent concludes that the file does not exist.
- omni-macos pages date-sorted results from a fixed top-N pool (`poolDepth`), so results do not shift between pages.
- omni-macos's [AgentSkill.swift](https://github.com/hanxiao/omni-macos/blob/2a8bb57667d7bd766c4b57355d5b431c139a9d33/Sources/OmniCLI/AgentSkill.swift) generates CLI flags, help text, examples, and its `SKILL.md` from the MCP tool list, and the MCP server, CLI, and REST server share one argument parser.

## Implications for Upshot

Upshot stores Core Image k-means colors, appearance, Vision image labels, and, on macOS 27, Foundation Models platform, interface kind, visual description, title, and keywords. It indexes them in SQLite FTS5 with BM25 and offers Vision feature-print similarity through `find_similar_captures`. The patterns above suggest these changes, none of which is approved:

- Return a numbered contact sheet for multi-result visual searches, and accept a `region` rectangle on `get_capture`, following omni-macos.
- Add a tool that lists available values and their counts, and end each search with a count summary by app, platform, appearance, and category, following qmd and omni-macos.
- Keep screen type, visual style, components, and platform as separate taxonomy axes; reuse existing tags from similar captures; record whether a person or the model set each tag; and return no tags for error pages and blank captures, following designtaste and Karakeep.
- If Upshot adds on-device text-to-image embeddings, use patch-level scoring with corpus prior subtraction and synonym suppression for tagging, and a rare-word index and score floor for exact matches, following omni-macos and explorer.
- Validate filter values, dates, and bounds in one parser shared by the CLI and the MCP server, with errors that name the fix, and offer a brief or full result projection, following omni-macos.
