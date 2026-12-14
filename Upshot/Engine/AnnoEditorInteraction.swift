import AppKit
import Foundation

extension AnnoEditor {

    func pointerDown(_ pointer: PointerInfo) {
        if let editingId = editingTextId, hitShape(at: pointer.pagePoint)?.id != editingId {
            stopEditingText()
        }

        if tool != .select, beginExistingAnnotationInteraction(pointer) {
            notifyChanged()
            return
        }

        switch tool {
        case .select:
            beginSelectInteraction(pointer)
        case .freehand:
            beginDrawing(pointer)
        case .text:
            if let shape = hitShape(at: pointer.pagePoint), shape.isText {
                startEditingText(shape.id)
            } else {
                createText(at: pointer.pagePoint)
            }
        case .rectangle, .filledRectangle, .ellipse, .highlight, .blur, .pixelate, .highlighter:
            beginBoxShape(pointer)
        case .numberedCircle:
            createNumberedCircle(at: pointer.pagePoint)
        case .line, .arrow, .measure:
            beginArrow(pointer)
        }
        notifyChanged()
    }

    private func beginExistingAnnotationInteraction(_ pointer: PointerInfo) -> Bool {
        if beginSelectionHandleInteraction(pointer) {
            AppLog.event("annotation", "annotation_existing_pressed", fields: ["tool": tool.rawValue, "target": "handle"])
            return true
        }
        guard let shape = hitShape(at: pointer.pagePoint) else {
            guard canDragSelectionBackground,
                  let bounds = selectionBounds,
                  pointInPolygon(pointer.pagePoint, bounds.pageCorners) else { return false }
            markUndo()
            setInteraction(.translating(origin: pointer.pagePoint, initial: initialPositions()))
            AppLog.event("annotation", "annotation_existing_pressed", fields: ["tool": tool.rawValue, "target": "selection_bounds"])
            return true
        }
        beginShapeInteraction(shape, pointer: pointer)
        AppLog.event("annotation", "annotation_existing_pressed", fields: ["tool": tool.rawValue, "target": "annotation"])
        return true
    }

    private func beginSelectionHandleInteraction(_ pointer: PointerInfo) -> Bool {
        guard let handle = handle(at: pointer.screenPoint), let bounds = selectionBounds else { return false }
        switch handle {
        case .arrowStart, .arrowMiddle, .arrowEnd:
            guard let shape = selectedShapes.first else { return true }
            markUndo()
            setInteraction(.draggingArrowHandle(id: shape.id, handle: handle))
        case .rotate:
            markUndo()
            let center = bounds.pageCenter
            setInteraction(.rotating(
                center: center,
                startAngle: Vec.angle(center, pointer.pagePoint),
                initial: document.snapshot()
            ))
        default:
            markUndo()
            setInteraction(.resizing(handle: handle, bounds: bounds, initial: document.snapshot()))
        }
        return true
    }

    private func beginShapeInteraction(_ shape: AnnoShape, pointer: PointerInfo) {
        let wasSelected = selectedIds == [shape.id]
        textEditCandidateId = shape.isText && !pointer.shift && (tool == .text || wasSelected) ? shape.id : nil
        if pointer.shift {
            if selectedIds.contains(shape.id) {
                selectedIds.remove(shape.id)
            } else {
                selectedIds.insert(shape.id)
            }
        } else if !selectedIds.contains(shape.id) {
            selectedIds = [shape.id]
        }
        guard !selectedIds.isEmpty else { return }
        markUndo()
        setInteraction(.translating(origin: pointer.pagePoint, initial: initialPositions()))
    }

    private func beginSelectInteraction(_ pointer: PointerInfo) {
        if beginSelectionHandleInteraction(pointer) { return }

        if let shape = hitShape(at: pointer.pagePoint) {
            beginShapeInteraction(shape, pointer: pointer)
            return
        }

        if canDragSelectionBackground,
           let bounds = selectionBounds,
           pointInPolygon(pointer.pagePoint, bounds.pageCorners) {
            markUndo()
            setInteraction(.translating(origin: pointer.pagePoint, initial: initialPositions()))
            return
        }

        if !pointer.shift { selectedIds.removeAll() }
        setInteraction(.brushing(origin: pointer.pagePoint))
        setBrush(Box(pointer.pagePoint.x, pointer.pagePoint.y, 0, 0))
    }

