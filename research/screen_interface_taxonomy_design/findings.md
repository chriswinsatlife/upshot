---
review_status: unreviewed
approval_status: not_approved
research_date: 2026-12-11
implementation_status: not_implemented
---

# Screen and Interface Taxonomy Design

## Findings

Published work provides useful screen-topic vocabularies, component vocabularies, and annotation methods. The reviewed sources do not establish a universal taxonomy covering arbitrary macOS screenshots, embedded mobile interfaces, browser content, and screen recordings.

The strongest applicable findings are:

- App category, screen purpose, component type, component function, presentation, and interaction sequence describe different objects or properties. A single choice list that combines those properties creates avoidable overlap.
- A screenshot can support a visible-content classification without establishing the underlying implementation, intended user action, or successful completion of an action.
- Published component taxonomies deliberately merge distinctions that their available evidence cannot support. CLAY provides an explicit example for static screenshots.
- A taxonomy needs definitions, applicability, cardinality, and evidence requirements. A list of label names and a valid output schema do not establish classification quality.
- Taxonomy evaluation measures agreement on applicable labels and usefulness for retrieval separately. Published taxonomy-development methods require evaluation against the intended use.

These conclusions synthesize the sources below. Proposed changes to Upshot remain research recommendations.

## Published Screen Classifications

### Enrico

Leiva, Hota, and Oulasvirta (2020) report 1,460 Android UI examples, selected after inspecting 10,000 Rico examples, with 20 screen topics. The topic vocabulary comprises bare, dialer, camera, chat, editor, form, gallery, list, login, maps, media player, menu, modal, news, other, profile, search, settings, terms, and tutorial. The authors distinguish an app's marketplace category from the layouts appearing inside the app. Two annotators labeled each selected screen and resolved disagreements. [Paper, Sections 1 and 3, and Table 1](https://userinterfaces.aalto.fi/enrico/resources/enrico.pdf).

Enrico is a useful source of candidate screen labels. Its taxonomy also mixes layout, functionality, and presentation to serve its particular classification task. Importing the complete vocabulary as a universally exclusive purpose field would inherit those overlaps. Its Android scope and curated screenshot–wireframe pairs do not establish coverage of desktop captures or recordings.

### Screen2Words

Wang et al. (2021) report 112,085 human summaries for 22,417 Android screens, with five independent summaries per screen. The annotation procedure asks for the screen's principal functionality, allows a labeler to skip an unintelligible screen, and records a region supporting the summary. Appearance-only descriptions and functional summaries are deliberately distinguished. [Paper, Sections 3.2–3.3](https://arxiv.org/html/2108.03353).

This supports keeping a functional summary separate from Upshot's visual description. A supporting region can identify whether an interpretation concerns the whole screen, an overlay, or a small embedded image. Multiple valid summaries also caution against evaluating free-text descriptions with a single exact reference string.

## Published Component Classifications

### Rico Design Semantics

