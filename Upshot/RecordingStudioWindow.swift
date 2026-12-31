import AppKit
import AVFoundation
import SwiftUI
import UniformTypeIdentifiers

struct RecordingStudioWindow: View {
    @Binding var url: URL?

    @State private var model: RecordingStudioModel?

    private var finalizationState: RecordingStudioFinalization.State? {
        RecordingStudioFinalization.shared.state(for: url)
    }

    private var readyURL: URL? {
        switch finalizationState {
        case .finishing, .failed: nil
        case .ready(let readyURL): readyURL
        case nil: url
        }
    }

    var body: some View {
        Group {
            if case .failed(let message) = finalizationState {
                ContentUnavailableView(
                    "Couldn't open recording",
                    systemImage: "exclamationmark.triangle",
                    description: Text(message)
                )
                .frame(minWidth: 900, minHeight: 600)
            } else if let model {
                RecordingStudioContent(model: model)
            } else if finalizationState == .finishing {
                ProgressView("Finishing recording…")
                    .frame(minWidth: 900, minHeight: 600)
            } else {
                ProgressView()
                    .frame(minWidth: 900, minHeight: 600)
            }
        }
        .modifier(CaptureLibraryEditorRegistration(url: url))
        .task(id: readyURL) {
            model?.teardown()
            model = nil
            guard let url = readyURL else { return }
            AgentProjects.shared.releaseAgentModel(for: url)
            let newModel = RecordingStudioModel(url: url)
            model = newModel
            await newModel.load()
            guard !Task.isCancelled else {
                newModel.teardown()
                return
            }
            if model === newModel, newModel.isLoaded {
                CaptureShelf.shared.dismissVideo(for: newModel.sessionURL)
            }
        }
        .onDisappear {
            model?.teardown()
            model = nil
        }
    }
}

struct RecordingStudioContent: View {
    @Bindable var model: RecordingStudioModel
    @State private var isInspectorPresented = true
    @State private var page: StudioInspectorPage = StudioInspectorPage.renderInitialPage
    @State private var closeGuard = EditorCloseGuard()

    var body: some View {
        VStack(spacing: 0) {
            if let loadError = model.loadError {
                ContentUnavailableView(
                    "Couldn't open recording",
                    systemImage: "exclamationmark.triangle",
                    description: Text(loadError)
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                HStack(spacing: 0) {
                    StudioToolRail(
                        pages: StudioInspectorPage.available(for: model),
                        highlightedPage: isInspectorPresented
                            ? StudioInspectorPage.highlightedPage(for: model, current: page)
                            : nil,
                        onSelect: select
                    )
                    columnDivider
                    if isInspectorPresented {
                        StudioInspector(model: model, page: $page)
                            .frame(width: InspectorMetrics.columnIdealWidth)
                            .transition(.move(edge: .leading).combined(with: .opacity))
                        columnDivider
                    }
                    stage
                }
                .clipped()
                StudioTimelineDock(model: model)
            }
        }
        .frame(minWidth: 980, minHeight: 720)
        .toolbarBackgroundVisibility(.visible, for: .windowToolbar)
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    withAnimation(.morphIfAllowed) {
                        model.beginVideoCrop()
                    }
                } label: {
                    Label("Crop", systemImage: "crop")
                        .labelStyle(.titleAndIcon)
                }
                .disabled(!model.isLoaded || model.isCroppingVideo || model.exportState.isExporting)
                .help("Crop the finished video canvas")

                if model.isProject {
                    saveButton
                }

                Button {
                    withAnimation(.morphIfAllowed) {
                        isInspectorPresented.toggle()
                    }
                } label: {
                    Image(systemName: "sidebar.left")
                }
                .help(isInspectorPresented ? "Hide Inspector" : "Show Inspector")
            }
        }
        .onCommand(#selector(NSDocument.saveAs(_:))) { model.saveProjectAs() }
        .navigationTitle(windowTitle)
        .navigationSubtitle(windowSubtitle)
        .onWindowChange { window in
            guard let window else {
                closeGuard.detach()
                return
            }
            configureCloseGuard()
            closeGuard.attach(to: window)
            closeGuard.refreshDocumentEdited()
        }
        .onChange(of: model.hasUnsavedChanges) {
            closeGuard.refreshDocumentEdited()
        }
        .onDeleteCommand {
            withAnimation(.morphIfAllowed) {
                if let arrowID = model.selectedArrowID {
                    model.removeArrow(id: arrowID)
                } else if let textID = model.selectedTextID {
                    model.removeText(id: textID)
                } else if let imageID = model.selectedImageID {
                    model.removeImage(id: imageID)
                } else if let audioClipID = model.selectedAudioClipID {
                    model.removeAudioClip(id: audioClipID)
                } else if let redactionID = model.selectedRedactionID {
                    model.removeRedaction(id: redactionID)
                } else if let selectedCueID = model.selectedCueID {
                    model.removeZoomCue(id: selectedCueID)
                } else if let selectedLayoutCueID = model.selectedLayoutCueID {
                    model.removeLayoutCue(id: selectedLayoutCueID)
                } else if model.selectedClipID != nil {
                    model.deleteSelectedClip()
                }
            }
        }
        .onAppear {
            AppActivationPolicy.enter(hidePreview: true)
        }
        .onDisappear {
            closeGuard.detach()
            AppActivationPolicy.leave(restorePreview: true)
        }
    }

    private var stage: some View {
        StudioCanvas(model: model, bottomReserve: floatsChrome ? 72 : 0)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(AnnotationEditorBackground())
            .overlay(alignment: .bottom) {
                if model.isCroppingVideo {
                    GlassCropBar(
                        aspect: model.videoCropAspect,
                        onAspectChange: { aspect in
                            withAnimation(.morphIfAllowed) { model.setVideoCropAspect(aspect) }
                        },
                        onReset: {
                            withAnimation(.morphIfAllowed) { model.resetVideoCrop() }
                        },
                        onCancel: {
                            withAnimation(.morphIfAllowed) { model.cancelVideoCrop() }
                        },
                        onApply: {
                            withAnimation(.morphIfAllowed) { model.applyVideoCrop() }
                        },
                        resetHelp: "Reset the selection to the whole video"
                    )
                    .padding(.bottom, 18)
                    .transition(.rise)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if !isInspectorPresented, !model.isCroppingVideo {
                    StudioActionFooter(model: model, showsStatus: false)
                        .frame(width: 300)
                        .padding(.trailing, 6)
                        .transition(.rise)
                }
            }
            .motion(.morph, value: model.isCroppingVideo)
            .motion(.morph, value: isInspectorPresented)
    }

    private var columnDivider: some View {
        Rectangle()
            .fill(Palette.hairline)
            .frame(width: 1)
    }

    private func select(_ selected: StudioInspectorPage) {
        model.clearTimelineSelection()
        withAnimation(.morphIfAllowed) {
            page = selected
            isInspectorPresented = true
        }
    }

    private var floatsChrome: Bool {
        model.isCroppingVideo || !isInspectorPresented
    }

    private var saveButton: some View {
        Button {
            model.saveProject()
        } label: {
            Label(
                model.saveFlash ? "Saved" : "Save",
                systemImage: model.saveFlash ? "checkmark" : "square.and.arrow.down"
            )
            .labelStyle(.iconOnly)
            .contentTransition(.symbolEffect(.replace.downUp))
        }
        .keyboardShortcut("s", modifiers: .command)
        .disabled(!model.hasUnsavedChanges && !model.saveFlash)
        .contextMenu {
            Button("Save As…") { model.saveProjectAs() }
                .keyboardShortcut("s", modifiers: [.command, .shift])
        }
        .help(model.hasUnsavedChanges ? "Save this project (⌘S)" : "All changes saved")
        .motion(.morphQuick, value: model.saveFlash)
    }

    private var windowTitle: String {
        let name = Self.friendlyTitle(for: model.projectDisplayName)
        return model.hasUnsavedChanges ? "\(name) - Edited" : name
    }

    private var windowSubtitle: String {
        guard model.isLoaded else { return "" }
        let total = Int(model.duration.rounded())
        let clock = String(format: "%d:%02d", total / 60, total % 60)
        let size = model.videoSize
        return "\(clock) · \(Int(size.width))×\(Int(size.height))"
    }

    private static func friendlyTitle(for name: String) -> String {
        let parts = name.split(separator: "_")
        guard parts.count >= 2, parts[0] == "Upshot" else { return name }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd-HH-mm-ss"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        guard let date = formatter.date(from: String(parts[1])) else { return name }
        return "Recording · \(date.formatted(date: .abbreviated, time: .shortened))"
    }

    private func configureCloseGuard() {
        closeGuard.hasUnsavedChanges = { [weak model] in model?.hasUnsavedChanges ?? false }
        closeGuard.offersDelete = { [weak model] in model?.hasNeverBeenSaved ?? false }
        closeGuard.projectName = { [weak model] in model?.projectDisplayName ?? "this recording" }
        closeGuard.onDecision = { [weak model] decision, done in
            guard let model else { return }
            switch decision {
            case .save:
                if model.saveProject() { done() }
            case .discard:
                Task {
                    await model.discardChanges()
                    done()
                }
            case .delete:
                model.deleteProject()
                done()
            case .cancel:
                break
            }
        }
    }
}

