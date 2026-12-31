
import CoreGraphics
import Foundation

/// A lens uses the already cropped, redacted screen and never samples beyond
/// the card. Keeping its center on the source point avoids jumps near edges.
nonisolated struct StudioLoupe: Sendable {
    let focus: CGPoint
    let scale: CGFloat

    func circle(in card: CGRect, drawRect: CGRect) -> CGRect {
        let radius = min(card.width, card.height) * 0.18
        let point = CGPoint(x: drawRect.minX + focus.x * drawRect.width,
                            y: drawRect.minY + focus.y * drawRect.height)
        return CGRect(x: point.x - radius, y: point.y - radius, width: 2 * radius, height: 2 * radius)
    }

    func viewport(from base: ViewportFrame) -> ViewportFrame {
        ViewportFrame(
            magnification: base.magnification * scale,
            anchor: CGPoint(x: focus.x + (base.anchor.x - focus.x) / scale,
                            y: focus.y + (base.anchor.y - focus.y) / scale)
        )
    }
}

/// Plan the camera's position in edited time so seeking and exporting use the
/// same path. Hold a free corner until the focus approaches it or zoom ends.
nonisolated private struct CameraClearance {
    private var alternate: CGPoint?
    private var offsetX = DampedSpring(position: 0)
    private var offsetY = DampedSpring(position: 0)

    mutating func apply(
        to frame: inout RecordingCameraLayoutFrame, canvas: CGSize, cursor: CGRect?, lens: CGRect?, dt: Double
    ) -> Bool {
        guard frame.cameraBubble > 0.999, frame.cameraOpacity > 0.001 else {
            self = CameraClearance()
            return false
        }
        guard cursor != nil || lens != nil || alternate != nil || offsetX.position != 0 || offsetY.position != 0 else {
            return false
        }
        let original = frame.cameraRect
        let margin = min(canvas.width, canvas.height) * 0.04
        func obstructs(_ rect: CGRect) -> Bool {
            let padded = rect.insetBy(dx: -margin, dy: -margin)
            return cursor.map { padded.intersects($0) } == true || lens.map { padded.intersects($0) } == true
        }
        let maxX = max(0, canvas.width - original.width)
        let maxY = max(0, canvas.height - original.height)
        func placed(_ corner: CGPoint) -> CGRect {
            let inset = min(margin, maxX / 2, maxY / 2)
            return CGRect(x: inset + corner.x * (maxX - 2 * inset), y: inset + corner.y * (maxY - 2 * inset),
                          width: original.width, height: original.height)
        }
        if cursor != nil || lens != nil {
            let current = alternate.map(placed) ?? original
            if obstructs(current) {
                let corners = [CGPoint(x: 0, y: 0), CGPoint(x: 1, y: 0), CGPoint(x: 0, y: 1), CGPoint(x: 1, y: 1)]
                func distance(_ corner: CGPoint) -> CGFloat {
                    let rect = placed(corner)
                    return hypot(rect.midX - current.midX, rect.midY - current.midY)
                }
                alternate = corners.filter { !obstructs(placed($0)) }.min { distance($0) < distance($1) }
            }
        } else {
            alternate = nil
        }
        let target = alternate.map(placed) ?? original
        offsetX.motionStep(toward: target.minX - original.minX, dt: dt)
        offsetY.motionStep(toward: target.minY - original.minY, dt: dt)
        frame.cameraRect.origin.x = min(max(original.minX + offsetX.position, 0), maxX)
        frame.cameraRect.origin.y = min(max(original.minY + offsetY.position, 0), maxY)
        // A rapid pointer jump can beat the moving camera. Fade it while it
        // crosses the target, including when no corner has enough free space.
        let box = frame.cameraRect
        func visibility(near focus: CGRect?) -> CGFloat {
            guard let focus else { return 1 }
            let gap = max(box.minX - focus.maxX, focus.minX - box.maxX,
                          box.minY - focus.maxY, focus.minY - box.maxY)
            return min(max(gap / max(0.001, margin), 0), 1)
        }
        frame.cameraOpacity *= min(visibility(near: cursor), visibility(near: lens))
        return frame.cameraRect != original || frame.cameraOpacity < 0.9999
    }
}