    private func initialPositions() -> [AnnoShapeID: Vec] {
        var initial: [AnnoShapeID: Vec] = [:]
        for id in selectedIds {
            if let shape = document.shape(id) { initial[id] = Vec(shape.x, shape.y) }
        }
        return initial
    }

    private var canDragSelectionBackground: Bool {
        if selectedIds.isEmpty { return false }
        if selectedIds.count > 1 { return true }
        guard let shape = selectedShapes.first else { return false }
        return !shape.isArrow
    }


    private func beginDrawing(_ pointer: PointerInfo) {
        markUndo()
        var props = DrawProps()
        props.swatch = currentSwatch
        props.strokeWidth = pageStrokeWidth(currentStrokeWidth)
        props.isPen = pointer.isPen
        props.smoothing = UpshotPreferences.annotationDrawingSmoothing
        props.points = [Vec(0, 0, pointer.isPen ? pointer.pressure : 0.5)]
        let shape = AnnoShape(x: pointer.pagePoint.x, y: pointer.pagePoint.y, castsShadow: UpshotPreferences.annotationObjectShadows, kind: .draw(props))
        straightStrokeAnchorIndex = nil
        document.add(shape)
        setInteraction(.drawing(id: shape.id, origin: pointer.pagePoint))
    }

    private func beginBoxShape(_ pointer: PointerInfo) {
        markUndo()
        let kind: AnnoShapeKind
        switch tool {
        case .rectangle, .filledRectangle, .ellipse, .highlighter:
            var props = GeoProps()
            props.geo = tool == .ellipse ? .ellipse : .rectangle
            props.fill = tool == .filledRectangle || tool == .highlighter ? .solid : .none
            props.isHighlighter = tool == .highlighter
            props.swatch = currentSwatch
            props.strokeWidth = pageStrokeWidth(currentStrokeWidth)
            props.w = 1
            props.h = 1
            kind = .geo(props)
        case .highlight:
            kind = .highlight(HighlightProps(w: 1, h: 1))
        default:
            var props = RedactionProps()
            props.kind = tool == .blur ? currentRedactionKind : .pixelate
            props.density = currentRedactionDensity
            props.w = 1
            props.h = 1
            kind = .redaction(props)
        }

        var shape = AnnoShape(x: pointer.pagePoint.x, y: pointer.pagePoint.y, castsShadow: UpshotPreferences.annotationObjectShadows, kind: kind)
        if tool == .highlighter {
            shape.opacity = 0.35
            highlighterDragRect = nil
        }
        document.add(shape)
        setInteraction(.creatingGeo(id: shape.id, origin: pointer.pagePoint))
    }

    private func beginArrow(_ pointer: PointerInfo) {
        markUndo()
        var props = ArrowProps()
        props.isMeasurement = tool == .measure
        props.swatch = currentSwatch
        props.strokeWidth = pageStrokeWidth(currentStrokeWidth)
        props.arrowheadStart = tool == .line || tool == .measure ? .none : currentArrowheadStart
        props.arrowheadEnd = tool == .line || tool == .measure ? .none : currentArrowheadEnd
        props.start = Vec(0, 0)
        props.end = Vec(0, 0)
        let shape = AnnoShape(x: pointer.pagePoint.x, y: pointer.pagePoint.y, castsShadow: UpshotPreferences.annotationObjectShadows, kind: .arrow(props))
        document.add(shape)
        if tool != .measure {
            bindTerminal(arrowId: shape.id, terminal: .start, at: pointer.pagePoint, precise: pointer.alt)
        }
        setInteraction(.creatingArrow(id: shape.id))
        updateCreationArrowDirection(optionHeld: pointer.alt)
    }

    func createNumberedCircle(at pagePoint: Vec) {
        markUndo()
        var props = NumberedProps()
        props.swatch = currentSwatch
        props.value = nextNumberedValue
        props.diameter = Swift.max(24, Double(Swift.max(viewport.imageSize.width, viewport.imageSize.height)) * 0.039)
        let shape = AnnoShape(
            x: pagePoint.x - props.diameter / 2,
            y: pagePoint.y - props.diameter / 2,
            castsShadow: UpshotPreferences.annotationObjectShadows,
            kind: .numbered(props)
        )
        document.add(shape)
        selectedIds = [shape.id]
        setInteraction(.idle)
    }