private struct StudioCanvas: View {
    @Bindable var model: RecordingStudioModel
    var bottomReserve: CGFloat = 0

    private struct PlaybackFlash: Equatable {
        let id = UUID()
        let systemImage: String
    }

    @State private var playbackFlash: PlaybackFlash?
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        GeometryReader { proxy in
            let available = CGSize(
                width: max(proxy.size.width - 68, 100),
                height: max(proxy.size.height - 56 - bottomReserve, 100)
            )
            let canvasSize = Self.aspectFit(model.previewCanvasSize, into: available)
            let cropEditingLayout = RecordingStudioLayout.make(
                canvasSize: canvasSize,
                style: model.style,
                usesUniformPadding: model.exportAspect == .original,
                contentAspect: model.sourceVideoAspect,
                contentMode: .fit
            )

            ZStack(alignment: .topLeading) {
                StudioCanvasComposition(
                    model: model,
                    canvasSize: canvasSize,
                    isEditingVideoCrop: model.isCroppingVideo
                )
                .contentShape(Rectangle())
                .gesture(
                    TapGesture().onEnded(togglePlayback),
                    including: model.isCroppingVideo ? .subviews : .all
                )

                if model.isCroppingVideo {
                    VideoCropOverlay(
                        model: model,
                        canvasSize: canvasSize,
                        videoFrame: cropEditingLayout.cardRect
                    )

                    CropResolutionBadge(size: model.videoCropPixelSize)
                        .padding(12)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                        .allowsHitTesting(false)
                } else if let skimTime {
                    StudioSkimBadge(time: skimTime)
                        .padding(10)
                        .allowsHitTesting(false)
                        .transition(.blurPop)
                }

                if let playbackFlash {
                    StudioPlaybackFlashView(systemImage: playbackFlash.systemImage)
                        .frame(width: canvasSize.width, height: canvasSize.height)
                        .id(playbackFlash.id)
                        .allowsHitTesting(false)
                        .transition(.blurPop)
                }
            }
            .coordinateSpace(name: VideoCropOverlay.coordinateSpaceName)
            .frame(width: canvasSize.width, height: canvasSize.height)
            .clipped()
            .overlay {
                Rectangle()
                    .strokeBorder(canvasEdge, lineWidth: 0.5)
                    .allowsHitTesting(false)
            }
            .background {
                Rectangle()
                    .fill(Color.black)
                    .shadow(color: .black.opacity(colorScheme == .dark ? 0.45 : 0.16), radius: 14, y: 5)
            }
            .motion(.morphQuick, value: skimTime == nil)
            .position(x: proxy.size.width / 2, y: (proxy.size.height - bottomReserve) / 2)
        }
    }

    private var skimTime: TimeInterval? {
        guard !model.isPlaying,
              let hover = model.hoverPreviewTime,
              abs(hover - model.currentTime) > 0.05 else { return nil }
        return hover
    }

    private var canvasEdge: Color {
        colorScheme == .dark ? Color.white.opacity(0.12) : Color.black.opacity(0.12)
    }

    private func togglePlayback() {
        guard model.isLoaded else { return }
        model.togglePlayback()
        let flash = PlaybackFlash(systemImage: model.isPlaying ? "play.fill" : "pause.fill")
        withAnimation(.morphQuickIfAllowed) {
            playbackFlash = flash
        }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(560))
            guard playbackFlash == flash else { return }
            withAnimation(.easeOut(duration: 0.3)) {
                playbackFlash = nil
            }
        }
    }

    private static func aspectFit(_ size: CGSize, into bounds: CGSize) -> CGSize {
        guard size.width > 0, size.height > 0 else { return bounds }
        let scale = min(bounds.width / size.width, bounds.height / size.height)
        return CGSize(width: size.width * scale, height: size.height * scale)
    }
}

