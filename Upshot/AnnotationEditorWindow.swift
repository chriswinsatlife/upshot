import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct AnnotationEditorWindow: View {
    @Binding var url: URL?

    @State private var model = AnnotationEditorModel()
    @State private var wallpaperStore = AnnotationWallpaperStore.shared
    @State private var backgroundPresetStore = AnnotationBackgroundPresetStore.shared
    @State private var isInspectorPresented = true
    @State private var isFinishing = false
    @State private var isSaving = false
    @State private var isUploading = false
    @State private var closeGuard = EditorCloseGuard()
    @State private var didCopyLink = false
    @State private var saveFlash = false
    @State private var isToolbarShareOptionsPresented = false
    @State private var canvasFocusRequest = 0
    @FocusState private var focusedField: AnnotationEditorFocusedField?
    @Environment(\.dismiss) private var dismissWindow

    init(url: Binding<URL?>, renderModel: AnnotationEditorModel? = nil) {
        _url = url
        _model = State(initialValue: renderModel ?? AnnotationEditorModel())
    }

    private var isBusy: Bool { isSaving || isFinishing || isUploading || model.isCommitting || model.isProcessingImage }

    var body: some View {
        mainContent
            .focusedSceneValue(model)
            .modifier(AnnotationEditorWindowLevel())
            .modifier(AnnotationColorPreview(model: model))
            .disabled(model.isCommitting || model.isProcessingImage)
            .allowsHitTesting(!model.isCommitting && !model.isProcessingImage)
            .modifier(CaptureLibraryEditorRegistration(url: url))
            .navigationTitle("Upshot Annotate")
            .toolbarBackgroundVisibility(.visible, for: .windowToolbar)
            .toolbar {
                ToolbarItemGroup(placement: .primaryAction) {
                    AnnotationImageOperationsMenu(model: model)
                    copyAndFinishToolbarButton
                    toolbarActions
                }
            }
            .task(id: url) {
                guard !UpshotStorage.isRenderingStates else { return }
                clearInspectorFocus()
                model.load(url: url, dismiss: dismissWindow)
            }
            .onAppear {
                Task { await wallpaperStore.reload() }
                AnnotationEditorActivationPolicy.enter(hidePreview: true)
            }
            .onDisappear {
                closeGuard.detach()
                model.releaseEditorResources()
                AnnotationEditorActivationPolicy.leave(restorePreview: true)
            }
            .onWindowChange { window in
                guard let window else {
                    closeGuard.detach()
                    return
                }
                AutomationEditorActions.register(
                    window: window,
                    model: model,
                    isEnabled: { !isBusy && !model.isCropping },
                    handlers: [
                        .editorSave: saveEdits,
                        .editorSaveCopy: saveAs,
                        .editorDone: finishEditing,
                        .editorShare: {
                            uploadAnnotation(options: CloudUploadOptions(
                                title: model.sourceURL?.deletingPathExtension().lastPathComponent ?? "",
                                socialEnabled: CloudUploadPreferences.lastSocialEnabled
                            ))
                        },
                        .editorUndo: model.undo,
                        .editorRedo: model.redo
                    ]
                )
                configureCloseGuard()
                closeGuard.attach(to: window)
                closeGuard.refreshDocumentEdited()
            }
            .onDeleteCommand {
                if !model.isCommitting { model.deleteSelectedAnnotation() }
            }
            .onChange(of: model.hasUnsavedChanges) { _, _ in
                closeGuard.refreshDocumentEdited()
            }
            .onChange(of: model.revision) { _, _ in
                closeGuard.refreshDocumentEdited()
                if didCopyLink { withAnimation(.morphQuickIfAllowed) { didCopyLink = false } }
            }
            .onChange(of: model.backgroundSettings) { _, _ in
                model.updateCanvasExpansion()
                closeGuard.refreshDocumentEdited()
                if didCopyLink { withAnimation(.morphQuickIfAllowed) { didCopyLink = false } }
            }
            .onChange(of: model.baseImageURL) { _, _ in
                closeGuard.refreshDocumentEdited()
            }
            .background(AnnotationKeyCommandHandler(
                isEnabled: { !model.isCommitting && !model.isProcessingImage },
                onDelete: model.deleteSelectedAnnotation,
                onSave: saveEdits,
                onCopyAndFinish: copyAndFinishEditing,
                onUndo: model.undo,
                onRedo: model.redo,
                canUndo: { model.canUndo },
                canRedo: { model.canRedo },
                canvasFocusRequest: canvasFocusRequest,
                onSelectAll: model.selectAllAnnotations,
                onSelectTool: model.selectTool,
                onZoomIn: model.zoomIn,
                onZoomOut: model.zoomOut,
                onFitCanvas: model.fitCanvas,
                onActualSize: { model.setZoomPercent(100) },
                onToggleCrop: { withAnimation(.canvasMoveIfAllowed) { model.toggleCropping() } },
                onApplyCrop: applyCropAction,
                onCancelCrop: { withAnimation(.canvasMoveIfAllowed) { model.cancelCrop() } },
                onNudgeCrop: model.nudgeCrop(by:),
                isCropping: { model.isCropping }
            ))
            .inspector(isPresented: $isInspectorPresented) {
                VStack(spacing: 0) {
                    AnnotationEditorInspector(
                        model: model,
                        wallpaperStore: wallpaperStore,
                        backgroundPresetStore: backgroundPresetStore,
                        focusedField: $focusedField,
                        onEditorAction: clearInspectorFocus,
                        onPickWallpaper: pickCustomWallpaper
                    )
                    .disabled(model.isCropping || model.isCommitting)

                    actionFooter
                        .background(.bar)
                }
                .inspectorColumnWidth(
                    min: AnnotationEditorInspector.columnMinimumWidth,
                    ideal: AnnotationEditorInspector.columnIdealWidth,
                    max: InspectorMetrics.columnMaxWidth
                )
            }
    }

    private var copyAndFinishToolbarButton: some View {
        Button(action: copyAndFinishEditing) {
            Label("Copy & Close", systemImage: "doc.on.doc")
                .labelStyle(.iconOnly)
        }
        .disabled(isBusy || model.isCropping || model.sourceURL == nil)
        .help("Copy to clipboard and close (⌘C)")
    }

    @ViewBuilder
    private var toolbarActions: some View {
        if !isInspectorPresented {
            finishingToolbarActions
        }

        Button(action: saveEdits) {
            Label(saveFlash ? "Saved" : "Save", systemImage: saveFlash ? "checkmark" : "square.and.arrow.down")
                .labelStyle(.iconOnly)
                .contentTransition(.symbolEffect(.replace.downUp))
        }
        .keyboardShortcut("s", modifiers: .command)
        .disabled((!model.hasUnsavedChanges && !saveFlash) || isBusy || model.isCropping)
        .help(model.hasUnsavedChanges ? "Save annotations (⌘S)" : "All changes saved")
        .motion(.morphQuick, value: saveFlash)

        Button {
            clearInspectorFocus()
            withAnimation(.morphIfAllowed) { isInspectorPresented.toggle() }
        } label: {
            Image(systemName: "sidebar.right")
        }
        .help(isInspectorPresented ? "Hide Inspector" : "Show Inspector")
    }

    @ViewBuilder
    private var finishingToolbarActions: some View {
        let isDisabled = isBusy || model.isCropping

        if CloudUploader.shared.isConfigured {
            Button {
                isToolbarShareOptionsPresented = true
            } label: {
                Label(
                    didCopyLink ? "Link Copied" : "Share",
                    systemImage: didCopyLink ? "checkmark" : isUploading ? "arrow.up.circle" : "link"
                )
                .labelStyle(.iconOnly)
                .contentTransition(.symbolEffect(.replace.downUp))
            }
            .disabled(isDisabled)
            .help(isUploading ? "Uploading…" : "Share a link")
            .popover(isPresented: $isToolbarShareOptionsPresented, arrowEdge: .bottom) {
                CloudUploadOptionsPopover(
                    suggestedTitle: model.sourceURL?.deletingPathExtension().lastPathComponent ?? "",
                    onConfirm: uploadAnnotation
                )
            }
        }

        Button(action: saveAs) {
            Label("Save a Copy As…", systemImage: "square.and.arrow.down.on.square")
                .labelStyle(.iconOnly)
        }
        .disabled(isDisabled)
        .help("Save a Copy As…")

        Button(action: finishEditing) {
            Text(isFinishing ? "Saving…" : "Done")
        }
        .disabled(isDisabled)
        .help("Save and close")
    }

    private var actionFooter: some View {
        AnnotationActionFooter(
            canShare: CloudUploader.shared.isConfigured,
            isUploading: isUploading,
            didCopyLink: didCopyLink,
            isFinishing: isFinishing,
            isBusy: isBusy || model.isCropping,
            suggestedTitle: model.sourceURL?.deletingPathExtension().lastPathComponent ?? "",
            onUpload: uploadAnnotation,
            onSaveAs: saveAs,
            onDone: finishEditing
        )
    }

    private func enterCrop() {
        clearInspectorFocus()
        withAnimation(.canvasMoveIfAllowed) { model.beginCropping() }
    }

    private func exitCrop() {
        clearInspectorFocus()
        withAnimation(.canvasMoveIfAllowed) { model.cancelCrop() }
    }

    private func applyCropAction() {
        clearInspectorFocus()
        model.applyCrop()
    }

    private var mainContent: some View {
        ZStack {
            AnnotationEditorBackground()

            if let previewImage = model.previewImage, model.imageSize != .zero {
                AnnotationCanvas(
                    model: model,
                    image: previewImage,
                    onEditorInteraction: focusCanvas
                )
            } else if let errorMessage = model.errorMessage {
                AnnotationLoadFailureView(message: errorMessage, onClose: closeAfterLoadFailure)
            } else {
                ProgressView()
                    .controlSize(.large)
            }
        }
        .frame(minWidth: 780, minHeight: 580)
        .clipped()
        .overlay(alignment: .bottom) {
            if hasImage {
                bottomChrome
            }
        }
        .motion(.canvasMove, value: isInspectorPresented)
    }

    private var hasImage: Bool {
        model.previewImage != nil && model.imageSize != .zero
    }

    private var bottomChrome: some View {
        VStack(spacing: Space.ml) {
            if let message = toastMessage {
                InterfaceToast(
                    message.text,
                    systemImage: message.isError ? "exclamationmark.triangle.fill" : "sparkles",
                    tone: message.isError ? .failure : .neutral
                )
                .id(message.text)
                .onTapGesture(perform: clearToast)
                .help("Click to dismiss")
                .transition(.rise)
            }

            HStack(spacing: Space.m) {
                ZStack {
                    if model.isCropping {
                        GlassCropBar(
                            aspect: model.cropAspect,
                            onAspectChange: { aspect in
                                clearInspectorFocus()
                                withAnimation(.canvasMoveIfAllowed) { model.setCropAspect(aspect) }
                            },
                            onReset: {
                                clearInspectorFocus()
                                withAnimation(.canvasMoveIfAllowed) { model.resetCrop() }
                            },
                            onCancel: exitCrop,
                            onApply: applyCropAction
                        )
                        .transition(.opacity)
                    } else {
                        AnnotationToolDock(
                            model: model,
                            onEditorAction: clearInspectorFocus,
                            canCrop: !isBusy,
                            onCrop: enterCrop
                        )
                        .transition(.opacity)
                    }
                }
                .motion(.morphQuick, value: model.isCropping)

                Spacer(minLength: Space.m)

                if model.isCropping {
                    CropResolutionBadge(size: model.cropPixelSize)
                        .transition(.opacity)
                }
                if model.isPreviewDownscaled {
                    LowResolutionPreviewNotice()
                }
                AnnotationZoomControl(model: model)
            }
            .frame(height: AnnotationToolDock.height)
            .padding(.horizontal, Space.xl)
        }
        .padding(.bottom, AnnotationToolDock.bottomPadding)
        .motion(.morph, value: toastMessage?.text)
        .task(id: toastMessage?.text) {
            guard let message = toastMessage else { return }
            try? await Task.sleep(for: .seconds(message.isError ? 5 : 2.6))
            guard !Task.isCancelled else { return }
            clearToast()
        }
    }

    private func clearToast() {
        withAnimation(.morphIfAllowed) {
            if model.errorMessage != nil, model.previewImage != nil {
                model.errorMessage = nil
            } else {
                model.smartRedactionMessage = nil
            }
        }
    }

    private var toastMessage: (text: String, isError: Bool)? {
        if let error = model.errorMessage, model.previewImage != nil { return (error, true) }
        if let message = model.smartRedactionMessage { return (message, false) }
        return nil
    }

    private func closeAfterLoadFailure() {
        model.releaseEditorResources()
        dismissWindow()
    }

    private func saveAs() {
        clearInspectorFocus()
        guard !isBusy, let sourceURL = model.sourceURL else { return }
        let baseURL = model.baseImageURL ?? sourceURL

        let panel = NSSavePanel()
        panel.allowedContentTypes = [ScreenshotFileActions.exportContentType]
        panel.nameFieldStringValue = ScreenshotFileActions.exportFileName(for: sourceURL)
        panel.canCreateDirectories = true
        panel.title = "Save Annotated Screenshot"

        panel.begin { response in
            guard response == .OK, let destinationURL = panel.url else { return }

            Task {
                do {
                    try await AnnotationRenderer.renderInBackground(
                        sourceURL: baseURL,
                        shapes: model.shapes,
                        backgroundSettings: model.backgroundSettings,
                        destinationURL: destinationURL,
                        contentType: ScreenshotFileActions.exportContentType
                    )
                } catch {
                    model.errorMessage = "Failed to save annotation: \(error.localizedDescription)"
                }
            }
        }
    }

    private func pickCustomWallpaper() {
        clearInspectorFocus()
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.title = "Choose Background Wallpaper"

        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            let wallpaper = AnnotationCustomWallpaper(url: url)
            wallpaperStore.addRecentWallpaper(url)
            model.backgroundSettings.customWallpaper = wallpaper
            model.backgroundSettings.style = .customWallpaper(wallpaper)
        }
    }

    private func uploadAnnotation(options: CloudUploadOptions) {
        clearInspectorFocus()
        guard model.sourceURL != nil, !isBusy else { return }

        isUploading = true
        Task {
            defer { isUploading = false }
            do {
                guard let sourceURL = model.sourceURL else { return }
                let resultURL = try await model.commitEdits() ?? sourceURL

                _ = CaptureShelf.shared.applyAnnotation(
                    originalURL: sourceURL,
                    historyURL: resultURL
                )

                let result = try await CloudUploader.shared.upload(
                    itemID: UUID(),
                    fileURL: resultURL,
                    title: options.trimmedTitleOrNil,
                    socialEnabled: options.socialEnabled, password: options.password
                )
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(result.url, forType: .string)
                ScreenshotHistoryStore.shared.setCloudURL(for: resultURL, cloudURL: result.url)
                withAnimation(.morphQuickIfAllowed) { didCopyLink = true }
            } catch {
                model.errorMessage = "Upload failed: \(error.localizedDescription)"
            }
        }
    }

    private func saveEdits() {
        clearInspectorFocus()
        guard model.sourceURL != nil, model.hasUnsavedChanges, !isBusy else { return }

        isSaving = true
        Task {
            defer { isSaving = false }
            do {
                guard let sourceURL = model.sourceURL,
                      let resultURL = try await model.commitEdits() else { return }
                _ = CaptureShelf.shared.applyAnnotation(
                    originalURL: sourceURL,
                    historyURL: resultURL
                )
                saveFlash = true
                try? await Task.sleep(for: .seconds(1.4))
                saveFlash = false
            } catch {
                model.errorMessage = "Failed to save annotation: \(error.localizedDescription)"
            }
        }
    }

    private func copyAndFinishEditing() {
        clearInspectorFocus()
        guard let sourceURL = model.sourceURL else {
            model.releaseEditorResources()
            dismissWindow()
            return
        }

        guard !isBusy, !model.isCropping else { return }

        isFinishing = true
        Task {
            do {
                let committedURL = try await model.commitEdits()
                guard !model.hasUnsavedChanges else {
                    isFinishing = false
                    return
                }
                let finalURL = committedURL ?? sourceURL
                try ScreenshotFileActions.copyImageToClipboard(from: finalURL)
                CaptureShelf.shared.dismissMatching(urls: [sourceURL, finalURL])
                model.releaseEditorResources()
                dismissWindow()
            } catch {
                isFinishing = false
                model.errorMessage = "Failed to copy annotation: \(error.localizedDescription)"
            }
        }
    }

    private func finishEditing() {
        clearInspectorFocus()
        guard let sourceURL = model.sourceURL else {
            model.releaseEditorResources()
            dismissWindow()
            return
        }

        guard !isBusy else { return }

        isFinishing = true
        Task {
            do {
                if let resultURL = try await model.commitEdits() {
                    let updatedExistingPreview = CaptureShelf.shared.applyAnnotation(
                        originalURL: sourceURL,
                        historyURL: resultURL,
                        addsIfMissing: true
                    )
                    if !updatedExistingPreview {
                        CaptureShelfPresenter.shared.show(displayID: nil)
                    }
                }
                guard !model.hasUnsavedChanges else {
                    isFinishing = false
                    return
                }
                model.releaseEditorResources()
                dismissWindow()
            } catch {
                isFinishing = false
                model.errorMessage = "Failed to finish annotation: \(error.localizedDescription)"
            }
        }
    }

    private func configureCloseGuard() {
        closeGuard.canClose = { [weak model] in model?.isCommitting != true }
        closeGuard.hasUnsavedChanges = { [weak model] in model?.hasUnsavedChanges ?? false }
        closeGuard.offersDelete = { false }
        closeGuard.protectsUnsavedChangesAtTermination = true
        closeGuard.projectName = { [weak model] in model?.sourceURL?.lastPathComponent ?? "this screenshot" }
        closeGuard.onDecision = { [weak model] decision, done in
            guard let model else { return }
            switch decision {
            case .save:
                Task {
                    do {
                        if let sourceURL = model.sourceURL,
                           let resultURL = try await model.commitEdits() {
                            _ = CaptureShelf.shared.applyAnnotation(
                                originalURL: sourceURL,
                                historyURL: resultURL
                            )
                        }
                        guard !model.hasUnsavedChanges else { return }
                        model.releaseEditorResources()
                        done()
                    } catch {
                        model.errorMessage = "Failed to save annotation: \(error.localizedDescription)"
                    }
                }
            case .discard:
                model.releaseEditorResources()
                done()
            case .delete, .cancel:
                break
            }
        }
    }

    private func clearInspectorFocus() {
        focusedField = nil
    }

    private func focusCanvas() {
        clearInspectorFocus()
        canvasFocusRequest += 1
    }
}

private struct AnnotationLoadFailureView: View {
    let message: String
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: Space.l) {
            Image(systemName: "exclamationmark.triangle")
                .font(.dsDisplay)
                .foregroundStyle(Palette.secondaryLabel)

            Text(message)
                .font(.dsBody)
                .foregroundStyle(Palette.label)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 360)

            Button("Close", action: onClose)
                .buttonStyle(.interfaceAction)
                .keyboardShortcut(.cancelAction)
        }
        .padding(Space.xxxl)
    }
}