    var nextNumberedValue: Int {
        (document.shapes.compactMap { $0.numberedProps?.value }.max() ?? 0) + 1
    }


    func pointerMove(_ pointer: PointerInfo) {
        switch interaction {
        case .idle:
            return
        case let .drawing(id, origin):
            appendDrawPoint(id: id, origin: origin, pointer: pointer)
        case let .creatingGeo(id, origin):
            resizeBoxWhileCreating(id: id, origin: origin, pointer: pointer)
        case let .creatingArrow(id):
            updateArrowEnd(id: id, pointer: pointer)
        case let .brushing(origin):
            setBrush(Box.fromPoints([origin, pointer.pagePoint]))
        case let .translating(origin, initial):
            translate(origin: origin, initial: initial, pointer: pointer)
        case let .resizing(handle, bounds, initial):
            resize(handle: handle, bounds: bounds, initial: initial, pointer: limited(pointer))
        case let .rotating(center, startAngle, initial):
            rotate(center: center, startAngle: startAngle, initial: initial, pointer: pointer)
        case let .draggingArrowHandle(id, handle):
            dragArrowHandle(id: id, handle: handle, pointer: limited(pointer))
        }
        notifyChanged()
    }

    private func limited(_ pointer: PointerInfo) -> PointerInfo {
        guard let limits = pageLimits else { return pointer }
        var pointer = pointer
        pointer.pagePoint = Vec(
            Swift.min(Swift.max(pointer.pagePoint.x, limits.minX), limits.maxX),
            Swift.min(Swift.max(pointer.pagePoint.y, limits.minY), limits.maxY)
        )
        return pointer
    }


    func pointerUp(_ pointer: PointerInfo) {
        switch interaction {
        case let .drawing(id, origin):
            appendDrawPoint(id: id, origin: origin, pointer: pointer)
            document.update(id) { shape in
                if case var .draw(props) = shape.kind {
                    props.isComplete = true
                    AppLog.event("annotation", "annotation_freehand_committed", fields: ["points": String(describing: props.points.count), "smoothing": String(describing: props.smoothing ?? 0.62)])
                    if props.points.count > 3,
                       Vec.distMin(props.points[0], props.points[props.points.count - 1], props.strokeWidth * 2) {
                        props.isClosed = true
                    }
                    shape.kind = .draw(props)
                }
            }
            normalizeDrawOrigin(id)
            if let shape = document.shape(id), (shape.drawProps?.points.count ?? 0) < 2 {
                document.delete([id])
            }

        case let .creatingGeo(id, _):
            if document.shape(id)?.geoProps?.isHighlighter == true {
                commitSnappedHighlighter(id)
                break
            }
            if let props = document.shape(id)?.redactionProps {
                AppLog.event("annotation", "annotation_redaction_committed", fields: ["density": String(describing: props.density), "style": String(describing: props.kind.rawValue)])
            }
            if let shape = document.shape(id), let size = boxSize(of: shape), size.width <= 2, size.height <= 2 {
                let fallback = Swift.max(48, Double(Swift.max(viewport.imageSize.width, viewport.imageSize.height)) * 0.08)
                setBoxSize(id, width: fallback, height: fallback)
            }
            selectedIds = [id]

        case let .creatingArrow(id):
            updateCreationArrowDirection(optionHeld: pointer.alt)
            if let properties = document.shape(id)?.arrowProps, properties.isMeasurement == true {
                AppLog.event("annotation", "annotation_measure_committed", fields: ["distance": String(describing: AnnotationMeasurement.distance(properties))])
            } else {
                AppLog.event("annotation", "annotation_arrow_committed", fields: ["inverse": String(describing: UpshotPreferences.annotationArrowDirectionIsInverted(optionHeld: pointer.alt))])
            }
            if let shape = document.shape(id), let props = shape.arrowProps,
               Vec.distMin(props.start, props.end, 4) {
                document.delete([id])
            } else {
                selectedIds = [id]
            }

        case let .brushing(origin):
            let box = Box.fromPoints([origin, pointer.pagePoint])
            let hits = shapes(in: box).map { $0.id }
            if pointer.shift {
                selectedIds.formUnion(hits)
            } else {
                selectedIds = Set(hits)
            }

        case .translating:
            let moved = !discardLastUndoIfDocumentUnchanged()
            if !moved, let id = textEditCandidateId, document.shape(id) != nil {
                AppLog.event("annotation", "annotation_text_edit_started", fields: ["tool": tool.rawValue, "trigger": "click"])
                textEditCandidateId = nil
                setInteraction(.idle)
                startEditingText(id)
            }

        case .resizing, .rotating, .draggingArrowHandle:
            discardLastUndoIfDocumentUnchanged()

        case .idle:
            break
        }

        textEditCandidateId = nil
        setInteraction(.idle)
        setBrush(nil)
        setHintedBinding(nil)
        notifyChanged()
    }


