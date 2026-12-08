---
review_status: unreviewed
approval_status: not_approved
date: 2026-12-08
---

# Text-to-Image Search Comparison on Upshot History

## Question

Can an on-device image-text model find a screenshot in Upshot History from a description of how it looks, and which model and preprocessing does that best?

## Method

The gallery is every screenshot in the Upshot History index on 2026-12-08: 969 screenshots. The categories in the index are code 251, other 188, document 139, chat 126, email 69, error 48, settings 34, design 34, data 33, website 25, media 12, receipt 7, and social 3.

The test set is 50 target screenshots, allocated to categories in proportion to those counts and drawn at random within each category. Helium makes up 36% of the targets and 40% of the gallery, and T3 Code makes up 24% and 21%. By pixel count, 16 targets are large (over 3 megapixels), 23 medium, and 11 small (under 0.3 megapixels). `targets.json` lists them by capture ID.

Each target has one query in `queries.tsv`, written by Claude after viewing the screenshot. Each query describes the screenshot's appearance, such as layout, colors, controls, and icons, without quoting its rare visible words. A query succeeds at rank k when its own target appears among the first k results out of 969. A near-duplicate screenshot ranked above the target counts as a miss.

The comparison covers six methods.

- Upshot search today runs `upshot library search` with the query, which joins every word with AND in the FTS5 match.
- Keyword BM25 with OR uses the same FTS5 table and the same column weights as `CaptureSearchDatabase.search`, with the words joined by OR.
- rclip 4.1.3 from Homebrew runs open_clip ViT-B-32-256, trained on DataComp-1B, through Core ML with rclip's own preprocessing.
- MobileCLIP-B-LT and MobileCLIP-S2 come from Apple's `apple/coreml-mobileclip` Core ML packages and run in `mobileclip_evaluate.swift` with Apple's CLIP tokenizer from the `ml-mobileclip` iOS sample. Each model ran two ways. The crop run center-crops the image to a square, as in Apple's sample. The pad run places the whole screenshot on a square of its average color.
- The hybrid method fuses the keyword BM25 OR ranking and a padded MobileCLIP ranking by reciprocal rank fusion with k = 60.

Apple publishes no Core ML packages for MobileCLIP2, and converting one needs Python, so MobileCLIP2 was not tested.

## Results

Counts are queries out of 50. Median is the median rank of the target. MRR is mean reciprocal rank.

```yaml
upshot_search_today_and:        {top1: 0,  top5: 0,  top10: 0,  top50: 0,  median: none, mrr: 0.000}
keyword_bm25_or:                {top1: 5,  top5: 15, top10: 19, top50: 26, median: 43,   mrr: 0.182}
rclip_vit_b_32_256_crop:        {top1: 8,  top5: 14, top10: 15, top50: 29, median: 25,   mrr: 0.225}
mobileclip_b_lt_crop:           {top1: 10, top5: 15, top10: 22, top50: 38, median: 14,   mrr: 0.273}
mobileclip_b_lt_pad:            {top1: 11, top5: 21, top10: 28, top50: 40, median: 7,    mrr: 0.328}
mobileclip_s2_crop:             {top1: 14, top5: 20, top10: 24, top50: 34, median: 15,   mrr: 0.340}
mobileclip_s2_pad:              {top1: 12, top5: 22, top10: 26, top50: 40, median: 7,    mrr: 0.342}
hybrid_bm25_or_mobileclip_b_lt: {top1: 14, top5: 23, top10: 28, top50: 46, median: 7,    mrr: 0.378}
hybrid_bm25_or_mobileclip_s2:   {top1: 12, top5: 22, top10: 29, top50: 44, median: 6,    mrr: 0.357}
```

A paired comparison counts the queries where one method ranked the target higher than the other, and tests the split with a two-sided sign test.

- MobileCLIP-S2 padded beat rclip 34 to 13, with p = 0.003.
- MobileCLIP-B-LT padded beat rclip 35 to 12, with p = 0.001.
- MobileCLIP-B-LT padded beat MobileCLIP-B-LT cropped 27 to 17, with p = 0.17.
- MobileCLIP-S2 padded beat MobileCLIP-S2 cropped 26 to 16, with p = 0.16.
- MobileCLIP-B-LT padded and MobileCLIP-S2 padded split 20 to 21, with p = 1.0.
- The hybrid with B-LT and MobileCLIP-B-LT padded alone split 22 to 23, with p = 1.0.
- The hybrid with B-LT beat keyword BM25 OR 39 to 5, with p < 0.0001.

Top-10 success depends on target size.

- Among the 16 large targets, MobileCLIP-B-LT padded found 9, the hybrid 10, and keyword search 7.
- Among the 23 medium targets, MobileCLIP-B-LT padded found 11, the hybrid 15, and keyword search 11.
- Among the 11 small targets, MobileCLIP-B-LT padded found 8, the hybrid 3, and keyword search 1.

MobileCLIP embedded all 969 screenshots in 13 to 20 seconds per run, including image decoding, on this Mac while other agents loaded it. rclip indexed 1,007 History PNGs in 8 seconds after a one-time model download.

The MobileCLIP-B-LT image and text packages take 173 MB and 127 MB on disk. The MobileCLIP-S2 packages take 71 MB and 127 MB.

## Findings

- Upshot search today returns nothing for a descriptive sentence, because every word must match.
- Both MobileCLIP models rank the target higher than rclip's ViT-B-32 model on most queries, and the difference is unlikely to be chance.
- MobileCLIP-S2 and MobileCLIP-B-LT perform the same on this set. S2 is about 100 MB smaller.
- Padding to a square kept the whole screenshot and halved the median rank of the target, from 14 or 15 to 7. With 50 queries the paired difference is not significant.
- MobileCLIP misses mostly on full-window, text-dense screenshots, where a 224 or 256 pixel square loses the detail. It succeeds most often on small crops of dialogs, toolbars, menus, and empty states.
- Plain reciprocal rank fusion with keyword search helps medium screenshots and hurts small crops, whose keyword rankings are poor. A combined search needs a fusion that does not let a weak keyword ranking pull down a strong image ranking.

## Limitations

The queries were written by Claude after viewing each target. Queries a person writes from memory may be vaguer and may name visible words more often. Each query has one correct screenshot, so near-duplicates count against every method. Fifty queries separate the model families but not the variants within MobileCLIP. rclip was tested only with its own preprocessing.

## Reproduction

`mobileclip_evaluate.swift` needs `CLIPTokenizer.swift`, `GPT2ByteEncoder.swift`, `Utils.swift`, `clip-merges.txt`, and `clip-vocab.json` from `ios_app/MobileCLIPExplore` in the `apple-aiml-research/ml-mobileclip` repository, with the tokenizer's two `Bundle.main` resource lookups changed to read the folder named by the `CLIP_RESOURCES` environment variable. It takes `--models`, `--variant` (`blt` or `s2`), `--mode` (`crop` or `pad`), `--size` (224 for B-LT, 256 for S2), `--gallery` and `--targets` (JSON arrays of `id` and `path`), `--queries`, and `--output`. The `rankings` folder holds each method's target ranks by capture ID.
