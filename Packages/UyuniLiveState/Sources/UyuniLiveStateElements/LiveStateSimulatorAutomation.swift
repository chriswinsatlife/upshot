#if canImport(UIKit)
import Darwin
import Foundation

@MainActor
enum LiveStateSimulatorAutomation {
    private typealias Getter = @convention(c) () -> Int32
    private typealias Setter = @convention(c) (Int32) -> Void

    private static let library: UnsafeMutableRawPointer? = {
        #if targetEnvironment(simulator)
        guard let root = ProcessInfo.processInfo.environment["IPHONE_SIMULATOR_ROOT"] else { return nil }
        return dlopen("\(root)/usr/lib/libAccessibility.dylib", RTLD_NOW)
        #else
        return nil
        #endif
    }()
    nonisolated(unsafe) private static var restore: (() -> Void)?
    private static var restoresAtExit = false

    static func whileOn<Result>(_ work: @MainActor () async -> Result) async -> Result {
        turnOn()
        defer { turnOff() }
        return await work()
    }

    private static func turnOn() {
        guard restore == nil, let library, let getter = dlsym(library, "_AXSAutomationEnabled"), let setter = dlsym(library, "_AXSSetAutomationEnabled") else { return }
        let set = unsafeBitCast(setter, to: Setter.self)
        guard unsafeBitCast(getter, to: Getter.self)() == 0 else { return }
        restore = { set(0) }
        if !restoresAtExit {
            restoresAtExit = true
            atexit { LiveStateSimulatorAutomation.restoreSetting() }
        }
        set(1)
    }

    private static func turnOff() {
        Self.restoreSetting()
    }

    nonisolated private static func restoreSetting() {
        restore?()
        restore = nil
    }
}
#endif