    private func appendDrawPoint(id: AnnoShapeID, origin: Vec, pointer: PointerInfo) {
        document.update(id) { shape in
            guard case var .draw(props) = shape.kind else { return }
            let local = Vec(
                pointer.pagePoint.x - origin.x,
                pointer.pagePoint.y - origin.y,
                pointer.isPen ? pointer.pressure : 0.5
            )
            guard pointer.shift else {
                straightStrokeAnchorIndex = nil
                if let last = props.points.last, Vec.distMin(last, local, 0.5) { return }
                props.points.append(local)
                shape.kind = .draw(props)
                return
            }
            let anchorIndex = Swift.min(straightStrokeAnchorIndex ?? props.points.count - 1, props.points.count - 1)
            straightStrokeAnchorIndex = anchorIndex
            let anchor = props.points[anchorIndex]
            let snapped = axisSnapped(from: anchor, to: local)
            let fitted = pointWithinPageLimits(from: Vec(origin.x + anchor.x, origin.y + anchor.y), toward: Vec(origin.x + snapped.x, origin.y + snapped.y))
            let end = Vec(fitted.x - origin.x, fitted.y - origin.y)
            props.points = Array(props.points[...anchorIndex]) + straightStrokePoints(from: anchor, to: Vec(end.x, end.y, local.z), spacing: Swift.max(1, props.strokeWidth / 2))
            shape.kind = .draw(props)
        }
    }

    private func straightStrokePoints(from anchor: Vec, to end: Vec, spacing: Double) -> [Vec] {
        let length = Vec.dist(anchor, end)
        guard length >= 0.5 else { return [] }
        let count = Swift.max(1, Int((length / spacing).rounded(.up)))
        return (1...count).map { step in
            let t = Double(step) / Double(count)
            return Vec(anchor.x + (end.x - anchor.x) * t, anchor.y + (end.y - anchor.y) * t, anchor.z + (end.z - anchor.z) * t)
        }
    }

    private func normalizeDrawOrigin(_ id: AnnoShapeID) {
        document.update(id) { shape in
            guard case var .draw(props) = shape.kind, let first = props.points.first else { return }
            guard first.x != 0 || first.y != 0 else { return }
            let dx = first.x
            let dy = first.y
            props.points = props.points.map { Vec($0.x - dx, $0.y - dy, $0.z) }
            shape.x += dx
            shape.y += dy
            shape.kind = .draw(props)
        }
    }


    private func boxSize(of shape: AnnoShape) -> CGSize? {
        switch shape.kind {
        case let .geo(p): CGSize(width: p.w, height: p.h)
        case let .redaction(p): CGSize(width: p.w, height: p.h)
        case let .highlight(p): CGSize(width: p.w, height: p.h)
        default: nil
        }
    }

    private func setBoxSize(_ id: AnnoShapeID, width: Double, height: Double) {
        document.update(id) { shape in
            switch shape.kind {
            case var .geo(p):
                p.w = Swift.max(1, width)
                p.h = Swift.max(1, height)
                shape.kind = .geo(p)
            case var .redaction(p):
                p.w = Swift.max(1, width)
                p.h = Swift.max(1, height)
                shape.kind = .redaction(p)
            case var .highlight(p):
                p.w = Swift.max(1, width)
                p.h = Swift.max(1, height)
                shape.kind = .highlight(p)
            default:
                break
            }
        }
    }