private struct StudioCanvasBadge: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .medium).monospacedDigit())
            .foregroundStyle(.white)
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(Capsule().fill(Color.black.opacity(0.62)))
    }
}

private struct StudioSkimBadge: View {
    let time: TimeInterval

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "eye")
                .font(.system(size: 10, weight: .semibold))
            Text(studioPreciseTimecode(time))
                .font(.system(size: 11, weight: .semibold).monospacedDigit())
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 10)
        .frame(height: 24)
        .glassEffect(.clear.tint(.black.opacity(0.25)), in: .capsule)
    }
}

private struct StudioPlaybackFlashView: View {
    let systemImage: String

    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: 22, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: 60, height: 60)
            .glassEffect(.clear.tint(.black.opacity(0.2)), in: .circle)
    }
}

private struct StudioCanvasComposition: View {
    @Bindable var model: RecordingStudioModel
    let canvasSize: CGSize
    let isEditingVideoCrop: Bool

    private struct LayoutMorph: Equatable {
        let id = UUID()
        let from: RecordingCameraLayoutFrame
        let fromViewport: ViewportFrame
        let start: Date
    }

    private final class ShownViewport {
        private(set) var frame = ViewportFrame.identity

        func show(_ frame: ViewportFrame) -> ViewportFrame {
            self.frame = frame
            return frame
        }
    }

    private static let editMorphDuration: TimeInterval = 0.45

    @State private var layoutMorph: LayoutMorph?
    @State private var shownTimeline: RecordingCameraLayoutTimeline?
    @State private var shownViewport = ShownViewport()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var baseLayout: RecordingStudioLayout {
        RecordingStudioLayout.make(
            canvasSize: canvasSize,
            style: model.style,
            usesUniformPadding: model.exportAspect == .original,
            contentAspect: isEditingVideoCrop ? model.sourceVideoAspect : model.previewContentAspect,
            contentMode: isEditingVideoCrop ? .fit : model.previewContentMode,
            contentCropRect: isEditingVideoCrop ? CropGeometry.unit : model.videoCropRect
        )
    }

    private var resolver: RecordingCameraLayoutResolver {
        RecordingCameraLayoutResolver(
            base: baseLayout, style: model.style, showsCamera: model.showsCameraLayer,
            cameraAspect: model.cameraVideoAspect
        )
    }

    private func targetFrame(
        _ resolver: RecordingCameraLayoutResolver,
        timeline: RecordingCameraLayoutTimeline
    ) -> RecordingCameraLayoutFrame {
        if !isEditingVideoCrop, timeline == model.cameraLayoutTimeline,
           let frame = model.motionTimeline.layoutFrame(at: model.displayTime, canvasSize: canvasSize) {
            return frame
        }
        return isEditingVideoCrop
            ? resolver.frame(for: .screenOnly)
            : resolver.frame(
                for: timeline.state(at: model.displayTime),
                zoomProgress: model.zoomProgress(at: model.displayTime),
                magnification: model.previewViewportFrame(at: model.displayTime).magnification
            )
    }

