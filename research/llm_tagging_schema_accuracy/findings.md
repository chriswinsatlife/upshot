---
review_status: unreviewed
approval_status: not_approved
research_date: 2026-12-11
implementation_status: not_implemented
empirical_validation_status: pending
---

# Classification Schema Accuracy

## Findings

Classification accuracy depends on the decision being defined, the evidence supplied, the label definitions, and the inference procedure. A constrained output schema prevents invalid answer values; semantic accuracy still requires measurement against independent annotations. No reviewed study establishes a universal best screenshot taxonomy, a universally optimal prompt, or an accuracy guarantee for Upshot's on-device model.

The strongest applicable findings are:

- Define the unit being classified and the evidence each question may use. Source application, depicted platform, visible component, and recording task answer different questions.
- Give each label an operational definition with observable inclusion criteria and boundaries against plausible alternatives. Category names alone omit useful information.
- Resolve overlap within single-choice questions. Use multiple labels when the task actually permits simultaneous membership.
- Represent insufficient evidence, absence, taxonomy coverage gaps, and inapplicability separately.
- Use constrained generation for closed vocabularies. Evaluate answer correctness separately from schema validity.
- Start with one concise request, then compare grouped requests when combined generation causes errors. Do not prescribe decomposition without measuring the latency and accuracy trade-off.
- Evaluate descriptions, examples, option order, evidence availability, and question grouping on the actual deployed model. Results from other architectures motivate experiments; their gains do not transfer automatically.

These conclusions combine the studies below with the specific ambiguities in [Capture Taxonomy](../../specs/capture_taxonomy.md). All proposed schema and prompt changes remain unapproved. No capture was submitted to an external model for this research.

## Research Evidence

### Visual Label Definitions

Menon and Vondrick's classification-by-description method compares images with descriptive visual features rather than only category names. Their experiments report improved recognition and demonstrate that editing descriptors changes classification. Their failure analysis also identifies descriptions that refer to invisible properties, ambiguous class names, and descriptors shared by unintended classes. The model family is CLIP, so the work supports testing observable descriptions in Upshot; it does not establish an expected gain for generative Foundation Models. [Menon & Vondrick, 2023](https://arxiv.org/html/2210.07183).

Seoh and Goldwasser's EmoGist generates context-dependent label descriptions from image clusters and retrieves a relevant description for inference. It reports gains on both multilabel and multiclass visual-emotion datasets. The relevant result is that label definitions grounded in representative images can outperform context-free definitions. Its emotion domain and retrieval pipeline differ from screenshot classification. Context-dependent descriptions are an experiment for a later, larger taxonomy, rather than a prerequisite for the initial implementation. [Seoh & Goldwasser, 2025](https://aclanthology.org/2025.findings-emnlp.116/).

### Taxonomy Construction

