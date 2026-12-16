import Foundation
import ObjectiveC
import QuartzCore

#if canImport(AppKit)
import AppKit
public typealias LiveStatePlatformView = NSView
#elseif canImport(UIKit)
import UIKit
public typealias LiveStatePlatformView = UIView
#endif

public struct LiveStateAnimationReport: Equatable, Sendable {
    public enum Curve: Equatable, Sendable {
        case cubicBezier(Double, Double, Double, Double)
        case spring(mass: Double, stiffness: Double, damping: Double, initialVelocity: Double)
        case keyframes

        public static let linear = Curve.cubicBezier(0, 0, 1, 1)

        var fields: [String: Any] {
            switch self {
            case .cubicBezier(let x1, let y1, let x2, let y2): ["type": "cubicBezier", "controlPoints": [x1, y1, x2, y2]]
            case .spring(let mass, let stiffness, let damping, let velocity):
                ["type": "spring", "mass": mass, "stiffness": stiffness, "damping": damping, "initialVelocity": velocity]
            case .keyframes: ["type": "keyframes"]
            }
        }
    }

    public var property: String
    public var startUptime: Double
    public var duration: Double
    public var curve: Curve
    public var repeats: Bool

    public init(property: String, startUptime: Double, duration: Double, curve: Curve, repeats: Bool = false) {
        self.property = property
        self.startUptime = startUptime
        self.duration = duration
        self.curve = curve
        self.repeats = repeats
    }

    init?(animation: CAAnimation, key: String?, uptime: Double, defaultDuration: Double) {
        let speed = Double(animation.speed)
        let duration = (animation.duration > 0 ? animation.duration : defaultDuration) / (speed > 0 ? speed : 1)
        guard duration > 0, duration.isFinite else { return nil }
        self.init(property: (animation as? CAPropertyAnimation)?.keyPath ?? key ?? "unknown", startUptime: animation.beginTime > 0 ? animation.beginTime : uptime,
                  duration: duration, curve: Self.curve(of: animation), repeats: animation.repeatCount > 1 || animation.repeatDuration > 0)
    }

    public var fields: [String: Any] {
        var fields: [String: Any] = ["event": "live_state_animation", "property": property, "startUptime": startUptime, "duration": duration, "curve": curve.fields]
        if repeats { fields["repeats"] = true }
        return fields
    }

    private static func curve(of animation: CAAnimation) -> Curve {
        if let spring = animation as? CASpringAnimation {
            return .spring(mass: Double(spring.mass), stiffness: Double(spring.stiffness), damping: Double(spring.damping), initialVelocity: Double(spring.initialVelocity))
        }
        if animation is CAKeyframeAnimation { return .keyframes }
        guard let function = animation.timingFunction else { return .linear }
        var first: [Float] = [0, 0]
        var second: [Float] = [1, 1]
        function.getControlPoint(at: 1, values: &first)
        function.getControlPoint(at: 2, values: &second)
        func rounded(_ value: Float) -> Double { (Double(value) * 10000).rounded() / 10000 }
        return .cubicBezier(rounded(first[0]), rounded(first[1]), rounded(second[0]), rounded(second[1]))
    }
}

@MainActor
public enum LiveStateAnimationReports {
    public typealias Receiver = @MainActor (LiveStateAnimationReport, LiveStatePlatformView?) -> Void

    private static var receiver: Receiver?
    private static var isObserving = false

    public static func begin(_ receiver: @escaping Receiver) {
        self.receiver = receiver
        guard !isObserving,
              let original = class_getInstanceMethod(CALayer.self, #selector(CALayer.add(_:forKey:))),
              let replacement = class_getInstanceMethod(CALayer.self, #selector(CALayer.uyuniLiveStateAdd(_:forKey:))) else { return }
        method_exchangeImplementations(original, replacement)
        isObserving = true
    }

    public static func report(_ property: String, duration: Double, curve: LiveStateAnimationReport.Curve, delay: Double = 0, in view: LiveStatePlatformView? = nil) {
        receiver?(LiveStateAnimationReport(property: property, startUptime: ProcessInfo.processInfo.systemUptime + delay, duration: duration, curve: curve), view)
    }

    static func observed(_ animation: CAAnimation, key: String?, layer: CALayer) {
        guard let receiver, let owner = owner(of: layer), owner.window != nil,
              let report = LiveStateAnimationReport(animation: animation, key: key, uptime: ProcessInfo.processInfo.systemUptime,
                                                        defaultDuration: CATransaction.animationDuration()) else { return }
        receiver(report, owner)
    }

    private static func owner(of layer: CALayer) -> LiveStatePlatformView? {
        var candidate: CALayer? = layer
        while let current = candidate {
            if let view = current.delegate as? LiveStatePlatformView { return view }
            candidate = current.superlayer
        }
        return nil
    }
}

extension CALayer {
    @objc dynamic func uyuniLiveStateAdd(_ animation: CAAnimation, forKey key: String?) {
        uyuniLiveStateAdd(animation, forKey: key)
        guard Thread.isMainThread else { return }
        nonisolated(unsafe) let layer = self
        nonisolated(unsafe) let added = animation
        MainActor.assumeIsolated { LiveStateAnimationReports.observed(added, key: key, layer: layer) }
    }
}