    var body: some View {
        let resolver = resolver

        TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: !model.isPlaying && layoutMorph == nil)) { context in
            let target = targetFrame(resolver, timeline: shownTimeline ?? model.cameraLayoutTimeline)
            let progress = layoutMorph.map { morph in
                CGFloat(RecordingCameraLayoutTimeline.ease(
                    context.date.timeIntervalSince(morph.start) / Self.editMorphDuration
                ))
            } ?? 1
            let frame = layoutMorph.map { morph in
                RecordingCameraLayoutFrame.interpolate(morph.from, target, progress: progress)
            } ?? target
            let layout = resolver.base.applying(frame)
            let zoomTarget = zoomTargetCue
            let viewport = isEditingVideoCrop || zoomTarget != nil
                ? ViewportFrame.identity
                : model.previewViewportFrame(at: model.displayTime)
            let isEditPending = shownTimeline != nil && shownTimeline != model.cameraLayoutTimeline
            let state = shownViewport.show(
                isEditPending
                    ? shownViewport.frame
                    : layoutMorph.map { $0.fromViewport.blended(to: viewport, progress) } ?? viewport
            )

            ZStack {
                StudioBackgroundView(
                    style: model.style.resolvedBackground(canvasSize: canvasSize, preview: model.previewBackground),
                    backgroundBlur: model.style.backgroundBlur,
                    canvasSize: canvasSize,
                    time: model.displayTime,
                    isPlaying: model.isPlaying
                )
                    .frame(width: canvasSize.width, height: canvasSize.height)
                    .clipped()

                screenCard(layout: layout, state: state)
                    .opacity(layout.screenOpacity)

                if model.showsCameraLayer, layout.bubbleRect.width > 0, layout.cameraOpacity > 0.001 {
                    let settled = model.cameraLayoutTimeline.state(at: model.displayTime).settledLayout
                    StudioCameraBubble(
                        model: model,
                        layout: layout,
                        isMovable: !isEditingVideoCrop && !model.isPlaying && frame == target
                            && settled?.kind == .pictureInPicture,
                        destination: { dropped in
                            var moved = settled ?? model.style.camera.layout
                            moved.setPosition(resolver.position(for: dropped))
                            let destination = resolver.frame(
                                for: moved,
                                zoomProgress: model.zoomProgress(at: model.displayTime),
                                magnification: model.previewViewportFrame(at: model.displayTime).magnification
                            )
                            return (destination.cameraRect, destination.cameraCornerRadius)
                        },
                        onDrop: { dropped in
                            dropCamera(at: dropped, from: frame)
                        }
                    )
                    .opacity(layout.cameraOpacity)
                }

                if !isEditingVideoCrop {
                    let texts = model.texts(atEditorTime: model.displayTime)
                    let images = overlayImages
                    let arrows = model.arrows(atEditorTime: model.displayTime)
                    if !texts.isEmpty || !images.isEmpty || !arrows.isEmpty {
                        StudioCanvasOverlayLayer(
                            images: images,
                            texts: texts,
                            arrows: arrows,
                            placement: RecordingOverlayPlacement(layout: layout, viewport: state),
                            sourceTime: model.sourceTime(atEditorTime: model.displayTime),
                            canvasSize: canvasSize
                        )
                    }
                }

                if model.showsSubtitles, model.hasSubtitles {
                    StudioSubtitleBarView(
                        model: model,
                        text: model.subtitleText(at: model.displayTime) ?? "",
                        karaokeLine: model.subtitleKaraokeLine(at: model.displayTime),
                        style: model.subtitleStyle,
                        canvasSize: canvasSize
                    )
                }

                if let zoomTarget, layout.screenOpacity > 0.5 {
                    StudioZoomTargetOverlay(
                        model: model,
                        cue: zoomTarget,
                        layout: layout,
                        canvasSize: canvasSize
                    )
                }

                if !isEditingVideoCrop, !model.isPlaying {
                    if layout.screenOpacity > 0.5 {
                        let regions = model.redactions(atEditorTime: model.displayTime)
                        if !regions.isEmpty {
                            StudioRedactionEditingLayer(
                                model: model,
                                redactions: regions,
                                pictureRect: layout.frameRect(for: state),
                                canvasSize: canvasSize
                            )
                        }
                    }
                    let arrows = model.arrows(atEditorTime: model.displayTime)
                    if !arrows.isEmpty, layout.screenOpacity > 0.5 {
                        StudioArrowEditingLayer(
                            model: model, arrows: arrows,
                            placement: RecordingOverlayPlacement(layout: layout, viewport: state), canvasSize: canvasSize
                        )
                    }
                    let images = model.images(atEditorTime: model.displayTime)

                    if !images.isEmpty {
                        StudioImageEditingLayer(model: model, images: images, placement: RecordingOverlayPlacement(layout: layout, viewport: state), canvasSize: canvasSize)
                    }
                    let texts = model.texts(atEditorTime: model.displayTime)
                    if !texts.isEmpty {
                        StudioTextEditingLayer(model: model, texts: texts, placement: RecordingOverlayPlacement(layout: layout, viewport: state), canvasSize: canvasSize)
                    }
                }
            }
            .frame(width: canvasSize.width, height: canvasSize.height)
            .transaction { $0.animation = nil }
        }
        .frame(width: canvasSize.width, height: canvasSize.height)
        .onAppear { shownTimeline = model.cameraLayoutTimeline }
        .onChange(of: model.cameraLayoutTimeline) { old, new in
            shownTimeline = new
            morphFromEdit(previous: targetFrame(resolver, timeline: old), resolver: resolver)
        }
        .onChange(of: model.showsCameraLayer) { old, _ in
            let previous = RecordingCameraLayoutResolver(
                base: resolver.base, style: model.style, showsCamera: old, cameraAspect: model.cameraVideoAspect
            )
            morphFromEdit(previous: targetFrame(previous, timeline: model.cameraLayoutTimeline), resolver: resolver)
        }
    }

    private func dropCamera(at dropped: CGRect, from frame: RecordingCameraLayoutFrame) {
        if !reduceMotion {
            var from = frame
            from.cameraRect = dropped
            startMorph(from: from)
        }
        let point = resolver.position(for: dropped)
        model.editLayout(atEditorTime: model.displayTime, actionName: "Move Camera") { $0.setPosition(point) }
        AppLog.event("recording", "camera_bubble_dragged", fields: ["x": String(Double(point.x)), "y": String(Double(point.y))])
    }

    private func startMorph(from: RecordingCameraLayoutFrame) {
        let morph = LayoutMorph(from: from, fromViewport: shownViewport.frame, start: Date())
        layoutMorph = morph
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(Self.editMorphDuration))
            if layoutMorph == morph { layoutMorph = nil }
        }
    }

    private func morphFromEdit(previous: RecordingCameraLayoutFrame, resolver: RecordingCameraLayoutResolver) {
        guard !model.isPlaying, !reduceMotion else { return }
        let now = Date()
        let from = layoutMorph.map { morph in
            RecordingCameraLayoutFrame.interpolate(
                morph.from,
                previous,
                progress: CGFloat(RecordingCameraLayoutTimeline.ease(
                    now.timeIntervalSince(morph.start) / Self.editMorphDuration
                ))
            )
        } ?? previous
        guard from != targetFrame(resolver, timeline: model.cameraLayoutTimeline) else { return }
        startMorph(from: from)
    }

    private func screenVideo(layout: RecordingStudioLayout, state: ViewportFrame) -> some View {
        StudioPlayerLayerView(player: model.screenPlayer, gravity: .resize)
            .frame(
                width: layout.contentFillSize.width,
                height: layout.contentFillSize.height
            )
            .scaleEffect(state.magnification)
            .offset(
                x: (0.5 - state.anchor.x) * state.magnification * layout.contentFillSize.width,
                y: (0.5 - state.anchor.y) * state.magnification * layout.contentFillSize.height
            )
            .frame(width: layout.cardRect.width, height: layout.cardRect.height)
    }

    @ViewBuilder
    private func screenCursor(layout: RecordingStudioLayout, state: ViewportFrame) -> some View {
        if let pointer = model.pointerFrame(at: model.displayTime) {
            StudioCursorOverlay(
                pointer: pointer,
                artwork: model.artwork(id: pointer.artworkID),
                state: state,
                cardSize: layout.cardRect.size,
                contentSize: layout.contentFillSize,
                cursorScale: model.style.cursorScale,
                showsClickEffect: model.showsPressEffects,
                clickEffectSettings: model.clickEffectSettings
            )
        }
    }

    private func screenCard(layout: RecordingStudioLayout, state: ViewportFrame) -> some View {
        screenVideo(layout: layout, state: state)
            .overlay {
                StudioScreenMotionBlurPreview(
                    player: model.screenPlayer,
                    drawRect: layout.frameRect(for: state),
                    cardRect: layout.cardRect,
                    canvasSize: canvasSize,
                    time: model.displayTime,
                    isPlaying: model.isPlaying && !isEditingVideoCrop && zoomTargetCue == nil,
                    shutterFraction: (model.exportDeliveryOptions.motionBlurLevel
                        ?? (model.exportSettings.effectiveMotionBlurEnabled ? .high : .off)).shutterFraction
                )
                .allowsHitTesting(false)
            }
            .overlay { screenCursor(layout: layout, state: state) }
            .overlay {
                if !isEditingVideoCrop, zoomTargetCue == nil,
                   let loupe = model.motionTimeline.loupe(at: model.displayTime) {
                    let magnified = loupe.viewport(from: state)
                    let circle = loupe.circle(in: layout.cardRect, drawRect: layout.frameRect(for: state))
                        .offsetBy(dx: -layout.cardRect.minX, dy: -layout.cardRect.minY)
                    screenVideo(layout: layout, state: magnified)
                        .overlay { screenCursor(layout: layout, state: magnified) }
                        .clipShape(Path(ellipseIn: circle))
                        .allowsHitTesting(false)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: layout.cardCornerRadius, style: .continuous))
            .overlay {
                if let caption = model.keystrokeCaption(at: model.displayTime) {
                    RecordingStyledKeystrokeCaptionView(
                        caption: caption,
                        appearance: model.exportAppearance.keystrokes,
                        fallbackPlacement: model.keystrokePlacement,
                        cardSize: layout.cardRect.size
                    )
                }
            }
            .overlay {
                if let badge = model.speedBadge(at: model.displayTime) {
                    StudioSpeedBadgeView(
                        badge: badge,
                        placement: model.speedBadgePlacement,
                        cardSize: layout.cardRect.size
                    )
                }
            }
            .modifier(RecordingStudioFrameShadowModifier(style: model.style, canvasSize: canvasSize,
                                                       previewBackground: model.previewBackground))
            .position(x: layout.cardRect.midX, y: layout.cardRect.midY)
    }

    private var overlayImages: [(overlay: RecordingImageOverlay, image: RecordingOverlayImage)] {
        _ = model.overlayImageRevision
        return model.images(atEditorTime: model.displayTime).compactMap { overlay in
            guard let url = model.overlayImageURL(for: overlay),
                  let image = model.overlayImages.cachedImage(at: url) else { return nil }
            return (overlay, image)
        }
    }

    private var zoomTargetCue: ZoomCue? {
        guard !isEditingVideoCrop,
              !model.isPlaying,
              model.zoomEnabled,
              let cue = model.selectedCue,
              cue.isEnabled else { return nil }
        return cue
    }
}