    private func resizeBoxWhileCreating(id: AnnoShapeID, origin: Vec, pointer: PointerInfo) {
        var minX = Swift.min(origin.x, pointer.pagePoint.x)
        var minY = Swift.min(origin.y, pointer.pagePoint.y)
        var w = abs(pointer.pagePoint.x - origin.x)
        var h = abs(pointer.pagePoint.y - origin.y)

        if pointer.shift {
            var side = Swift.max(w, h)
            if let limits = pageLimits {
                let availableWidth = pointer.pagePoint.x < origin.x ? origin.x - limits.minX : limits.maxX - origin.x
                let availableHeight = pointer.pagePoint.y < origin.y ? origin.y - limits.minY : limits.maxY - origin.y
                side = Swift.max(0, Swift.min(side, availableWidth, availableHeight))
            }
            minX = pointer.pagePoint.x < origin.x ? origin.x - side : origin.x
            minY = pointer.pagePoint.y < origin.y ? origin.y - side : origin.y
            w = side
            h = side
        }

        if document.shape(id)?.geoProps?.isHighlighter == true {
            let dragRect = CGRect(x: minX, y: minY, width: w, height: h)
            highlighterDragRect = dragRect
            let boxes = matchingTextBoxes(in: dragRect)
            if let first = boxes.first {
                let bounds = boxes.dropFirst().reduce(first) { $0.union($1) }
                minX = bounds.minX
                minY = bounds.minY
                w = bounds.width
                h = bounds.height
            }
        }
        document.update(id) { shape in
            shape.x = minX
            shape.y = minY
        }
        setBoxSize(id, width: w, height: h)
    }


    func updateCreationArrowDirection(optionHeld: Bool) {
        guard tool == .arrow, case let .creatingArrow(id) = interaction else { return }
        let inverted = UpshotPreferences.annotationArrowDirectionIsInverted(optionHeld: optionHeld)
        document.update(id) { shape in
            guard case var .arrow(props) = shape.kind else { return }
            props.arrowheadStart = inverted ? currentArrowheadEnd : currentArrowheadStart
            props.arrowheadEnd = inverted ? currentArrowheadStart : currentArrowheadEnd
            shape.kind = .arrow(props)
        }
        notifyChanged()
    }

    private func updateArrowEnd(id: AnnoShapeID, pointer: PointerInfo) {
        updateCreationArrowDirection(optionHeld: pointer.alt)
        moveArrowTerminal(id: id, terminal: .end, to: pointer.pagePoint, angleSnapped: pointer.shift, precise: pointer.alt)
    }

    private func moveArrowTerminal(id: AnnoShapeID, terminal: ArrowTerminal, to pagePoint: Vec, angleSnapped: Bool, precise: Bool) {
        guard let shape = document.shape(id) else { return }
        var local = document.pointInShapeSpace(shape, pagePoint)
        if angleSnapped {
            for _ in 0..<2 {
                guard let current = document.shape(id) else { return }
                let terminals = ArrowShared.terminalsInArrowSpace(document, current, document.arrowBindings(id))
                let anchor = terminal == .end ? terminals.start : terminals.end
                let snapped = axisSnapped(from: anchor, to: document.pointInShapeSpace(current, pagePoint))
                let fitted = pointWithinPageLimits(from: current.pageTransform.applyToPoint(anchor), toward: current.pageTransform.applyToPoint(snapped))
                local = document.pointInShapeSpace(current, fitted)
                setArrowTerminal(id: id, terminal: terminal, local: local)
                bindTerminal(arrowId: id, terminal: terminal, at: current.pageTransform.applyToPoint(local), precise: true)
                guard let bound = document.shape(id) else { return }
                let placed = ArrowShared.terminalsInArrowSpace(document, bound, document.arrowBindings(id))
                if !Vec.distMin(terminal == .end ? placed.end : placed.start, local, 0.5) {
                    document.removeBinding(arrowId: id, terminal: terminal)
                    setHintedBinding(nil)
                }
            }
            return
        }
        setArrowTerminal(id: id, terminal: terminal, local: local)
        bindTerminal(arrowId: id, terminal: terminal, at: pagePoint, precise: precise)
    }

    private func setArrowTerminal(id: AnnoShapeID, terminal: ArrowTerminal, local: Vec) {
        document.update(id) { shape in
            guard case var .arrow(props) = shape.kind else { return }
            if terminal == .start { props.start = local } else { props.end = local }
            shape.kind = .arrow(props)
        }
    }