nonisolated struct RecordingStudioMotionTimeline: Sendable {
    private struct Sample: Sendable {
        let frame: RecordingCameraLayoutFrame
        let drawRect: CGRect
        let isLayoutSettled: Bool
        let isZoomed: Bool
        let loupe: StudioLoupe?
    }

    private let base: RecordingStudioLayout?
    private let samples: [Sample]
    private let duration: TimeInterval

    static let none = RecordingStudioMotionTimeline(base: nil, samples: [], duration: 0)

    static func build(
        canvasSize: CGSize,
        style: RecordingStudioStyle,
        usesUniformPadding: Bool,
        contentAspect: CGFloat?,
        contentMode: RecordingStudioLayout.ContentMode,
        contentCropRect: CGRect,
        showsCamera: Bool,
        cameraAspect: CGFloat = RecordingCameraLayoutResolver.defaultCameraAspect,
        layoutTimeline: RecordingCameraLayoutTimeline,
        pointer: (TimeInterval) -> CGPoint? = { _ in nil },
        cues: [ZoomCue],
        capture: PointerCaptureFile,
        clipTimeline: RecordingClipTimeline,
        zoomAnimationStyle: RecordingZoomAnimationStyle = .smooth,
        zoomMotion: RecordingZoomMotionSettings? = nil,
        reframe: ReframeTrack? = nil
    ) -> RecordingStudioMotionTimeline {
        let duration = clipTimeline.duration
        let usesZoomMotion = zoomMotion != nil && reframe == nil
        guard duration.isFinite, duration > 0, canvasSize.width > 0, canvasSize.height > 0 else { return .none }
        let base = RecordingStudioLayout.make(
            canvasSize: canvasSize,
            style: style,
            usesUniformPadding: usesUniformPadding,
            contentAspect: contentAspect,
            contentMode: contentMode,
            contentCropRect: contentCropRect
        )
        let crop = base.contentCropRect
        let resolver = RecordingCameraLayoutResolver(
            base: base, style: style, showsCamera: showsCamera, cameraAspect: cameraAspect
        )
        let targets = ViewportTimeline.build(
            cues: cues,
            capture: capture,
            clipTimeline: clipTimeline,
            sourceBounds: crop,
            smoothsMotion: usesZoomMotion,
            zoomMotion: zoomMotion
        ) { time, magnification in
            let layout = base.applying(resolver.frame(
                for: layoutTimeline.layout(at: time),
                zoomProgress: magnification > 1 ? 1 : 0,
                magnification: magnification
            ))
            return CGSize(
                width: layout.cardRect.width / layout.contentFillSize.width,
                height: layout.cardRect.height / layout.contentFillSize.height
            )
        }
        let initialFrame = resolver.frame(for: layoutTimeline.initial)
        var layoutSpring = StudioLayoutSpring(initialFrame)
        var drawSpring = StudioRectSpring(cropRect(base.applying(initialFrame).frameRect(for: ViewportFrame(
            magnification: 1,
            anchor: CGPoint(x: crop.midX, y: crop.midY)
        )), crop: crop))
        let dt = 1 / ViewportTimeline.stepRate
        let count = max(2, Int((duration * ViewportTimeline.stepRate).rounded(.up)) + 1)
        var samples: [Sample] = []
        samples.reserveCapacity(count)

        let lensCues = cues.filter { $0.usesLoupe && $0.isEnabled && $0.zoom.isFinite && $0.zoom > 1 }
        var clearance = CameraClearance()
        for index in 0..<count {
            let time = min(Double(index) * dt, duration)
            let reframed = reframe?.frame(at: time)
            let target = reframed.map { ViewportTarget(magnification: $0.magnification, point: $0.anchor, boundsBias: 0) } ?? targets.target(at: time) ?? ViewportTarget(
                magnification: 1, point: CGPoint(x: crop.midX, y: crop.midY), boundsBias: 0
            )
            let zoomed = target.magnification > 1.0001
            let cameraLayout = layoutTimeline.layout(at: time)
            let destination = resolver.frame(
                for: cameraLayout,
                zoomProgress: usesZoomMotion ? targets.zoomProgress(at: time) : (zoomed ? 1 : 0),
                magnification: style.camera.zoomResponse == .magnification && cameraLayout.kind == .pictureInPicture
                    ? 1 : target.magnification
            )
            if usesZoomMotion {
                if targets.snaps(at: time) || index == 0 { layoutSpring = StudioLayoutSpring(destination) }
                else { layoutSpring.step(toward: destination, dt: dt) }
            }
            let layout = base.applying(usesZoomMotion ? layoutSpring.frame : destination)
            var draw = layout.frameRect(for: ViewportFrame(
                magnification: target.magnification, anchor: target.point
            ))
            if zoomed, usesZoomMotion {
                let focus = focusCenter(in: layoutSpring.frame)
                let progress = CGFloat(targets.zoomProgress(at: time)) * (1 - CGFloat(target.boundsBias))
                draw.origin.x += (focus.x - layout.cardRect.midX) * progress
                draw.origin.y += (focus.y - layout.cardRect.midY) * progress
            } else if zoomed {
                let focus = focusCenter(in: destination)
                let original = CGPoint(
                    x: layout.cardRect.minX + (target.point.x - crop.minX) / crop.width * layout.cardRect.width,
                    y: layout.cardRect.minY + (target.point.y - crop.minY) / crop.height * layout.cardRect.height
                )
                var focused = draw
                focused.origin.x += focus.x - layout.cardRect.midX
                focused.origin.y += focus.y - layout.cardRect.midY
                let bounded = contained(focused, in: layout.cardRect, crop: crop)
                let bias = CGFloat(target.boundsBias)
                draw.origin.x += focus.x + (original.x - focus.x) * bias - layout.cardRect.midX
                draw.origin.y += focus.y + (original.y - focus.y) * bias - layout.cardRect.midY
                let boundedCrop = cropRect(bounded, crop: crop)
                if abs(boundedCrop.minX - layout.cardRect.minX) < 0.0001
                    || abs(boundedCrop.maxX - layout.cardRect.maxX) < 0.0001 {
                    draw.origin.x = bounded.minX
                }
                if abs(boundedCrop.minY - layout.cardRect.minY) < 0.0001
                    || abs(boundedCrop.maxY - layout.cardRect.maxY) < 0.0001 {
                    draw.origin.y = bounded.minY
                }
            } else if showsCamera, cameraLayout.kind == .split, cameraLayout.screenFit == .fill {
                draw = restingSplitRect(draw, layout: layout, cameraLayout: cameraLayout, anchor: target.point)
            }
            draw = contained(draw, in: usesZoomMotion ? layoutSpring.frame.screenRect : destination.screenRect, crop: crop)
            let drawnCrop = cropRect(draw, crop: crop)
            if usesZoomMotion {
                drawSpring = StudioRectSpring(drawnCrop)
            } else if targets.snaps(at: time) || (reframe != nil && index == 0) {
                layoutSpring = StudioLayoutSpring(destination)
                drawSpring = StudioRectSpring(drawnCrop)
            } else if index > 0 {
                layoutSpring.step(toward: destination, dt: dt)
                drawSpring.step(toward: drawnCrop, dt: dt, profile: zoomAnimationStyle.spring)
            }
            var frame = layoutSpring.frame
            let appliedDrawRect = contained(sourceRect(drawSpring.rect, crop: crop), in: frame.screenRect, crop: crop)
            if style.camera.zoomResponse == .magnification, cameraLayout.kind == .pictureInPicture {
                let contentWidth = base.applying(frame).contentFillSize.width
                let appliedMagnification = Double(appliedDrawRect.width / max(contentWidth, 0.001))
                let resting = resolver.frame(for: cameraLayout)
                let scaled = resolver.frame(for: cameraLayout, magnification: appliedMagnification)
                let scale = scaled.cameraRect.width / max(resting.cameraRect.width, 0.001)
                let point = cameraLayout.position
                frame.cameraRect.origin.x += frame.cameraRect.width * (1 - scale) * point.x
                frame.cameraRect.origin.y += frame.cameraRect.height * (1 - scale) * point.y
                frame.cameraRect.size.width *= scale
                frame.cameraRect.size.height *= scale
                frame.cameraCornerRadius *= scale
            }
            var loupe: StudioLoupe?
            if !lensCues.isEmpty {
                let sourceTime = clipTimeline.sourceTime(at: time)
                if let cue = ViewportTimeline.activeCue(at: sourceTime, cues: lensCues) {
                    let focus = cue.anchorMode == .pinnedAnchor ? cue.pinnedPoint : pointer(time) ?? cue.pinnedPoint
                    let ramp = min(0.16, cue.duration / 2)
                    let edge = min(sourceTime - cue.start, cue.end - sourceTime)
                    let progress = cue.skipsEasing || ramp <= 0 ? 1 : min(max(edge / ramp, 0), 1)
                    let scale = 1 + (min(cue.zoom, RecordingZoomAmount.maximum) - 1) * progress * progress * (3 - 2 * progress)
                    if scale > 1.0001, focus.x >= crop.minX, focus.x <= crop.maxX,
                       focus.y >= crop.minY, focus.y <= crop.maxY {
                        loupe = StudioLoupe(focus: focus, scale: scale)
                    }
                }
            }
            var cameraMoved = false
            if showsCamera, style.camera.avoidsCursor {
                var cursorRegion: CGRect?
                let lens = loupe?.circle(in: frame.screenRect, drawRect: appliedDrawRect)
                if zoomed || loupe != nil, !style.hidesCursor, let point = pointer(time) {
                    let tip = CGPoint(x: appliedDrawRect.minX + point.x * appliedDrawRect.width,
                                      y: appliedDrawRect.minY + point.y * appliedDrawRect.height)
                    let extent = min(canvasSize.width, canvasSize.height) * 0.035 * style.cursorScale
                    let cursor = CGRect(x: tip.x - extent, y: tip.y - extent, width: 2 * extent, height: 2 * extent)
                    if frame.screenRect.intersects(cursor) {
                        cursorRegion = cursor
                    }
                }
                cameraMoved = clearance.apply(to: &frame, canvas: canvasSize, cursor: cursorRegion, lens: lens, dt: dt)
            }
            samples.append(Sample(
                frame: frame,
                drawRect: appliedDrawRect,
                isLayoutSettled: !cameraMoved && layoutSpring.isSettled(on: destination)
                    && (style.camera.zoomResponse != .magnification || cameraLayout.kind != .pictureInPicture
                        || (drawSpring.isSettled(on: drawnCrop)
                            && (targets.zoomProgress(at: time) < 0.0001 || targets.zoomProgress(at: time) > 0.9999))),
                isZoomed: zoomed,
                loupe: loupe
            ))
        }
        return RecordingStudioMotionTimeline(base: base, samples: samples, duration: duration)
    }

    func layoutFrame(at time: TimeInterval, canvasSize: CGSize) -> RecordingCameraLayoutFrame? {
        guard let base, let sample = sample(at: time) else { return nil }
        let sx = canvasSize.width / base.canvasSize.width
        let sy = canvasSize.height / base.canvasSize.height
        func scaled(_ rect: CGRect) -> CGRect {
            CGRect(x: rect.minX * sx, y: rect.minY * sy, width: rect.width * sx, height: rect.height * sy)
        }
        var frame = sample.frame
        frame.screenRect = scaled(frame.screenRect)
        frame.cameraRect = scaled(frame.cameraRect)
        frame.cameraCornerRadius *= min(sx, sy)
        return frame
    }

    func viewport(at time: TimeInterval) -> ViewportFrame? {
        guard let base, let sample = sample(at: time) else { return nil }
        let layout = base.applying(sample.frame)
        return ViewportFrame(
            magnification: sample.drawRect.width / layout.contentFillSize.width,
            anchor: CGPoint(
                x: (sample.frame.screenRect.midX - sample.drawRect.minX) / sample.drawRect.width,
                y: (sample.frame.screenRect.midY - sample.drawRect.minY) / sample.drawRect.height
            )
        )
    }

    func loupe(at time: TimeInterval) -> StudioLoupe? { sample(at: time)?.loupe }
    func isLayoutSettled(at time: TimeInterval) -> Bool { sample(at: time)?.isLayoutSettled ?? false }
    func isZoomed(at time: TimeInterval) -> Bool { sample(at: time)?.isZoomed ?? false }

    private func sample(at time: TimeInterval) -> Sample? {
        guard !samples.isEmpty else { return nil }
        let position = min(max(time, 0), duration) * ViewportTimeline.stepRate
        let index = min(Int(position), samples.count - 1)
        guard index < samples.count - 1 else { return samples[index] }
        let t = CGFloat(position - Double(index))
        let a = samples[index], b = samples[index + 1]
        return Sample(
            frame: RecordingCameraLayoutFrame(
                screenRect: a.frame.screenRect.motionLerp(b.frame.screenRect, t),
                screenOpacity: a.frame.screenOpacity + (b.frame.screenOpacity - a.frame.screenOpacity) * t,
                cameraRect: a.frame.cameraRect.motionLerp(b.frame.cameraRect, t),
                cameraCornerRadius: a.frame.cameraCornerRadius + (b.frame.cameraCornerRadius - a.frame.cameraCornerRadius) * t,
                cameraOpacity: a.frame.cameraOpacity + (b.frame.cameraOpacity - a.frame.cameraOpacity) * t,
                cameraCutout: a.frame.cameraCutout + (b.frame.cameraCutout - a.frame.cameraCutout) * t,
                cameraSquircle: a.frame.cameraSquircle + (b.frame.cameraSquircle - a.frame.cameraSquircle) * t,
                cameraBubble: a.frame.cameraBubble + (b.frame.cameraBubble - a.frame.cameraBubble) * t
            ),
            drawRect: a.drawRect.motionLerp(b.drawRect, t),
            isLayoutSettled: a.isLayoutSettled && b.isLayoutSettled,
            isZoomed: a.isZoomed,
            loupe: t < 0.5 ? a.loupe : b.loupe
        )
    }

    private static func contained(_ requested: CGRect, in card: CGRect, crop: CGRect) -> CGRect {
        let scale = max(1, card.width / (requested.width * crop.width), card.height / (requested.height * crop.height))
        let width = requested.width * scale, height = requested.height * scale
        return CGRect(
            x: min(max(requested.minX, card.maxX - crop.maxX * width), card.minX - crop.minX * width),
            y: min(max(requested.minY, card.maxY - crop.maxY * height), card.minY - crop.minY * height),
            width: width, height: height
        )
    }

    private static func cropRect(_ source: CGRect, crop: CGRect) -> CGRect {
        CGRect(x: source.minX + crop.minX * source.width, y: source.minY + crop.minY * source.height,
               width: crop.width * source.width, height: crop.height * source.height)
    }

    private static func sourceRect(_ drawnCrop: CGRect, crop: CGRect) -> CGRect {
        let width = drawnCrop.width / crop.width, height = drawnCrop.height / crop.height
        return CGRect(x: drawnCrop.minX - crop.minX * width, y: drawnCrop.minY - crop.minY * height,
                      width: width, height: height)
    }

    private static func restingSplitRect(
        _ draw: CGRect, layout: RecordingStudioLayout,
        cameraLayout: RecordingCameraLayout, anchor: CGPoint
    ) -> CGRect {
        let horizontal = layout.canvasSize.width >= layout.canvasSize.height
        let crop = layout.contentCropRect
        let fraction = horizontal ? layout.cardRect.width / draw.width : layout.cardRect.height / draw.height
        let lower = horizontal ? crop.minX : crop.minY
        let upper = horizontal ? crop.maxX : crop.maxY
        let point = horizontal ? anchor.x : anchor.y
        let preferred = cameraLayout.side == .trailing ? lower + fraction / 2 : upper - fraction / 2
        let opposite = cameraLayout.side == .trailing ? upper - fraction / 2 : lower + fraction / 2
        let safe = fraction * 0.375
        let center = abs(point - preferred) <= safe ? preferred
            : (abs(point - opposite) <= safe ? opposite : point)
        var result = draw
        if horizontal { result.origin.x = layout.cardRect.midX - center * draw.width }
        else { result.origin.y = layout.cardRect.midY - center * draw.height }
        return result
    }

    private static func focusCenter(in frame: RecordingCameraLayoutFrame) -> CGPoint {
        let card = frame.screenRect
        let center = CGPoint(x: card.midX, y: card.midY)
        guard frame.cameraOpacity > 0.001 else { return center }
        let occupied = frame.cameraRect.insetBy(dx: frame.cameraRect.width * 0.2 * frame.cameraCutout, dy: 0)
        let camera = card.intersection(occupied)
        guard !camera.isNull, camera.width > 0, camera.height > 0 else { return center }
        let regions = [
            CGRect(x: card.minX, y: card.minY, width: camera.minX - card.minX, height: card.height),
            CGRect(x: camera.maxX, y: card.minY, width: card.maxX - camera.maxX, height: card.height),
            CGRect(x: card.minX, y: card.minY, width: card.width, height: camera.minY - card.minY),
            CGRect(x: card.minX, y: camera.maxY, width: card.width, height: card.maxY - camera.maxY)
        ]
        let candidates = ([center] + regions.filter { $0.width > 0 && $0.height > 0 }.map {
            CGPoint(x: $0.midX, y: $0.midY)
        }).filter {
            !($0.x >= camera.minX && $0.x <= camera.maxX && $0.y >= camera.minY && $0.y <= camera.maxY)
        }
        func clearance(_ point: CGPoint) -> CGFloat {
            var left = point.x - card.minX, right = card.maxX - point.x
            var top = point.y - card.minY, bottom = card.maxY - point.y
            if point.y > camera.minY, point.y < camera.maxY {
                if point.x < camera.minX { right = min(right, camera.minX - point.x) }
                if point.x > camera.maxX { left = min(left, point.x - camera.maxX) }
            }
            if point.x > camera.minX, point.x < camera.maxX {
                if point.y < camera.minY { bottom = min(bottom, camera.minY - point.y) }
                if point.y > camera.maxY { top = min(top, point.y - camera.maxY) }
            }
            return min(left, right, top, bottom)
        }
        return candidates.max { a, b in
            let delta = clearance(a) - clearance(b)
            if abs(delta) > 0.000000001 { return delta < 0 }
            return hypot(a.x - center.x, a.y - center.y) > hypot(b.x - center.x, b.y - center.y)
        } ?? center
    }
}