private struct StudioZoomTargetOverlay: View {
    @Bindable var model: RecordingStudioModel
    let cue: ZoomCue
    let layout: RecordingStudioLayout
    let canvasSize: CGSize

    @State private var dragStartPoint: CGPoint?
    @State private var isHovering = false

    private var isMovable: Bool {
        cue.anchorMode == .pinnedAnchor
    }

    private var target: CGPoint {
        if isMovable { return cue.pinnedPoint }
        return model.pointerLocation(at: model.displayTime) ?? CGPoint(x: 0.5, y: 0.5)
    }

    var body: some View {
        let card = layout.cardRect
        let content = layout.contentFillSize
        let magnification = max(CGFloat(cue.zoom), 1)
        let size = CGSize(width: card.width / magnification, height: card.height / magnification)
        let center = CGPoint(
            x: card.midX + content.width * (target.x - 0.5),
            y: card.midY + content.height * (target.y - 0.5)
        )
        let rect = CGRect(
            x: min(max(center.x - size.width / 2, card.minX), card.maxX - size.width),
            y: min(max(center.y - size.height / 2, card.minY), card.maxY - size.height),
            width: size.width,
            height: size.height
        )
        let isActive = isHovering || dragStartPoint != nil

        ZStack(alignment: .topLeading) {
            Path { path in
                path.addRoundedRect(
                    in: card,
                    cornerSize: CGSize(width: layout.cardCornerRadius, height: layout.cardCornerRadius),
                    style: .continuous
                )
                path.addRect(rect)
            }
            .fill(Color.black.opacity(0.38), style: FillStyle(eoFill: true))
            .allowsHitTesting(false)

            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .strokeBorder(
                    Color.white.opacity(isActive ? 1 : 0.9),
                    style: StrokeStyle(lineWidth: isActive ? 2.5 : 2, dash: isMovable ? [] : [6, 4])
                )
                .background(Color.white.opacity(0.001))
                .shadow(color: .black.opacity(0.35), radius: 2)
                .overlay(alignment: .topLeading) {
                    StudioCanvasBadge(
                        text: isMovable
                            ? InspectorValueFormat.magnification(fractionDigits: 1).displayString(for: magnification)
                            : "Follows pointer"
                    )
                    .padding(6)
                    .allowsHitTesting(false)
                }
                .frame(width: rect.width, height: rect.height)
                .contentShape(Rectangle())
                .onHover { isHovering = $0 && isMovable }
                .pointerStyle(isMovable ? (dragStartPoint == nil ? PointerStyle.grabIdle : .grabActive) : nil)
                .onTapGesture {}
                .gesture(moveGesture(contentSize: content), including: isMovable ? .all : .none)
                .help(isMovable ? "Drag to aim this zoom" : "Switch Camera Focus to Fixed to aim this zoom by hand")
                .offset(x: rect.minX, y: rect.minY)
        }
        .frame(width: canvasSize.width, height: canvasSize.height, alignment: .topLeading)
    }

    private func moveGesture(contentSize: CGSize) -> some Gesture {
        DragGesture(coordinateSpace: .global)
            .onChanged { value in
                if dragStartPoint == nil {
                    dragStartPoint = cue.pinnedPoint
                    model.beginZoomCueEdit()
                }
                guard let start = dragStartPoint,
                      contentSize.width > 0,
                      contentSize.height > 0 else { return }
                var updated = cue
                updated.pinnedPoint = CGPoint(
                    x: min(max(start.x + value.translation.width / contentSize.width, 0), 1),
                    y: min(max(start.y + value.translation.height / contentSize.height, 0), 1)
                )
                model.updateZoomCue(updated)
            }
            .onEnded { _ in
                dragStartPoint = nil
                model.endZoomCueEdit(actionName: "Aim Zoom")
            }
    }
}

private struct VideoCropOverlay: View {
    static let coordinateSpaceName = "VideoCropSpace"

    @Bindable var model: RecordingStudioModel
    let canvasSize: CGSize
    let videoFrame: CGRect
    @State private var keyMonitor: Any?

    var body: some View {
        CropOverlay(
            imageFrame: videoFrame,
            cropFrame: model.videoCropViewRect(in: videoFrame),
            visibleRect: CGRect(origin: .zero, size: canvasSize),
            isDragging: model.isVideoCropDragging
        )
        .frame(width: canvasSize.width, height: canvasSize.height, alignment: .topLeading)
        .contentShape(Rectangle())
        .gesture(dragGesture)
        .onContinuousHover(coordinateSpace: .named(Self.coordinateSpaceName)) { phase in
            switch phase {
            case .active(let location): cursor(at: location).set()
            case .ended: NSCursor.arrow.set()
            }
        }
        .onWindowChange(installKeyMonitor)
        .onDisappear(perform: removeKeyMonitor)
    }