    private func pointWithinPageLimits(from anchor: Vec, toward point: Vec) -> Vec {
        guard let limits = pageLimits else { return point }
        let dx = point.x - anchor.x
        let dy = point.y - anchor.y
        var fraction = 1.0
        if dx > 0, point.x > limits.maxX { fraction = Swift.min(fraction, (limits.maxX - anchor.x) / dx) }
        if dx < 0, point.x < limits.minX { fraction = Swift.min(fraction, (limits.minX - anchor.x) / dx) }
        if dy > 0, point.y > limits.maxY { fraction = Swift.min(fraction, (limits.maxY - anchor.y) / dy) }
        if dy < 0, point.y < limits.minY { fraction = Swift.min(fraction, (limits.minY - anchor.y) / dy) }
        fraction = Swift.max(0, fraction)
        return Vec(anchor.x + dx * fraction, anchor.y + dy * fraction, point.z)
    }

    private func axisSnapped(from anchor: Vec, to point: Vec) -> Vec {
        let delta = Vec.sub(point, anchor)
        guard delta.len > 0 else { return point }
        let step = PI / 12
        let angle = (atan2(delta.y, delta.x) / step).rounded() * step
        return Vec.add(anchor, Vec.fromAngle(angle, delta.len))
    }

    private func bindTerminal(arrowId: AnnoShapeID, terminal: ArrowTerminal, at pagePoint: Vec, precise: Bool) {
        if document.shape(arrowId)?.arrowProps?.isMeasurement == true {
            document.removeBinding(arrowId: arrowId, terminal: terminal)
            setHintedBinding(nil)
            return
        }
        let target = document.shapes.reversed().first { shape in
            guard shape.id != arrowId, !shape.isArrow, !shape.isHighlight, !shape.isRedaction else { return false }
            let local = document.pointInShapeSpace(shape, pagePoint)
            return document.geometry(shape).hitTestPoint(
                local,
                margin: Swift.max(4, pageDistance(forScreen: 8)),
                hitInside: true
            )
        }

        guard let target else {
            document.removeBinding(arrowId: arrowId, terminal: terminal)
            setHintedBinding(nil)
            return
        }

        let localPoint = document.pointInShapeSpace(target, pagePoint)
        let bounds = document.geometry(target).bounds
        let normalizedAnchor = Vec(
            bounds.w == 0 ? 0.5 : (localPoint.x - bounds.x) / bounds.w,
            bounds.h == 0 ? 0.5 : (localPoint.y - bounds.y) / bounds.h
        )

        document.setBinding(ArrowBinding(
            arrowId: arrowId,
            toId: target.id,
            terminal: terminal,
            normalizedAnchor: normalizedAnchor,
            isPrecise: precise,
            isExact: false
        ))
        setHintedBinding(target.id)
    }


    private func translate(origin: Vec, initial: [AnnoShapeID: Vec], pointer: PointerInfo) {
        var dx = pointer.pagePoint.x - origin.x
        var dy = pointer.pagePoint.y - origin.y
        if pointer.shift {
            if abs(dx) > abs(dy) { dy = 0 } else { dx = 0 }
        }
        if let limits = pageLimits,
           let (firstID, firstStart) = initial.first,
           let first = document.shape(firstID) {
            let boxes = initial.keys.compactMap { document.pageBounds($0) }
            if !boxes.isEmpty {
                let current = Box.common(boxes)
                let startX = current.x - (first.x - firstStart.x)
                let startY = current.y - (first.y - firstStart.y)
                dx = Swift.max(limits.minX - startX, Swift.min(dx, limits.maxX - startX - current.w))
                dy = Swift.max(limits.minY - startY, Swift.min(dy, limits.maxY - startY - current.h))
            }
        }
        for (id, start) in initial {
            document.update(id) { shape in
                shape.x = start.x + dx
                shape.y = start.y + dy
            }
        }
    }