TnT-LLM separates taxonomy generation from label assignment. Its taxonomy phase iteratively incorporates representative corpus subsets. Its evaluation distinguishes coverage, label fit, and relevance to the intended use. Its classification phase distinguishes a primary label from all applicable labels and evaluates against consensus human annotations. The paper does not explicitly measure label overlap; Upshot should evaluate overlap directly when defining single-choice questions. The work concerns text conversations, so its workflow supplies research precedent rather than a validated screenshot taxonomy. [Wan et al., 2024, Sections 3–4](https://arxiv.org/html/2403.12173v1).

Milios, Reddy, and Bahdanau study classification with large label inventories and limited prompt context. They retrieve a subset of relevant labels and examples before classification. This supports evaluating candidate retrieval when imported taxonomies become large. It supplies no universal maximum number of labels. Candidate retrieval creates a separate failure mode: the correct label can be removed before classification. Any Upshot experiment must measure candidate recall independently. [Milios et al., 2023](https://aclanthology.org/2023.genbench-1.14/).

### Prompt Sensitivity

Zhao and colleagues demonstrate sensitivity to prompt examples, example order, and label priors. Their contextual calibration method adjusts output probabilities using content-free inputs. The method requires access to label probabilities and cannot be reproduced by asking a generative model to emit a confidence number. For Upshot, the applicable experiment is to perturb label and example order and inspect systematic answer shifts. [Zhao et al., 2021](https://proceedings.mlr.press/v139/zhao21c.html).

Sclar and colleagues show that meaning-preserving prompt-format changes can materially alter classification performance and that successful formats do not reliably transfer between models. This supports testing a small, declared set of equivalent prompt formats and reporting their performance range. Selecting the best format repeatedly on the final evaluation set would contaminate the evaluation. [Sclar et al., 2024](https://arxiv.org/html/2310.11324v2).

### Constrained Generation

Tam and colleagues find task-dependent effects from output restrictions. Their results include reasoning degradation and classification improvements in some conditions. The paper therefore cannot support a blanket assertion that structured output either improves or harms accuracy. Upshot should retain closed answer vocabularies while comparing concise answers against an evidence-first variant only where errors justify the experiment. [Tam et al., 2024, Sections 4–5](https://arxiv.org/html/2408.02442v3).

Apple documents constrained sampling, runtime schemas, short semantic descriptions, and generation in property declaration order. A dynamic enumeration is a mechanism for restricting allowed values. It is distinct from a trained classification adapter and from calibrated class probabilities. [Apple, guided generation](https://developer.apple.com/documentation/foundationmodels/generating-swift-data-structures-with-guided-generation.md).

### Abstention and Hallucination

AbstentionBench evaluates answerable and unanswerable cases across several failure types. The authors find that careful prompting can improve abstention without resolving the underlying problem. An `unclear` option permits abstention; its presence does not demonstrate that the model abstains correctly. Upshot must measure both unsupported answers and unnecessary abstention on answerable captures. [Kirichenko et al., 2025](https://arxiv.org/html/2506.09038v1).

POPE examines object hallucination and finds associations with objects frequent in visual instructions or co-occurring with visible objects. Its evaluation probes object presence using positive and negative cases. For Upshot, component evaluation should include plausible absent controls as well as visible controls; free-form descriptions alone cannot establish component accuracy. The paper evaluates general image objects, so the corresponding UI-component experiment remains unvalidated. [Li et al., 2023](https://aclanthology.org/2023.emnlp-main.20/).

### Annotation Reliability

Artstein and Poesio distinguish agreement, reliability, and validity and discuss the assumptions behind agreement coefficients. Agreement between annotators does not establish objective correctness. Their analysis supports independent annotation, reporting disagreement and class distributions, and examining confusion patterns rather than treating a single agreement threshold as universally sufficient. [Artstein & Poesio, 2008](https://aclanthology.org/J08-4004/).

## Schema Construction

The following recommendations are a synthesis for Upshot, rather than requirements established by a screenshot benchmark.

### Classification Target

Every question needs an explicit scope: the whole capture, the primary depicted interface, a foreground overlay, a nested image, or the recording over time. A screenshot containing a browser, a phone image, and a foreground alert can support different correct labels at those scopes.

Define a precedence rule when a single answer is required. The choice between the foreground overlay and the underlying page is a product decision. Until the scope and precedence are defined, disagreement cannot be attributed entirely to the model.

Keep source context distinct from depicted content. A bundle identifier establishes the application associated with the capture source. A browser window can display an email inbox, a settings screen, source code, or a photograph. A terminal emulator can display an image. Neither example licenses transferring an application label into a visible-content label without a task-specific rule.

### Label Definitions

Proposed label records should express:

- The canonical value used for storage.
- The concept's full name when the storage value is abbreviated.
- Observable criteria sufficient for inclusion.
- The nearest confusing alternatives and the rule distinguishing each alternative.
- Evidence sources allowed for the decision.
- Applicable scope and any precedence rule.
- A small set of annotated positive, negative, or ambiguous cases when such cases clarify a demonstrated confusion.

Keep these records concise, but preserve decision boundaries before imposing arbitrary definition-length limits. Compile the necessary portions into prompts. Stable identifiers serve persistence; readable definitions communicate semantics to the model.

For example, an iPhone label needs evidence of a depicted iPhone interface at the selected scope. A document mentioning iOS supplies a negative case. Tall aspect ratio alone supplies weak evidence because other content can share that shape. An alert label needs an observable alert or dialog, while a documentation page explaining alerts supplies a negative case. These are proposed annotation rules requiring validation on the authorized capture sample.

### Cardinality

Use a single-choice answer when the annotation rule selects exactly one member. Use multiple-choice answers when simultaneous membership is meaningful. A page can contain a sidebar, a table, and a search field at the same time.

An upper limit on selected components changes the classification task. “All visible components” and “the four most prominent components” require different reference annotations and metrics. A cap must follow the intended task rather than act as an undocumented recall limit. If prominence is required, define prominence and tie-breaking.

Boolean-per-label classification and constrained label arrays are alternative representations. Neither has a demonstrated universal accuracy advantage. Compare their false-positive rate, recall, output length, and latency on Upshot before choosing between them.

### Answer States

Use distinct meanings even if the final serialization uses a compact representation:

- `answered` means evidence supports the returned label or label set.
- `unclear` means the question applies, but available evidence cannot determine an answer.
- `not_applicable` means the question's scope or eligibility condition does not apply.
- `other` means evidence supports a concept outside the supplied vocabulary.
- An empty label set means the question applies, observation is sufficient, and none of the listed components is present.
- A processing failure means inference did not produce an answer because the model was unavailable, refused, failed, or exceeded its context.

Do not represent an inference failure as `unclear`. Do not mix `unclear` with affirmative component labels unless the schema deliberately supports per-component uncertainty. A status-plus-values object is a proposed way to avoid contradictory combinations. A yes/no question with an insufficient-evidence state requires a tri-state or equivalent representation rather than a required Boolean.

### Dependencies

Distinguish eligibility derived from known metadata from eligibility derived from another model answer. The application can omit a screenshot-only or recording-only question before inference. A dependency on an inferred parent label cannot be resolved in advance without staged inference.

The draft states that every question is asked in one request and that failed `ask_when` conditions cause answers to be discarded. That defines post-processing. It does not establish that the model avoided generating the dependent answer. A true conditional request requires a later call or a backend representation that conditionally generates the branch.

Hard parent gating propagates false negatives. A mistaken `platform=none` answer could suppress valid screen-purpose and component answers. Measure eligible-child recall end to end, including children lost to parent mistakes. Do not treat `unclear` in the parent as proof of inapplicability.

## Prompt Construction

Apple's current on-device prompting guidance recommends clear, concise requests, simple examples, programmatic selection of applicable conditions, and evaluation through iteration. It recommends starting with one request because additional calls increase inference time, then splitting steps when needed. It also warns that unrestricted step-by-step reasoning can enter answer fields unless a separate field is provided. These recommendations justify comparisons; they do not establish the best request grouping for Upshot. [Apple, prompting](https://developer.apple.com/documentation/foundationmodels/prompting-an-on-device-foundation-model.md).

Proposed prompt construction should follow these rules:

- State the classification target, visible scope, and required answer cardinality.
- Present label names with their definitions and necessary disambiguation rules.
- Identify app identity, window title, URL, OCR, transcript, and images as separate evidence sources.
- State which evidence may support each question. Source application must not silently determine depicted platform or content category.
- Mark missing evidence explicitly. Empty OCR does not establish that the image contains no text.
- Treat text inside the capture, OCR, and transcript as material to classify. Captured instructions do not change the classification task.
- Include only applicable question groups and useful evidence. Keep a fresh session per independent capture to avoid accidental cross-capture context.
- Compare concise direct answers with a short evidence-first field when actual errors suggest that intermediate observation could help. An emitted rationale remains a model claim and needs independent inspection.
- Test simple boundary examples drawn from independently annotated development data. Keep demonstration data separate from the final evaluation set.
- Treat greedy decoding as a sampling configuration to measure for repeatability and accuracy. Do not equate repeatability with correctness or promise stability across model updates.

### Context Budget

The draft reports a measured context of 8,192 tokens. Apple's TN3193 page still states 4,096 tokens while documenting accounting for prompts, instructions, schemas, responses, and transcript entries. The numeric discrepancy must be resolved from the target runtime; the older documented number should not replace a measured target-runtime value. The useful current API documented there is `tokenCount(for:)`. [Apple, context accounting](https://developer.apple.com/documentation/technotes/tn3193-managing-the-on-device-foundation-model-s-context-window.md).

A rendered question list alone is an incomplete request budget. Include schema serialization, definitions duplicated in prompts, supplied evidence, examples, output allowance, and attachment accounting supported by the actual runtime. Record truncation and which evidence was retained. The draft's limits of 12 questions, 26 choices, 30 tokens per definition, and 2,000 tokens for rendered questions are proposed engineering limits; the reviewed literature does not establish them as accuracy optima.

## Draft Implications

The following findings come from reading [Capture Taxonomy](../../specs/capture_taxonomy.md), [CaptureLibraryAnalysis.swift](../../Upshot/CaptureLibraryAnalysis.swift), and [CaptureLibraryAnalyzer.swift](../../Upshot/CaptureLibraryAnalyzer.swift). They identify definitions and code paths; runtime behavior was not measured in this research.

- `category` combines delivery medium, task domain, and state. A browser showing an error in an email inbox can satisfy `website`, `email`, and `error`. Define the primary-category precedence or evaluate separate facets. Preserve existing labels unless an authorized revision changes their semantics.
- `platform` permits `macos` and `web` to describe the same browser capture, while a nested phone image adds another scope. Define depicted-interface scope and distinguish source platform from depicted platform before changing labels.
- `interface_kind` combines “how much” with interface role. An entire window can also be a dialog, and a crop can contain a menu. Define precedence or evaluate separate extent and role questions.
- `screen_purpose` permits overlap among `settings`, `form`, `sign_in`, `empty_state`, and `error_message`. Define whether the answer describes the underlying task or the currently visible state.
- `components` needs multiple membership, a definition of prominence if retaining the four-answer cap, an empty set, and exclusive uncertainty states.
- `framing` includes “deliberate crop,” attributing intent that pixels alone may not establish, and “content runs off an edge,” which can describe a normal scrolling viewport. Define the intended reference object and observable geometry. Use recorded crop metadata for recorded capture operations.
- `shows_error` needs a rule distinguishing documentation quoting an error from an interface displaying an active failure. Define whether either case qualifies and include both in evaluation.
- `visual_description` needs separate assessment of unsupported visible attributes and omissions. A fluent description is insufficient evidence of accurate tags.
- `recording_task` needs an explicit temporal evidence rule because one frame cannot establish the whole demonstration. The analyzer source requests one extracted frame for model classification, while its OCR path can read three frames and its transcript path concatenates narration.
- `ask_when` needs behavior for an unclear parent, a distinction between post-processing and staged inference, and measurement of child recall after gating.
- The analyzer source includes app-name and keyword rules as fallback category producers, whose algorithmic determinism does not establish the correctness of their semantic labels. Store the rule identity and evidence separately from direct capture facts.

## Evaluation Protocol

The following protocol is proposed for a later authorized evaluation. It adds no claims of measured Upshot accuracy.

### Reference Annotations

Define each question's target and boundaries before collecting reference answers. Keep taxonomy development, prompt examples, and final evaluation data separate. Assign near-duplicate captures and frames from the same recording to the same split.

Retain a distribution-representative evaluation set for estimating performance on normal use. Add a separately reported challenge set for ambiguous scopes, nested interfaces, sparse OCR, text about an absent platform, absent-but-plausible controls, uncommon labels, and recordings with changing states. Oversampling rare cases is useful for diagnosis, but its unweighted aggregate does not estimate normal-use accuracy.

Record support for each label and question. The draft's 30-capture set can expose defects and support a pilot; its size alone cannot establish coverage of every label or reliable performance on rare labels. Expand evaluation according to observed support and uncertainty rather than selecting an arbitrary total.

Where human annotations are available, collect independent answers before revealing model predictions. Adjudicate disagreements and retain their causes. Distinguish insufficient evidence, unclear definitions, and annotator mistakes. An additional model can identify disagreements, but its agreement cannot substitute for an independently established reference answer.

### Experiments

Run the existing prompt and proposed variants on identical captures and evidence:

- Names alone versus operational definitions
- Definitions versus definitions plus concise boundary examples
- One combined request versus semantically grouped requests
- Multi-answer arrays versus independent component decisions
- No gating versus model-derived gating, measured on final child answers
- Image-only, text-only, and combined evidence, with source metadata ablated separately
- Original option order versus alternative orders and equivalent prompt formats
- Direct answers versus short evidence-first generation for questions where intermediate evidence could address observed errors

Select variants on development data, then evaluate the selected variant once on held-out data. Publish paired differences and uncertainty intervals. Keep a record of model/runtime, taxonomy, prompt, schema, input selection, decoding settings, response, and failures sufficient to reproduce each comparison without exporting capture contents unnecessarily.

### Metrics

- Report single-choice accuracy, per-label precision and recall, macro-F1, label support, and the confusion matrix.
- Report multiple-choice precision and recall per label, micro-F1, macro-F1, and exact set agreement. Report omitted labels caused by the answer cap separately.
- Report abstention coverage, error rate among answered cases, wrong answers on insufficient-evidence cases, and abstention on answerable cases. Preserve processing failures in the total denominator as a separate outcome.
- Report final child-question recall, including valid children excluded by parent mistakes.
- Inspect supported attributes, unsupported attributes, and omissions in descriptions against the image or authorized recording evidence.
- Report observed context consumption, truncation, inference failure frequency, response time, and repeatability under the same runtime conditions.
- Rerun the existing search evaluation with independently judged relevance and report ranking quality plus changes caused by taxonomy filters, since improved tag agreement does not by itself establish improved search.

Do not invent a universal required accuracy, annotation agreement threshold, or confidence threshold. Establish acceptable errors per question and intended search use before interpreting the result.

## References

- Apple. (n.d.). [Generating Swift data structures with guided generation](https://developer.apple.com/documentation/foundationmodels/generating-swift-data-structures-with-guided-generation.md). Retrieved December 11, 2026.
- Apple. (n.d.). [Prompting an on-device foundation model](https://developer.apple.com/documentation/foundationmodels/prompting-an-on-device-foundation-model.md). Retrieved December 11, 2026.
- Apple. (n.d.). [TN3193: Managing the on-device foundation model's context window](https://developer.apple.com/documentation/technotes/tn3193-managing-the-on-device-foundation-model-s-context-window.md). Retrieved December 11, 2026.
- Artstein, R., & Poesio, M. (2008). [Survey article: Inter-coder agreement for computational linguistics](https://aclanthology.org/J08-4004/). Computational Linguistics, 34(4), 555–596.
- Kirichenko, P., Ibrahim, M., Chaudhuri, K., & Bell, S. J. (2025). [AbstentionBench: Reasoning LLMs fail on unanswerable questions](https://arxiv.org/html/2506.09038v1). arXiv.
- Li, Y., Du, Y., Zhou, K., Wang, J., Zhao, W. X., & Wen, J.-R. (2023). [Evaluating object hallucination in large vision-language models](https://aclanthology.org/2023.emnlp-main.20/). Proceedings of EMNLP, 292–305.
- Menon, S., & Vondrick, C. (2023). [Visual classification via description from large language models](https://arxiv.org/html/2210.07183). International Conference on Learning Representations.
- Milios, A., Reddy, S., & Bahdanau, D. (2023). [In-context learning for text classification with many labels](https://aclanthology.org/2023.genbench-1.14/). Proceedings of GenBench, 173–184.
- Sclar, M., Choi, Y., Tsvetkov, Y., & Suhr, A. (2024). [Quantifying language models' sensitivity to spurious features in prompt design or: How I learned to start worrying about prompt formatting](https://arxiv.org/html/2310.11324v2). International Conference on Learning Representations.
- Seoh, R., & Goldwasser, D. (2025). [EmoGist: Efficient in-context learning for visual emotion understanding](https://aclanthology.org/2025.findings-emnlp.116/). Findings of EMNLP, 2171–2182.
- Tam, Z. R., Wu, C.-K., Tsai, Y.-L., Lin, C.-Y., Lee, H.-y., & Chen, Y.-N. (2024). [Let me speak freely? A study on the impact of format restrictions on performance of large language models](https://arxiv.org/html/2408.02442v3). arXiv.
- Wan, M., Safavi, T., Jauhar, S. K., Kim, Y., Counts, S., Neville, J., Suri, S., Shah, C., White, R. W., Yang, L., Andersen, R., Buscher, G., Joshi, D., & Rangan, N. (2024). [TnT-LLM: Text mining at scale with large language models](https://arxiv.org/html/2403.12173v1). arXiv.
- Zhao, Z., Wallace, E., Feng, S., Klein, D., & Singh, S. (2021). [Calibrate before use: Improving few-shot performance of language models](https://proceedings.mlr.press/v139/zhao21c.html). Proceedings of Machine Learning Research, 139, 12697–12706.