    private var dragGesture: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named(Self.coordinateSpaceName))
            .onChanged { value in
                if !model.isVideoCropDragging {
                    model.beginVideoCropDrag(at: value.startLocation, in: videoFrame)
                }
                model.updateVideoCropDrag(to: value.location, in: videoFrame)
                cursor(at: value.location).set()
            }
            .onEnded { value in
                model.endVideoCropDrag()
                cursor(at: value.location).set()
            }
    }

    private func cursor(at location: CGPoint) -> NSCursor {
        switch model.videoCropDrag?.target ?? model.videoCropTarget(at: location, in: videoFrame) {
        case .handle(let handle): .frameResize(position: handle.frameResizePosition, directions: .all)
        case .move: model.isVideoCropDragging ? .closedHand : .openHand
        case .newSelection: .crosshair
        }
    }

    private func installKeyMonitor(in window: NSWindow?) {
        removeKeyMonitor()
        guard let window else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [model, weak window] event in
            guard model.isCroppingVideo,
                  let window, event.window === window,
                  !(window.firstResponder is NSTextView),
                  let delta = AnnotationKeyCommandHandlerView.arrowNudge(event) else {
                return event
            }
            model.nudgeVideoCrop(by: delta)
            return nil
        }
    }

    private func removeKeyMonitor() {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
    }
}

private struct StudioCursorOverlay: View {
    let pointer: PointerFrame
    let artwork: PointerArtwork?
    let state: ViewportFrame
    let cardSize: CGSize
    var contentSize: CGSize?
    let cursorScale: CGFloat
    let showsClickEffect: Bool
    let clickEffectSettings: RecordingClickEffectSettings

    var body: some View {
        let content = contentSize ?? cardSize
        let tip = CGPoint(
            x: cardSize.width / 2 + content.width * state.magnification * (pointer.location.x - state.anchor.x),
            y: cardSize.height / 2 + content.height * state.magnification * (pointer.location.y - state.anchor.y)
        )

        ZStack(alignment: .topLeading) {
            if showsClickEffect,
               let press = clickEffectSettings.effect == .impact ? pointer.press : pointer.clickPress {
                let location = clickEffectSettings.location(for: press, cursor: pointer.location)
                let pressTip = CGPoint(
                    x: cardSize.width / 2
                        + content.width * state.magnification * (location.x - state.anchor.x),
                    y: cardSize.height / 2
                        + content.height * state.magnification * (location.y - state.anchor.y)
                )
                let effect = clickEffectSettings.geometry(
                    press: press,
                    referenceHeight: content.height,
                    cursorScale: cursorScale,
                    cursorHeight: content.height * PointerArtworkMetrics.heightRatio
                        * cursorScale * (artwork?.intrinsicScale ?? 1)
                )
                let accent = clickEffectSettings.rgb
                Canvas { context, _ in
                    context.translateBy(x: pressTip.x, y: pressTip.y)
                    for component in effect.components where component.opacity > 0 {
                        context.fill(
                            Path(component.path),
                            with: .color(Color(red: accent.red, green: accent.green, blue: accent.blue).opacity(component.opacity))
                        )
                    }
                }
                .frame(width: cardSize.width, height: cardSize.height)
            }

            if let artwork,
               let image = StudioCursorImageCache.image(for: artwork) {
                let anchor = artwork.normalizedAnchor
                let height = content.height
                    * PointerArtworkMetrics.heightRatio
                    * cursorScale
                    * artwork.intrinsicScale
                let size = CGSize(
                    width: height * artwork.aspectRatio,
                    height: height
                )
                let material = PointerShape(artworkID: artwork.artworkID)?.material
                Image(nsImage: image)
                    .resizable()
                    .interpolation(artwork.usesNearestNeighborSampling ? .none : .high)
                    .frame(width: size.width, height: size.height)
                    .shadow(
                        color: .black.opacity(artwork.needsCursorShadow ? Double(RecordingCursorShadowMetrics.opacity) : 0),
                        radius: artwork.needsCursorShadow ? RecordingCursorShadowMetrics.blurRadius : 0,
                        x: RecordingCursorShadowMetrics.offsetX,
                        y: RecordingCursorShadowMetrics.offsetY
                    )
                    .background {
                        if let material {
                            PointerMaterialView(
                                material: material,
                                diameter: size.width * PointerShape.circleRadiusRatio * 2
                            )
                        }
                    }
                    .scaleEffect(
                        CGFloat(pointer.magnification),
                        anchor: UnitPoint(x: anchor.x, y: anchor.y)
                    )
                    .rotationEffect(
                        .degrees(artwork.leans ? pointer.tiltDegrees : 0),
                        anchor: UnitPoint(x: anchor.x, y: anchor.y)
                    )
                    .position(
                        x: tip.x + (0.5 - anchor.x) * size.width,
                        y: tip.y + (0.5 - anchor.y) * size.height
                    )
                    .opacity(pointer.opacity)
                    .blur(radius: CGFloat(pointer.blurRadius))
            }
        }
        .frame(width: cardSize.width, height: cardSize.height)
        .allowsHitTesting(false)
    }
}

private struct StudioKeystrokeCaptionView: View {
    let caption: KeystrokeCaptionFrame
    let placement: RecordingKeystrokePlacement
    let cardSize: CGSize

    var body: some View {
        let metrics = KeystrokeCaptionMetrics(cardHeight: cardSize.height)
        let (modifiers, key) = KeystrokeCaptionMetrics.text(for: caption)

        Text("\(Text(modifiers).foregroundStyle(.white.opacity(KeystrokeCaptionMetrics.modifierAlpha)))\(Text(key).foregroundStyle(.white))")
            .font(.system(size: metrics.fontSize, weight: .semibold, design: .rounded))
            .lineLimit(1)
            .padding(.horizontal, metrics.paddingHorizontal)
            .padding(.vertical, metrics.paddingVertical)
            .background(
                RoundedRectangle(cornerRadius: metrics.cornerRadius, style: .continuous)
                    .fill(.black.opacity(KeystrokeCaptionMetrics.backgroundAlpha))
            )
            .scaleEffect(caption.scale)
            .opacity(caption.opacity)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: placement.alignment)
            .padding(metrics.margin)
            .frame(width: cardSize.width, height: cardSize.height)
            .allowsHitTesting(false)
    }
}

private struct StudioSpeedBadgeView: View {
    let badge: SpeedBadgeFrame
    let placement: RecordingKeystrokePlacement
    let cardSize: CGSize