    private func resize(
        handle: AnnoSelectionHandle,
        bounds: AnnoSelectionBounds,
        initial: AnnoDocument.Snapshot,
        pointer: PointerInfo
    ) {
        guard let anchorNormalized = handle.anchor else { return }
        document.restore(initial)

        let pointerInSelection = bounds.transform.inverse.applyToPoint(pointer.pagePoint)
        let anchor = Vec(
            bounds.box.x + bounds.box.w * anchorNormalized.x,
            bounds.box.y + bounds.box.h * anchorNormalized.y
        )

        var scaleX = 1.0
        var scaleY = 1.0
        if handle.scalesX, bounds.box.w != 0 {
            let origin = bounds.box.x + bounds.box.w * (anchorNormalized.x > 0.5 ? 0 : 1)
            if origin != anchor.x { scaleX = (pointerInSelection.x - anchor.x) / (origin - anchor.x) }
        }
        if handle.scalesY, bounds.box.h != 0 {
            let origin = bounds.box.y + bounds.box.h * (anchorNormalized.y > 0.5 ? 0 : 1)
            if origin != anchor.y { scaleY = (pointerInSelection.y - anchor.y) / (origin - anchor.y) }
        }

        if pointer.shift, handle.isCorner {
            let s = abs(scaleX) > abs(scaleY) ? abs(scaleX) : abs(scaleY)
            scaleX = s * (scaleX < 0 ? -1 : 1)
            scaleY = s * (scaleY < 0 ? -1 : 1)
        }

        if abs(scaleX) < 0.01 { scaleX = scaleX < 0 ? -0.01 : 0.01 }
        if abs(scaleY) < 0.01 { scaleY = scaleY < 0 ? -0.01 : 0.01 }

        for id in selectedIds {
            applyScale(
                to: id, scaleX: scaleX, scaleY: scaleY,
                anchor: anchor, selectionTransform: bounds.transform,
                isWidthOnly: !handle.scalesY
            )
        }
    }

    private func applyScale(
        to id: AnnoShapeID,
        scaleX: Double,
        scaleY: Double,
        anchor: Vec,
        selectionTransform: Mat,
        isWidthOnly: Bool
    ) {
        guard let shape = document.shape(id) else { return }
        let toSelection = Mat.multiply(selectionTransform.inverse, shape.pageTransform)
        let originInSelection = toSelection.applyToPoint(Vec(0, 0))
        let scaledOrigin = Vec(
            anchor.x + (originInSelection.x - anchor.x) * scaleX,
            anchor.y + (originInSelection.y - anchor.y) * scaleY
        )
        let newPageOrigin = selectionTransform.applyToPoint(scaledOrigin)

        let relativeRotation = toSelection.rotation
        let cosr = abs(cos(relativeRotation))
        let sinr = abs(sin(relativeRotation))
        let sx = scaleX * cosr + scaleY * sinr
        let sy = scaleY * cosr + scaleX * sinr

        document.update(id) { shape in
            shape.x = newPageOrigin.x
            shape.y = newPageOrigin.y
            switch shape.kind {
            case var .geo(props):
                props.w = Swift.max(1, abs(props.w * sx))
                props.h = Swift.max(1, abs(props.h * sy))
                shape.kind = .geo(props)
            case var .redaction(props):
                props.w = Swift.max(1, abs(props.w * sx))
                props.h = Swift.max(1, abs(props.h * sy))
                shape.kind = .redaction(props)
            case var .highlight(props):
                props.w = Swift.max(1, abs(props.w * sx))
                props.h = Swift.max(1, abs(props.h * sy))
                shape.kind = .highlight(props)
            case var .numbered(props):
                props.diameter = Swift.max(8, abs(props.diameter * (abs(sx) + abs(sy)) / 2))
                shape.kind = .numbered(props)
            case var .draw(props):
                props.points = props.points.map { Vec($0.x * sx, $0.y * sy, $0.z) }
                shape.kind = .draw(props)
            case var .arrow(props):
                props.start = Vec(props.start.x * sx, props.start.y * sy)
                props.end = Vec(props.end.x * sx, props.end.y * sy)
                props.bend *= (abs(sx) + abs(sy)) / 2
                shape.kind = .arrow(props)
            case var .text(props):
                if isWidthOnly {
                    let width = props.autoSize ? Double(TextMeasure.measure(props).width) : props.w
                    props.w = Swift.max(TextMeasure.minWidth, abs(width * sx))
                    props.autoSize = false
                } else {
                    let uniform = (abs(sx) + abs(sy)) / 2
                    props.fontSize = Swift.max(4, props.fontSize * uniform)
                    if !props.autoSize {
                        props.w = Swift.max(TextMeasure.minWidth, props.w * uniform)
                    }
                }
                shape.kind = .text(props)
            }
        }
    }