nonisolated private struct StudioRectSpring {
    private var x: DampedSpring
    private var y: DampedSpring
    private var width: DampedSpring
    private var height: DampedSpring

    init(_ rect: CGRect) {
        x = DampedSpring(position: rect.minX)
        y = DampedSpring(position: rect.minY)
        width = DampedSpring(position: rect.width)
        height = DampedSpring(position: rect.height)
    }

    var rect: CGRect { CGRect(x: x.position, y: y.position, width: width.position, height: height.position) }

    mutating func step(toward rect: CGRect, dt: Double, profile: SpringConstant = ViewportTimeline.motionProfile) {
        x.motionStep(toward: rect.minX, dt: dt, profile: profile)
        y.motionStep(toward: rect.minY, dt: dt, profile: profile)
        width.motionStep(toward: rect.width, dt: dt, profile: profile)
        height.motionStep(toward: rect.height, dt: dt, profile: profile)
    }

    func isSettled(on rect: CGRect) -> Bool {
        x.isSettled(on: rect.minX) && y.isSettled(on: rect.minY)
            && width.isSettled(on: rect.width) && height.isSettled(on: rect.height)
    }
}

nonisolated private struct StudioLayoutSpring {
    private var screen: StudioRectSpring
    private var camera: StudioRectSpring
    private var radius: DampedSpring
    private var screenOpacity: DampedSpring
    private var cameraOpacity: DampedSpring
    private var cameraCutout: DampedSpring
    private var cameraSquircle: DampedSpring
    private var cameraBubble: DampedSpring

    init(_ frame: RecordingCameraLayoutFrame) {
        screen = StudioRectSpring(frame.screenRect)
        camera = StudioRectSpring(frame.cameraRect)
        radius = DampedSpring(position: frame.cameraCornerRadius)
        screenOpacity = DampedSpring(position: frame.screenOpacity)
        cameraOpacity = DampedSpring(position: frame.cameraOpacity)
        cameraCutout = DampedSpring(position: frame.cameraCutout)
        cameraSquircle = DampedSpring(position: frame.cameraSquircle)
        cameraBubble = DampedSpring(position: frame.cameraBubble)
    }

    var frame: RecordingCameraLayoutFrame {
        RecordingCameraLayoutFrame(
            screenRect: screen.rect, screenOpacity: screenOpacity.position,
            cameraRect: camera.rect, cameraCornerRadius: radius.position, cameraOpacity: cameraOpacity.position,
            cameraCutout: min(max(cameraCutout.position, 0), 1),
            cameraSquircle: min(max(cameraSquircle.position, 0), 1),
            cameraBubble: min(max(cameraBubble.position, 0), 1)
        )
    }

    mutating func step(toward frame: RecordingCameraLayoutFrame, dt: Double) {
        screen.step(toward: frame.screenRect, dt: dt)
        camera.step(toward: frame.cameraRect, dt: dt)
        radius.motionStep(toward: frame.cameraCornerRadius, dt: dt)
        screenOpacity.motionStep(toward: frame.screenOpacity, dt: dt)
        cameraOpacity.motionStep(toward: frame.cameraOpacity, dt: dt)
        cameraCutout.motionStep(toward: frame.cameraCutout, dt: dt)
        cameraSquircle.motionStep(toward: frame.cameraSquircle, dt: dt)
        cameraBubble.motionStep(toward: frame.cameraBubble, dt: dt)
    }

    func isSettled(on frame: RecordingCameraLayoutFrame) -> Bool {
        screen.isSettled(on: frame.screenRect) && camera.isSettled(on: frame.cameraRect)
            && radius.isSettled(on: frame.cameraCornerRadius)
            && screenOpacity.isSettled(on: frame.screenOpacity) && cameraOpacity.isSettled(on: frame.cameraOpacity)
            && cameraCutout.isSettled(on: frame.cameraCutout)
            && cameraSquircle.isSettled(on: frame.cameraSquircle)
            && cameraBubble.isSettled(on: frame.cameraBubble)
    }
}

private extension DampedSpring {
    nonisolated mutating func motionStep(toward target: Double, dt: Double, profile: SpringConstant = ViewportTimeline.motionProfile) {
        step(toward: target, using: profile, dt: dt)
        if isSettled(on: target) { snap(to: target) }
    }

    nonisolated func isSettled(on target: Double) -> Bool {
        abs(position - target) < 0.0001 && abs(velocity) < 0.0001
    }
}

private extension CGRect {
    nonisolated func motionLerp(_ other: CGRect, _ t: CGFloat) -> CGRect {
        CGRect(x: minX + (other.minX - minX) * t, y: minY + (other.minY - minY) * t,
               width: width + (other.width - width) * t, height: height + (other.height - height) * t)
    }
}