    var body: some View {
        let metrics = SpeedBadgeMetrics(cardHeight: cardSize.height)

        HStack(spacing: metrics.textGap) {
            Text(badge.title)
                .font(.system(size: metrics.fontSize, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)
                .lineLimit(1)
                .fixedSize()

            Canvas { context, size in
                for index in 0..<SpeedBadgeMetrics.chevronCount {
                    let path = Path(metrics.chevronPath(
                        minX: metrics.chevronLineWidth / 2 + metrics.chevronAdvance * CGFloat(index),
                        midY: size.height / 2
                    ))
                    context.stroke(
                        path,
                        with: .color(.white.opacity(badge.chevronAlpha(index))),
                        style: StrokeStyle(
                            lineWidth: metrics.chevronLineWidth,
                            lineCap: .round,
                            lineJoin: .round
                        )
                    )
                }
            }
            .frame(
                width: metrics.chevronsWidth + metrics.chevronLineWidth,
                height: metrics.chevronHeight + metrics.chevronLineWidth
            )
        }
        .padding(.horizontal, metrics.paddingHorizontal)
        .padding(.vertical, metrics.paddingVertical)
        .background(
            RoundedRectangle(cornerRadius: metrics.cornerRadius, style: .continuous)
                .fill(.black.opacity(SpeedBadgeMetrics.backgroundAlpha))
        )
        .scaleEffect(badge.scale)
        .opacity(badge.opacity)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: placement.alignment)
        .padding(metrics.margin)
        .frame(width: cardSize.width, height: cardSize.height)
        .allowsHitTesting(false)
    }
}

private struct StudioSubtitleBarView: View {
    let model: RecordingStudioModel
    let text: String
    var karaokeLine: KaraokeTimeline.Line?
    let style: SubtitleBarStyle
    let canvasSize: CGSize

    var body: some View {
        if style.preset == .upshot {
            if !text.isEmpty { legacyBar }
        } else {
            StudioCaptionPreview(model: model, canvasSize: canvasSize)
        }
    }

    private var legacyBar: some View {
        let metrics = SubtitleBarMetrics(canvasSize: canvasSize, style: style)

        return barText
            .font(.system(size: metrics.fontSize, weight: .semibold, design: .rounded))
            .lineLimit(SubtitleBarMetrics.maximumLineCount)
            .multilineTextAlignment(.center)
            .lineSpacing(metrics.fontSize * (SubtitleBarMetrics.lineSpacingFactor - 1))
            .minimumScaleFactor(0.4)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, metrics.paddingHorizontal)
            .padding(.vertical, metrics.paddingVertical)
            .background(
                RoundedRectangle(cornerRadius: metrics.cornerRadius, style: .continuous)
                    .fill(.black.opacity(SubtitleBarMetrics.backgroundAlpha))
            )
            .frame(
                maxWidth: metrics.maximumTextWidth(canvasWidth: canvasSize.width)
                    + metrics.paddingHorizontal * 2
            )
            .position(
                x: canvasSize.width / 2,
                y: canvasSize.height * CGFloat(style.clampedVerticalPosition)
            )
            .frame(width: canvasSize.width, height: canvasSize.height)
            .allowsHitTesting(false)
    }

    private var barText: Text {
        guard let karaokeLine, !karaokeLine.words.isEmpty else {
            return Text(text).foregroundStyle(.white)
        }
        var combined = Text(verbatim: "")
        for (index, word) in karaokeLine.words.enumerated() {
            let color: Color
            if index == karaokeLine.activeIndex {
                color = Color(cgColor: SubtitleBarMetrics.karaokeAccent)
            } else if index < karaokeLine.spokenCount {
                color = .white
            } else {
                color = .white.opacity(SubtitleBarMetrics.karaokeUpcomingAlpha)
            }
            let piece = Text(verbatim: index > 0 ? " \(word)" : word)
                .foregroundStyle(color)
            combined = Text("\(combined)\(piece)")
        }
        return combined
    }
}

private extension RecordingKeystrokePlacement {
    var alignment: Alignment {
        switch self {
        case .topLeft: .topLeading
        case .topCenter: .top
        case .topRight: .topTrailing
        case .bottomLeft: .bottomLeading
        case .bottomCenter: .bottom
        case .bottomRight: .bottomTrailing
        }
    }
}

struct PointerMaterialView: View {
    let material: PointerMaterial
    let diameter: CGFloat

    var body: some View {
        switch material {
        case .frosted:
            StudioChromeMaterial()
                .frame(width: diameter, height: diameter)
                .clipShape(Circle())
        }
    }
}

private struct StudioChromeMaterial: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .menu
        view.blendingMode = .withinWindow
        view.state = .active
        view.appearance = NSAppearance(named: .aqua)
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}

@MainActor
private enum StudioCursorImageCache {
    private static var capturedImages: [String: NSImage] = [:]

    static func image(for artwork: PointerArtwork) -> NSImage? {
        let cacheKey = "\(artwork.artworkID)-\(artwork.imageData.hashValue)"
        if let cached = capturedImages[cacheKey] {
            return cached
        }
        guard let image = NSImage(data: artwork.imageData) else { return nil }
        capturedImages[cacheKey] = image
        return image
    }
}

private struct StudioCameraBubble: View {
    @Bindable var model: RecordingStudioModel
    let layout: RecordingStudioLayout
    let isMovable: Bool
    let destination: (CGRect) -> (rect: CGRect, radius: CGFloat)
    let onDrop: (CGRect) -> Void

    private static let hoverRingPadding: CGFloat = 3

    @State private var dragOffset: CGSize?
    @State private var isHovering = false
    @State private var isCutoutReady = false