    private func rotate(center: Vec, startAngle: Double, initial: AnnoDocument.Snapshot, pointer: PointerInfo) {
        document.restore(initial)
        var delta = Vec.angle(center, pointer.pagePoint) - startAngle
        if pointer.shift {
            delta = (delta / (PI / 12)).rounded() * (PI / 12)
        }
        for id in selectedIds {
            document.update(id) { shape in
                let rotated = Vec.rotWith(Vec(shape.x, shape.y), center, delta)
                shape.x = rotated.x
                shape.y = rotated.y
                shape.rotation += delta
            }
        }
    }


    private func dragArrowHandle(id: AnnoShapeID, handle: AnnoSelectionHandle, pointer: PointerInfo) {
        guard let shape = document.shape(id) else { return }
        let local = document.pointInShapeSpace(shape, pointer.pagePoint)

        switch handle {
        case .arrowStart:
            moveArrowTerminal(id: id, terminal: .start, to: pointer.pagePoint, angleSnapped: pointer.shift, precise: pointer.alt)
        case .arrowEnd:
            moveArrowTerminal(id: id, terminal: .end, to: pointer.pagePoint, angleSnapped: pointer.shift, precise: pointer.alt)
        case .arrowMiddle:
            guard shape.arrowProps?.isMeasurement != true else { return }
            let bindings = document.arrowBindings(id)
            let terminals = ArrowShared.terminalsInArrowSpace(document, shape, bindings)
            let mid = Vec.med(terminals.start, terminals.end)
            let delta = Vec.sub(terminals.end, terminals.start)
            guard delta.len > 0 else { return }
            let perpendicular = delta.uni.per
            var bend = -Vec.sub(local, mid).x * perpendicular.x - Vec.sub(local, mid).y * perpendicular.y
            if abs(bend) < ArrowConstants.minArrowBend / 2 { bend = 0 }
            document.update(id) { shape in
                guard case var .arrow(p) = shape.kind else { return }
                p.bend = bend
                shape.kind = .arrow(p)
            }
        default:
            break
        }
    }
}


extension AnnoEditor {
    func createText(at pagePoint: Vec) {
        markUndo()
        var props = TextProps()
        props.style = currentTextStyle
        props.swatch = currentSwatch
        props.fontSize = currentTextFontSize
        props.fontFamily = currentFontFamily
        props.isBold = currentTextIsBold
        props.isItalic = currentTextIsItalic
        props.isUnderline = currentTextIsUnderline
        props.align = currentTextAlign

        let size = AnnotationTextDecoration.size(props)
        let x: Double
        switch props.align {
        case .start: x = pagePoint.x
        case .middle: x = pagePoint.x - Double(size.width) / 2
        case .end: x = pagePoint.x - Double(size.width)
        }
        let shape = AnnoShape(x: x, y: pagePoint.y - Double(size.height) / 2, castsShadow: UpshotPreferences.annotationObjectShadows, kind: .text(props))
        document.add(shape)
        selectedIds = [shape.id]
        startEditingText(shape.id)
    }

    func startEditingText(_ id: AnnoShapeID) {
        guard let shape = document.shape(id), shape.isText else { return }
        editingTextId = id
        selectedIds = [id]
        onEditingTextChanged?(id)
        notifyChanged()
    }

    func stopEditingText() {
        guard let id = editingTextId else { return }
        editingTextId = nil
        if let shape = document.shape(id), let props = shape.textProps,
           props.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            document.delete([id])
            selectedIds.remove(id)
        }
        onEditingTextChanged?(nil)
        if let props = document.shape(id)?.textProps {
            AppLog.event("annotation", "annotation_text_committed", fields: ["style": String(describing: (props.style ?? .plain).rawValue)])
        }
        notifyChanged()
    }

    func updateEditingText(_ id: AnnoShapeID, to text: String) {
        guard let shape = document.shape(id), let props = shape.textProps, props.text != text else { return }

        let before = TextMeasure.measure(props)
        var next = props
        next.text = text
        let after = TextMeasure.measure(next)

        let widthDelta = Double(after.width - before.width)
        let delta: Vec?
        switch props.align {
        case .middle: delta = Vec(widthDelta / 2, 0)
        case .end: delta = Vec(widthDelta, 0)
        case .start: delta = nil
        }

        document.update(id) { shape in
            if let delta {
                let rotated = Vec.rot(delta, shape.rotation)
                shape.x -= rotated.x
                shape.y -= rotated.y
            }
            shape.kind = .text(next)
        }
        notifyChanged()
    }
}
