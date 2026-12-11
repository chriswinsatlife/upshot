---
review_status: pending_parent_review
approval_status: not_approved
researched_at: 2026-12-11
evidence_basis: GitHub source inspection and current official API documentation
runtime_evaluation: not_performed
---

# Screenshot Taxonomies and Question Sets

## Findings

Ollama supplies the closest match to a configurable questionnaire applied to an image. Karakeep supplies the application-level precedent for curated image tags. Label Studio supplies a declarative representation for annotation tasks. Source inspection supports those findings, while classification accuracy and runtime suitability for Upshot remain unevaluated.

Apple's Foundation Models documentation provides a direct native path for runtime taxonomies through `DynamicGenerationSchema`. Apple's content-tagging adapter specializes in actions, objects, emotions, and topics extracted from text. Apple's documentation directs complex tagging constraints to the general model and explains that a question sent to the content-tagging adapter becomes material to tag. A configurable questionnaire therefore needs the general model or a decision backend. [Apple, content tagging](https://developer.apple.com/documentation/foundationmodels/categorizing-and-organizing-data-with-content-tags.md); [Apple, guided generation](https://developer.apple.com/documentation/foundationmodels/generating-swift-data-structures-with-guided-generation.md).

## Repository Selection

GitHub API results on December 11, 2026, established the following repository metadata. Every repository listed here exceeds 1,000 stars. The dates identify the latest repository push, rather than the last change to the inspected component.