    var body: some View {
        let rect = layout.bubbleRect.offsetBy(dx: dragOffset?.width ?? 0, dy: dragOffset?.height ?? 0)
        let canvas = layout.canvasSize
        let isActive = isMovable && (isHovering || dragOffset != nil)
        let radius = layout.bubbleCornerRadius
        let cutout = layout.cameraCutout
        let showsCutout = cutout > 0.001
        let framedOpacity = showsCutout && isCutoutReady ? 1 - cutout : 1

        ZStack(alignment: .topLeading) {
            if dragOffset != nil {
                let target = destination(rect)
                RoundedRectangle(cornerRadius: target.radius, style: .continuous)
                    .fill(Palette.highlight.opacity(0.14))
                    .overlay {
                        RoundedRectangle(cornerRadius: target.radius, style: .continuous)
                            .strokeBorder(Palette.highlight.opacity(0.8), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                    }
                    .frame(width: target.rect.width, height: target.rect.height)
                    .offset(x: target.rect.minX, y: target.rect.minY)
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }

            ZStack(alignment: .topLeading) {
                StudioCameraBubbleSurface(
                    size: rect.size, radius: radius, squircle: layout.cameraSquircle,
                    frame: layout.cameraCutout > 0.001 || layout.cameraBubble < 0.5
                        ? .legacy : model.style.camera.previewFrame,
                    canvasWidth: canvas.width,
                    player: model.cameraPlayer,
                    sourceAspect: model.cameraVideoAspect,
                    crop: model.style.camera.pictureCrop
                )
                    .overlay {
                        if isActive {
                            RoundedRectangle(
                                cornerRadius: radius + Self.hoverRingPadding,
                                style: .continuous
                            )
                            .strokeBorder(Palette.highlight, lineWidth: 2)
                            .padding(-Self.hoverRingPadding)
                            .allowsHitTesting(false)
                        }
                    }
                    .shadow(
                        color: .black.opacity(0.35),
                        radius: min(canvas.width, canvas.height) * 0.022,
                        y: min(canvas.width, canvas.height) * 0.009
                    )
                    .opacity(framedOpacity)
                    .animation(.easeOut(duration: 0.15), value: isCutoutReady)
                    .contentShape(StudioCameraBubbleShape(radius: radius, squircle: layout.cameraSquircle))
                    .onHover { isHovering = $0 }
                    .pointerStyle(isMovable ? (dragOffset == nil ? PointerStyle.grabIdle : .grabActive) : nil)
                    .onTapGesture {}
                    .gesture(dragGesture, including: isMovable ? .all : .none)
                    .help(isMovable ? "Drag to position the camera" : "")
                    .allowsHitTesting(isMovable)
                    .offset(x: rect.minX, y: rect.minY)

                if showsCutout {
                    StudioCameraCutoutView(
                        player: model.cameraPlayer,
                        parameters: cutoutParameters(rect: rect, radius: radius, cutout: cutout),
                        onReady: { isCutoutReady = true }
                    )
                    .frame(width: rect.width, height: rect.height)
                    .allowsHitTesting(false)
                    .offset(x: rect.minX, y: rect.minY)
                }
            }
            .frame(width: canvas.width, height: canvas.height, alignment: .topLeading)
            .clipShape(StudioCanvasClip(clips: showsCutout))
        }
        .frame(width: canvas.width, height: canvas.height, alignment: .topLeading)
        .onChange(of: showsCutout) { _, shows in
            if !shows { isCutoutReady = false }
        }
    }

    private func cutoutParameters(rect: CGRect, radius: CGFloat, cutout: CGFloat) -> StudioCutoutLayerParameters {
        let aspect = model.cameraVideoAspect
        let picture = RecordingCameraCropGeometry.fillRect(
            sourceSize: CGSize(width: aspect, height: 1), destination: rect, crop: model.style.camera.pictureCrop
        )
        return StudioCutoutLayerParameters(
            cornerRadius: radius,
            feather: StudioCutoutStyle.feather(picture: picture, canvas: layout.canvasSize),
            shadowAlpha: StudioCutoutStyle.shadowAlpha * cutout,
            pictureCrop: model.style.camera.pictureCrop
        )
    }

    private var dragGesture: some Gesture {
        DragGesture(coordinateSpace: .global)
            .onChanged { value in
                dragOffset = value.translation
            }
            .onEnded { value in
                let dropped = layout.bubbleRect.offsetBy(dx: value.translation.width, dy: value.translation.height)
                dragOffset = nil
                onDrop(dropped)
            }
    }
}

private struct StudioCanvasClip: Shape {
    var clips: Bool

    func path(in rect: CGRect) -> Path {
        Path(clips ? rect : rect.insetBy(dx: -100_000, dy: -100_000))
    }
}

private extension ViewportFrame {
    func blended(to other: ViewportFrame, _ t: CGFloat) -> ViewportFrame {
        ViewportFrame(
            magnification: magnification + (other.magnification - magnification) * Double(t),
            anchor: CGPoint(
                x: anchor.x + (other.anchor.x - anchor.x) * t,
                y: anchor.y + (other.anchor.y - anchor.y) * t
            )
        )
    }
}

private struct StudioBackgroundView: View {
    let style: AnnotationBackgroundStyle
    var backgroundBlur: CGFloat = 0
    var canvasSize: CGSize = .zero
    var time: TimeInterval = 0
    var isPlaying = false

    var body: some View {
        switch style {
        case .none:
            Color(white: 0.04)
        case .solid(let color):
            color.color
        case .gradient(let gradient):
            LinearGradient(
                colors: gradient.colors.map(\.color),
                startPoint: gradient.startPoint,
                endPoint: gradient.endPoint
            )
        case .customWallpaper(let wallpaper):
            if wallpaper.isVideo {
                let blur = min(max(backgroundBlur, 0), 8) * max(1, canvasSize.width) / 640
                let overscan = ceil(blur * 2)
                StudioWallpaperVideoView(url: wallpaper.url, time: time, isPlaying: isPlaying)
                    .frame(width: canvasSize.width + overscan * 2, height: canvasSize.height + overscan * 2)
                    .blur(radius: blur)
                    .frame(width: canvasSize.width, height: canvasSize.height)
                    .clipped()
            } else if backgroundBlur > 0, let image = RecordingStudioBackgroundBlur.wallpaper(
                at: wallpaper.url, canvasSize: canvasSize, amount: backgroundBlur
            ) {
                Image(decorative: image, scale: 1)
                    .resizable()
            } else if let image = NSImage(contentsOf: wallpaper.url) {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else {
                Color(white: 0.04)
            }
        }
    }
}

private struct StudioPlayerLayerView: NSViewRepresentable {
    let player: AVPlayer
    let gravity: AVLayerVideoGravity

    func makeNSView(context: Context) -> StudioPlayerContainerView {
        let view = StudioPlayerContainerView()
        view.playerLayer.player = player
        view.playerLayer.videoGravity = gravity
        return view
    }

    func updateNSView(_ nsView: StudioPlayerContainerView, context: Context) {
        if nsView.playerLayer.player !== player {
            nsView.playerLayer.player = player
        }
        nsView.playerLayer.videoGravity = gravity
    }
}

final class StudioPlayerContainerView: NSView {
    let playerLayer = AVPlayerLayer()

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer = CALayer()
        playerLayer.frame = bounds
        layer?.addSublayer(playerLayer)
    }

    required init?(coder: NSCoder) {
        nil
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        playerLayer.frame = bounds
        CATransaction.commit()
    }
}