Liu et al. (2018) report a vocabulary developed through independent coding and consensus across 720 screens and approximately 73,000 elements. The paper distinguishes 25 structural component types from 197 text-button concepts and 135 icon classes. Component examples include card, drawer, input, modal, and toolbar; functional concepts identify what buttons or icons mean. Researchers seeded the vocabulary from component libraries, then added and merged categories after examining screens. [Paper, “Creating a Lexical UI/UX Database”](https://www.ranjithakumar.net/resources/mobile-semantics.pdf).

The public Rico download page advertises 24 component categories and 97 icon classes for its released semantic annotation archive. Those counts differ from the paper's vocabulary and model counts. Any future import must inspect the selected release's actual legend. [Dataset distribution](https://www.interactionmining.org/archive/rico).

The applicable distinction is between component structure and component function. A magnifier shape, a button role, and a search action should not become interchangeable labels.

### CLAY

Li et al. (2022) report 59,555 annotated Android screen layouts. Their revised taxonomy follows visual distinguishability: image and video are merged when a static screenshot supplies no distinguishing cue; some earlier component types are removed or merged; structural containers and additional visually distinct controls are introduced. The authors also distinguish invalid hierarchy nodes from visible objects. They report invalid objects in 37.4% of their annotated screens. [Paper, Sections 3.1–3.2, Table 1](https://arxiv.org/html/2201.04100).

This is direct evidence for defining labels according to observable information. For Upshot, underlying widget class, embedded web implementation, actual clickability, and the difference between a still image and paused video require appropriate evidence. A label may describe a visible video player without establishing that playback occurred.

### Screen Recognition

Apple's 2021 research describes 77,637 screens from 4,068 iPhone apps. Its annotation vocabulary has 12 types: checkbox, container, dialog, icon, picture, page control, segmented control, slider, text, text field, tab-bar item, and toggle. The annotation procedure uses visible elements and bounding boxes. The research also reports discrepancies between visible annotations and accessibility metadata. [Research description, “Data Collection, Annotation, and Analysis”](https://machinelearning.apple.com/research/mobile-applications-accessible); [paper record](https://machinelearning.apple.com/research/creating-accessibility-metadata).

This supplies an iPhone counterpart to the Android vocabularies. It also demonstrates that component types differ across annotation tasks. A missing role in one dataset does not establish that the role is absent from the platform.

### WAI-ARIA

WAI-ARIA defines an ontology of element roles, states, and properties. It distinguishes concrete widget roles, structural roles, landmarks, and abstract roles. States such as selected, expanded, disabled, and invalid are represented separately from roles. [Recommendation, Sections 5–6](https://www.w3.org/TR/wai-aria-1.2/). The current published successor is a working draft dated June 4, 2026. [Working draft](https://www.w3.org/TR/wai-aria-1.3/).

Concrete roles provide a useful vocabulary crosswalk for UI elements. Abstract roles should not become screenshot labels. Capturing a declared accessibility role establishes what the application exposes; predicting a role from pixels establishes a visual interpretation. The two assignments need separate provenance. An error message can coexist with a form or a dialog, so error state should not compete with screen purpose.

## Additional Dataset Representations

### WebUI

Wu et al. (2023) describe approximately 400,000 web pages rendered at desktop, phone, and tablet configurations. The collected data combines screenshots, accessibility trees, DOM information, and computed styles. The authors explicitly state that WebUI lacks screen-type labels. Their evaluation separates sites by domain to reduce overlap between training and evaluation data. [Paper, Sections 2.3 and 3](https://arxiv.org/html/2301.13280).

WebUI supports researching evidence available from the rendering environment. It does not supply a ready-made web screen-purpose taxonomy. Its device configurations also demonstrate why web content and device class require independent fields.

### ScreenAI Screen Annotation

Baechler et al. (2024) describe a screen representation containing element types, OCR text, element descriptions, bounding boxes, and parent–child grouping. The representation supports distinct annotation, summarization, question-answering, and navigation tasks. [Paper, Section 3.1 and Appendix B](https://arxiv.org/html/2402.04615).

This supports separating a capture-level tag from a region-level annotation. It also supplies precedent for passing a structured screen description to a language model. The paper does not establish that its representation or classification results transfer unchanged to Upshot's on-device model.

### AMEX

Chai et al. (2025) report three annotation levels: interactive regions, screen and element functionality descriptions, and instructions with action sequences. The paper reports 104,876 screenshots across 192 apps. Its interactive-element vocabulary focuses on clickability and scrollability; contextual descriptions carry more specific functionality. [Paper, Sections 3.1–3.4, Tables 1–2](https://aclanthology.org/2025.findings-acl.110/).

AMEX illustrates a deliberate choice to separate visible structure, function, and actions rather than enlarge a single component enum. Its annotations concern Android interaction tasks. They do not establish that a screenshot alone can verify every interaction property. The downloaded [paper](../../.local/research/screen_interface_taxonomy_design/amex.pdf) and [text extraction](../../.local/research/screen_interface_taxonomy_design/amex.txt) retain the inspected source.

### Android in the Wild

Rawles et al. (2023) represent demonstrations as sequences of screenshots and actions associated with natural-language goals. The dataset format separates device and Android-version metadata, activity, goal, sequence position, OCR annotations, and action coordinates. [Paper, Section 3 and Appendix C](https://arxiv.org/html/2307.10088).

For recording taxonomy design, an observed screen, a user goal, and an observed action sequence are separate annotation targets. A task description should cite temporal evidence. A single selected frame can establish only what that frame shows.

## Classification-Scheme Design Methods

### Iterative Taxonomy Development

Nickerson, Varshney, and Muntermann (2013) define a purpose-derived organizing characteristic and alternate empirical grouping with conceptual proposals. Their taxonomy definition requires exclusive and exhaustive characteristics within each dimension. Ending conditions include stable dimensions and characteristics, coverage of the examined objects, and populated characteristics. The method also evaluates concision, robustness, coverage, extensibility, and explanatory value. [Publication](https://link.springer.com/article/10.1057/ejis.2012.26); [full article accessed through a mirror](https://www.sweetstudy.com/sites/default/files/qx/16/09/02/12/4_nickerson_et_al_2013.pdf).

Upshot should define the unit being classified before defining its labels. Apply exclusivity within a single-valued dimension. A list of all components present is a set-valued annotation and should be declared as such.

### Evaluation after Taxonomy Construction

Kundisch et al. (2022) extend the method with explicit target users, purposes, evaluation goals, and evaluation after construction. Their analysis covers 164 taxonomy articles. They distinguish formal validity, applicability, and demonstrated usefulness. Evaluation methods, criteria, and target values should follow the intended purpose. [Article, Sections 5.1–5.5](https://link.springer.com/article/10.1007/s12599-021-00723-x).

Label agreement and retrieval benefit require separate measurements in Upshot. Agreement can be high for labels that contribute little to search. Useful retrieval can also coexist with ambiguous distinctions that require revision.

### Ontology Scope and Relationships

Noy and McGuinness (2001) describe iterative ontology development beginning with scope and required queries. Their method separates classes, properties, restrictions, and instances. A subclass relation must mean that every member of the subclass belongs to the superclass; synonyms name one concept. [Guide, Sections 3–4](https://protege.stanford.edu/publications/ontology_development/ontology101.pdf).

A capture contains a dialog; a dialog is a kind of UI surface. Those relationships have different meanings. Likewise, a capture made on macOS can contain an Android interface. Upshot should distinguish capture provenance from depicted content.

### Controlled Vocabulary Representation

SKOS distinguishes concept identity, preferred labels, alternate labels, definitions, scope notes, examples, broader/narrower relations, and associative relations. It also defines mappings between concept schemes. [Primer, Sections 2–3](https://www.w3.org/TR/skos-primer/).

Stable concept identifiers should remain separate from display labels and search aliases in Upshot. Document scope and examples alongside definitions, and map imported vocabularies explicitly. A JSON or YAML representation can preserve these distinctions without requiring an RDF store or ontology reasoner.

## Proposed Changes to the Draft

The following findings concern the text of [Capture Taxonomy](../../specs/capture_taxonomy.md), inspected on December 11, 2026. They are proposed changes, rather than observations of application behavior.

- Separate capture provenance from depicted interfaces. The draft's platform field combines operating systems with web content; the existing terminal override adds an interaction modality. A web page on an iPhone can satisfy both web and iOS descriptions. Metadata identifying the containing application does not establish the platform of every interface visible inside that application.
- Establish UI presence independently of platform recognition. The draft gates screen purpose and components on a recognized platform value. A clearly visible but platform-ambiguous form still has components and a purpose. Platform uncertainty should not suppress those annotations.
- Separate capture extent from presentation. The draft's interface-kind field combines full screen, window, panel, dialog, menu, notification, and device screen. A full-display capture may contain a dialog over a window. Capture method and presentation answer different classification tasks.
- Separate purpose from layout and state. The draft's purpose list mixes settings, authentication, list, detail, empty state, error message, and command palette. An authentication form can be empty, show an error, and appear inside a dialog. Define the task performed by the screen separately from its layout, overlay, and state.
- Specify the unit and cardinality. Define whether a field describes the dominant screen, every visible interface, a selected region, or a recording interval. For multiwindow and embedded-interface captures, use an explicit aggregation rule. If retaining one primary purpose, define the priority rule for an overlay and its background.
- Distinguish unknown, inapplicable, and unlisted concepts. Unknown means insufficient evidence; inapplicable means the field does not apply; other means sufficient evidence for a concept absent from the vocabulary. For multiple-choice fields, distinguish no components present from unknown visibility. Do not combine an unknown answer with positive selections without a defined partial-evidence meaning.
- Define component coverage. “Most prominent” and a maximum of four answers describe a salience task. They do not describe an inventory of all visible components. State the intended retrieval semantics and evaluate the consequence of omitting visible but less prominent controls. No reviewed source establishes four as an optimal limit.
- Restrict visual claims to observable distinctions. A crop can show content continuing beyond an edge without establishing whether capture selection, scrolling, an editor crop, or zoom produced that image. Capture metadata can identify a recorded operation; a visual label should describe only the visible result.
- Separate recording annotation levels. Keep per-frame or per-interval screen labels distinct from a recording-wide task. Require enough temporal evidence for a transition, action, or demonstrated outcome. Define whether an aggregated tag means present at least once, dominant over time, or present at the final state.
- Treat vocabulary size and prompt size as separate decisions. The reviewed taxonomies do not establish the draft's question, choice, or definition limits as accuracy optima. Model-context constraints require an implementation budget; concept coverage requires empirical evaluation. A stored concept may exist without being offered in every inference request.

These proposals follow the distinctions in the cited annotation schemes. Their exact field names, label sets, and inference policy require evaluation in Upshot.

## Proposed Development Procedure

### Define Annotation Targets

Use separate targets for the capture, visible screen or region, UI component, and recording interval when a retrieval requirement needs that granularity. Begin with the smallest representation that preserves required distinctions. Region-level object detection is a possible extension, rather than a prerequisite for all capture-level tags.

Express required retrieval capabilities before enlarging the vocabulary. Candidate capabilities include retrieving iPhone interfaces displayed on a Mac, settings screens with switches, dialogs containing an error, and recordings containing a settings transition. Treat these as proposed retrieval requirements until approved or supported by actual query requirements.

### Construct the Vocabulary

For each proposed concept, record its meaning, inclusion criteria, exclusion criteria, parent concept where applicable, aliases, applicability, and evidence requirements. Record a counterexample for each demonstrated ambiguity. Reuse published labels only when their meaning matches the intended annotation target.

Combine examination of authorized captures with concepts from published work. Preserve a record of label additions, merges, splits, and changed meanings. Avoid claiming comprehensive coverage from the size of a vocabulary alone.

### Separate Evidence from Assignment

Store capture facts independently of inferred labels. Store the source of an assignment, the taxonomy revision, and the evidence used. Distinguish application-declared metadata, deterministic transformations, visual inference, and human assignments. A deterministic mapping can still implement a mistaken semantic rule; repeatable execution does not establish a depicted-content fact.

### Evaluate Applicability and Retrieval

Establish reference labels independently of the model outputs. Resolve disagreements using definitions and actual evidence before changing a prompt. Record unresolved ambiguity separately from model errors.

Evaluate single-choice accuracy and confusion by field. Evaluate multiple-choice precision and recall by concept. Report unknown, inapplicable, other, and omitted annotations separately. Report label prevalence and the number of examples supporting each concept.

Evaluate the capture distribution and difficult boundary cases separately. Keep related captures from the same application session, recording, or near-duplicate cluster together when separating development from evaluation. WebUI's domain-separated evaluation provides an applicable precedent for avoiding nearly identical examples across partitions.

Compare retrieval results against the existing retrieval baseline using independent relevance judgments. Measure the effect of missing tags as well as incorrect tags. For recordings, verify that a retrieved tag's supporting interval actually contains the claimed screen, event, or outcome.

The draft proposes a 30-capture evaluation. Each field requires independent reference annotations; platform annotations alone cannot establish correctness for purpose, component, framing, or recording labels.

## Research Boundaries

The selected evidence covers Android screens, iPhone elements, web pages, screen descriptions, and Android interaction sequences. Native macOS applications, developer tools, arbitrary crops, mixed-platform captures, and long screen recordings require additional coverage in Upshot's evaluation corpus. The sources support classification structure and annotation methods; they do not establish the accuracy of Upshot's model or an optimal request size.

## References

Apple. (2021). [Making mobile applications accessible with machine learning](https://machinelearning.apple.com/research/mobile-applications-accessible). Apple Machine Learning Research.

Baechler, G., Sunkara, S., Wang, M., Zubach, F., Mansoor, H., Etter, V., Cărbune, V., Lin, J., Chen, J., & Sharma, A. (2024). [ScreenAI: A vision-language model for UI and infographics understanding](https://arxiv.org/html/2402.04615). IJCAI.

Chai, Y., Huang, S., Niu, Y., Xiao, H., Liu, L., Wang, G., Zhang, D., Ren, S., & Li, H. (2025). [AMEX: Android multi-annotation expo dataset for mobile GUI agents](https://aclanthology.org/2025.findings-acl.110/). Findings of ACL, 2138–2156.

Deka, B., Huang, Z., Franzen, C., Hibschman, J., Afergan, D., Li, Y., Nichols, J., & Kumar, R. (2017). [Rico: A mobile app dataset for building data-driven design applications](https://www.interactionmining.org/archive/rico). UIST.

Isaac, A., & Summers, E. (Eds.). (2009). [SKOS simple knowledge organization system primer](https://www.w3.org/TR/skos-primer/). W3C.

Kundisch, D., Muntermann, J., Oberländer, A. M., Rau, D., Röglinger, M., Schoormann, T., & Szopinski, D. (2022). [An update for taxonomy designers](https://link.springer.com/article/10.1007/s12599-021-00723-x). Business & Information Systems Engineering, 64, 421–439.

Leiva, L. A., Hota, A., & Oulasvirta, A. (2020). [Enrico: A dataset for topic modeling of mobile UI designs](https://userinterfaces.aalto.fi/enrico/resources/enrico.pdf). MobileHCI.

Li, G., Baechler, G., Tragut, M., & Li, Y. (2022). [Learning to denoise raw mobile UI layouts for improving datasets at scale](https://arxiv.org/html/2201.04100). CHI.

Liu, T. F., Craft, M., Situ, J., Yumer, E., Mech, R., & Kumar, R. (2018). [Learning design semantics for mobile apps](https://www.ranjithakumar.net/resources/mobile-semantics.pdf). UIST.

Nickerson, R. C., Varshney, U., & Muntermann, J. (2013). [A method for taxonomy development and its application in information systems](https://link.springer.com/article/10.1057/ejis.2012.26). European Journal of Information Systems, 22, 336–359.

Noy, N. F., & McGuinness, D. L. (2001). [Ontology development 101: A guide to creating your first ontology](https://protege.stanford.edu/publications/ontology_development/ontology101.pdf). Stanford University.

Rawles, C., Li, A., Rodriguez, D., Riva, O., & Lillicrap, T. (2023). [Android in the wild: A large-scale dataset for Android device control](https://arxiv.org/html/2307.10088). arXiv.

Wang, B., Li, G., Zhou, X., Chen, Z., Grossman, T., & Li, Y. (2021). [Screen2Words: Automatic mobile UI summarization with multimodal learning](https://arxiv.org/html/2108.03353). UIST.

World Wide Web Consortium. (2023). [Accessible rich internet applications 1.2](https://www.w3.org/TR/wai-aria-1.2/).

World Wide Web Consortium. (2026). [Accessible rich internet applications 1.3](https://www.w3.org/TR/wai-aria-1.3/). Working draft.

Wu, J., Wang, S., Shen, S., Peng, Y.-H., Nichols, J., & Bigham, J. P. (2023). [WebUI: A dataset for enhancing visual UI understanding with web semantics](https://arxiv.org/html/2301.13280). CHI.