- [Ollama](https://github.com/ollama/ollama) had 189,928 stars and a December 11 push.
- [Frigate](https://github.com/blakeblackshear/frigate) had 38,488 stars and a December 9 push.
- [Karakeep](https://github.com/karakeep-app/karakeep) had 31,183 stars and a December 6 push.
- [Label Studio](https://github.com/HumanSignal/label-studio) had 28,854 stars and a December 11 push.
- [Screenpipe](https://github.com/screenpipe/screenpipe) had 22,734 stars and a December 11 push.
- [FiftyOne](https://github.com/voxel51/fiftyone) had 11,386 stars and a December 10 push.
- [Label Studio ML Backend](https://github.com/HumanSignal/label-studio-ml-backend) had 1,118 stars and a December 7 push.

Broad GitHub searches for screenshot software and tagging software preceded component inspection. The [Awesome Selfhosted catalog](https://github.com/awesome-selfhosted/awesome-selfhosted) also identified Karakeep and Frigate. Narrow screenshot-manager search results below the popularity threshold were excluded from implementation recommendations. Source links below identify the exact revisions inspected.

## Ollama

Ollama's source registers `POST /v1/systemone` with `SystemOneHandler`. The handler parses a decision request and selects a local decision model. The decision compiler accepts shared `state`, named `questions`, and images for compatible backends. Each question supplies its own definition and criteria. This structure closely matches an uploaded questionnaire applied to a screenshot plus OCR, transcript excerpts, and capture metadata. [Route and handler](https://github.com/ollama/ollama/blob/41f5fe100f885aee7cf57b4b88292525d1e1739a/server/routes.go#L962); [compiler](https://github.com/ollama/ollama/blob/41f5fe100f885aee7cf57b4b88292525d1e1739a/decision/systemone.go#L34).

The answer representations cover three distinct tasks:

- `choice` selects one named criterion and returns the candidate probability distribution.
- `noul` returns the probability assigned to the affirmative answer.
- `score` returns an expected value over ordered criteria, together with the candidate probabilities and criterion descriptions.

The decoder computes probabilities from logits. Its default confidence calculation measures concentration through normalized entropy; some backend encodings have different calculations. Confidence calibration for screenshot labels is unmeasured. A generative model's self-reported confidence would be a different quantity. [Answer types](https://github.com/ollama/ollama/blob/41f5fe100f885aee7cf57b4b88292525d1e1739a/decision/types.go#L43); [decoder](https://github.com/ollama/ollama/blob/41f5fe100f885aee7cf57b4b88292525d1e1739a/decision/systemone.go#L320).

The inspected image-capable encoder builds one joint request containing the shared state, images, and all question fields. Its criteria contain stable option values and separate descriptions. The compiler's common validation permits up to 64 questions and explicitly rejects video inputs. The image-capable encoder permits 2–26 candidates per field; ordered scores have 2–10 levels. Recording integration would require frame extraction and a separate temporal aggregation policy. [Image-capable encoder](https://github.com/ollama/ollama/blob/41f5fe100f885aee7cf57b4b88292525d1e1739a/decision/clef.go#L19); [criteria validation](https://github.com/ollama/ollama/blob/41f5fe100f885aee7cf57b4b88292525d1e1739a/decision/clef.go#L76).

Free-text answers require a separate generation path. Ollama documents JSON Schema through `format` for vision generation requests, so a taxonomy could combine decision fields with structured text extraction. [Current structured-output documentation](https://docs.ollama.com/capabilities/structured-outputs).

## Karakeep

Karakeep provides the closest inspected application-level pattern for user-defined image tags. Its worker reads the user's curated tag selection, resolves the tag names, and passes the vocabulary to image inference. With no curated selection, the worker attempts to retrieve potentially relevant existing tags. User-authored prompts can apply to images, text, or all tagging. Link prompts include URL, title, description, and content; image tagging has a separate prompt path. [Worker inputs](https://github.com/karakeep-app/karakeep/blob/7e5d87b0fb374492f11983385f5d2826f45cbf48/apps/workers/workers/inference/tagging.ts#L640); [image inference](https://github.com/karakeep-app/karakeep/blob/7e5d87b0fb374492f11983385f5d2826f45cbf48/apps/workers/workers/inference/tagging.ts#L143).

The curated-vocabulary restriction is implemented as a prompt clause. The output schema remains an array of strings. Vocabulary enforcement through schema enums would be a proposed Upshot improvement, rather than a property established by Karakeep's schema. Its Ollama implementation converts the Zod schema into JSON Schema and includes the image in the generation request when structured output is configured. [Curated-tag clause](https://github.com/karakeep-app/karakeep/blob/7e5d87b0fb374492f11983385f5d2826f45cbf48/packages/shared/utils/tag.ts#L35); [output schema](https://github.com/karakeep-app/karakeep/blob/7e5d87b0fb374492f11983385f5d2826f45cbf48/apps/workers/workers/inference/tagging.ts#L43); [Ollama transport](https://github.com/karakeep-app/karakeep/blob/7e5d87b0fb374492f11983385f5d2826f45cbf48/packages/shared/inference.ts#L511).

Human curation has a separate representation in tag persistence. Reclassification deletes associations marked as AI-authored before attaching the new results, providing a precedent for preserving human edits when a taxonomy changes. Hierarchical questionnaires and recording analysis were outside the inspected worker's scope. [Tag persistence](https://github.com/karakeep-app/karakeep/blob/7e5d87b0fb374492f11983385f5d2826f45cbf48/apps/workers/workers/inference/tagging.ts#L478).

## Label Studio

Label Studio separates media objects, annotation controls, and prediction values. Its taxonomy implementation constructs nested paths, carries descriptions through node hints, resolves selected paths, and implements loading external taxonomy nodes. The shipped visual-question-answering configuration associates an image with several independent text questions and answer fields. The video-classification configuration associates a choice set with a video object. These are concrete representations for configurable annotation tasks; the templates alone do not establish automatic local inference. [Taxonomy implementation](https://github.com/HumanSignal/label-studio/blob/2b0ccc4706524ca6d85e250f5fa244aab815d5b6/web/libs/editor/src/tags/control/Taxonomy/Taxonomy.jsx#L118); [external node loading](https://github.com/HumanSignal/label-studio/blob/2b0ccc4706524ca6d85e250f5fa244aab815d5b6/web/libs/editor/src/tags/control/Taxonomy/Taxonomy.jsx#L393); [question configuration](https://github.com/HumanSignal/label-studio/blob/2b0ccc4706524ca6d85e250f5fa244aab815d5b6/label_studio/annotation_templates/computer-vision/visual-question-answering/config.yml#L15); [video configuration](https://github.com/HumanSignal/label-studio/blob/2b0ccc4706524ca6d85e250f5fa244aab815d5b6/label_studio/annotation_templates/videos/video-classification/config.xml#L1).

The separate ML Backend repository includes an interactive model adapter with an Ollama-compatible endpoint. The adapter locates prompt, choice, and free-text controls in the task definition, supplies choice labels to the prompt, and maps the response back to annotation results. Its image path performs Tesseract OCR and submits the resulting text. The inspected adapter therefore establishes OCR-mediated image classification; direct pixel understanding is not established by that adapter. Its returned prediction score is hardcoded to 0.1, so the score is unsuitable as model confidence. [Transport and OCR](https://github.com/HumanSignal/label-studio-ml-backend/blob/465409e4dab333ca8976da109120b901ea64b3b5/label_studio_ml/examples/llm_interactive/model.py#L57); [control mapping and prediction](https://github.com/HumanSignal/label-studio-ml-backend/blob/465409e4dab333ca8976da109120b901ea64b3b5/label_studio_ml/examples/llm_interactive/model.py#L180).

Declarative task definitions can remain independent of model adapters in Upshot. Label Studio's XML syntax is one precedent for that separation, without becoming a proposed import requirement.

## Frigate

Frigate supplies two relevant video-analysis patterns. Its custom state classifier loads a local TFLite model and label map, classifies configured image crops, applies a score threshold, verifies state changes, and emits the previous state with the change timestamp. Its object classifier aggregates recent attempts before publishing a label. This is prior art for temporal classification, with training and model files required for the custom classes. [Local state classifier](https://github.com/blakeblackshear/frigate/blob/5cbfe3be2c3e8661428cbf54c51fb4d2933de561/frigate/data_processing/real_time/custom_classification.py#L71); [state-change output](https://github.com/blakeblackshear/frigate/blob/5cbfe3be2c3e8661428cbf54c51fb4d2933de561/frigate/data_processing/real_time/custom_classification.py#L300); [object aggregation](https://github.com/blakeblackshear/frigate/blob/5cbfe3be2c3e8661428cbf54c51fb4d2933de561/frigate/data_processing/real_time/custom_classification.py#L478).

Image sequences also reach Frigate's generative provider, which translates a supplied response schema into Ollama's `format`. Configured concerns change the review-description schema, although the concerns field uses string items without an enum restriction. [Ollama provider](https://github.com/blakeblackshear/frigate/blob/5cbfe3be2c3e8661428cbf54c51fb4d2933de561/frigate/genai/plugins/ollama.py#L240); [review schema](https://github.com/blakeblackshear/frigate/blob/5cbfe3be2c3e8661428cbf54c51fb4d2933de561/frigate/genai/prompts.py#L185).

## FiftyOne

FiftyOne's zero-shot image-classification wrapper constructs text candidates from a custom class list and descriptions, then feeds the candidates and images to a pretrained model. That path offers local classification among visual concepts. Questionnaire reasoning over transcripts or capture metadata would require additional code. [Prompt construction](https://github.com/voxel51/fiftyone/blob/35e3340d44dac1986d5805add6e99d874929050e/fiftyone/utils/transformers.py#L927); [classification wrapper](https://github.com/voxel51/fiftyone/blob/35e3340d44dac1986d5805add6e99d874929050e/fiftyone/utils/transformers.py#L985).

## Screenpipe

Screenpipe's database implementation associates tags independently with vision frames and audio chunks. Its workflow classifier formats an activity sequence from timestamps, app names, and window titles, then calls a classifier endpoint. The default endpoint is Screenpipe's cloud service. That path demonstrates context-driven classification and multimodal tag storage; it does not establish local taxonomy inference. [Tag storage](https://github.com/screenpipe/screenpipe/blob/6d74497a7e53b67cb37d8af043e3bb5de70e5c9f/crates/screenpipe-db/src/db/tags.rs#L8); [classifier endpoint](https://github.com/screenpipe/screenpipe/blob/6d74497a7e53b67cb37d8af043e3bb5de70e5c9f/crates/screenpipe-engine/src/workflow_classifier.rs#L62); [activity formatting](https://github.com/screenpipe/screenpipe/blob/6d74497a7e53b67cb37d8af043e3bb5de70e5c9f/crates/screenpipe-engine/src/workflow_classifier.rs#L324).

## Native Foundation Models Path

Runtime taxonomy construction has a documented native route. Apple's guided-generation example builds `DynamicGenerationSchema` with supplied string choices through `anyOf`, converts the schema into `GenerationSchema`, and calls `LanguageModelSession.respond(to:schema:)`. The response is `GeneratedContent`, whose fields can be decoded by property name. Uploaded JSON or YAML could supply those definitions after application parsing and schema translation. Direct acceptance of arbitrary JSON Schema is not established by the cited API. [Apple, runtime schema construction](https://developer.apple.com/documentation/foundationmodels/generating-swift-data-structures-with-guided-generation.md).

For a configurable screenshot questionnaire, the general model with a runtime schema is the native approach most directly supported by the inspected documentation. Schema construction requires no custom adapter training, although classification quality still needs measurement on representative captures.

## Upshot Integration

Upshot's analyzer defines fixed `@Generable` category, platform, and interface-kind enums. Its prompt builder includes app name and window title alongside OCR and an available recording transcript; browser URL and accessibility text are absent from the prompt. Recording OCR reads up to three extracted frames, while model classification requests one extracted frame. Those observations come from [CaptureLibraryAnalyzer.swift](../../Upshot/CaptureLibraryAnalyzer.swift), with runtime evaluation pending.

The following proposals follow from the inspected implementations and remain unapproved:

- Represent an imported taxonomy with stable field and option identifiers, definitions, answer types, allowed values, and hierarchy relationships. Keep JSON and YAML as serialization choices for the same data model.
- Distinguish single-choice classification, multiple applicable labels, affirmative probabilities, ordered scores, and free-text extraction. Encode multiple applicable labels through boolean decisions or a constrained array, according to backend capabilities.
- Supply an explicit insufficient-evidence outcome for fields whose answer may be absent. A required choice between plausible labels can force an unsupported classification.
- Keep capture context separate from task definitions. Attach available images, OCR, transcript segments, accessibility text, app identity, and URL under explicit fields.
- Separate whole-recording labels from labels attached to time intervals. Preserve frame and transcript timestamps before aggregating video classifications.
- Store taxonomy revision, model provenance, evidence availability, and human edits alongside inferred answers. Preserve human edits when reapplying a changed taxonomy.
- Generate native schemas with the Foundation Models framework from the imported definition first. Evaluate a local decision backend separately when candidate distributions and ordered scores are required.

Candidate default fields for screenshot-focused evaluation include interface role, visible application or service, task domain, visible error state, document type, and technical topic. Candidate recording fields include demonstrated task, sequence of interface states, and transcript topics. These candidates are research proposals. No default vocabulary or settings behavior has been approved or implemented.
