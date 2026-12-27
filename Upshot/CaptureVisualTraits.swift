import CoreGraphics
import CoreImage
import CoreImage.CIFilterBuiltins
import Vision

nonisolated enum CaptureVisualTraits {
    struct Result: Sendable {
        var appearance: CaptureAppearance?
        var colors: [CaptureColor]
        var imageLabels: [String]
        var colorsSucceeded = false
        var labelsSucceeded = false
    }

    private static let clusterCount = 8
    private static let measuringSize: CGFloat = 256
    private static let minimumColorShare = 0.02
    private static let appearanceShare = 0.6
    private static let darkLuminance = 0.3
    private static let lightLuminance = 0.7
    private static let maximumImageLabels = 5
    private static let labelPrecision: Float = 0.9
    private static let labelRecall: Float = 0.1
    private static let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!
    private static let context = CIContext(options: [.workingColorSpace: sRGB, .outputColorSpace: sRGB])

    static func measure(_ image: CGImage) -> Result {
        let colors = dominantColors(of: image)
        let labels = imageLabels(of: image)
        return Result(appearance: appearance(of: colors ?? []), colors: colors ?? [], imageLabels: labels ?? [],
            colorsSucceeded: colors != nil, labelsSucceeded: labels != nil)
    }

    private static func dominantColors(of image: CGImage) -> [CaptureColor]? {
        let scale = min(1, measuringSize / CGFloat(max(image.width, image.height)))
        let input = CIImage(cgImage: image).transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let filter = CIFilter.kMeans()
        filter.inputImage = input
        filter.extent = input.extent
        filter.count = clusterCount
        filter.passes = 10
        filter.perceptual = false
        guard let output = filter.outputImage else { return nil }
        var pixels = [Float](repeating: 0, count: clusterCount * 4)
        context.render(output, toBitmap: &pixels, rowBytes: clusterCount * 4 * MemoryLayout<Float>.size,
                       bounds: CGRect(x: 0, y: 0, width: clusterCount, height: 1), format: .RGBAf, colorSpace: sRGB)
        let clusters = (0..<clusterCount).map { index in
            (red: Double(pixels[index * 4]), green: Double(pixels[index * 4 + 1]),
             blue: Double(pixels[index * 4 + 2]), share: Double(pixels[index * 4 + 3]))
        }
        let total = clusters.reduce(0) { $0 + $1.share }
        guard total > 0 else { return nil }
        return clusters
            .map { cluster in
                CaptureColor(
                    hex: hex(red: cluster.red, green: cluster.green, blue: cluster.blue),
                    name: name(red: cluster.red, green: cluster.green, blue: cluster.blue),
                    share: (cluster.share / total * 1000).rounded() / 1000
                )
            }
            .filter { $0.share >= minimumColorShare }
            .sorted { $0.share > $1.share }
    }

    private static func appearance(of colors: [CaptureColor]) -> CaptureAppearance? {
        guard !colors.isEmpty else { return nil }
        var darkShare = 0.0
        var lightShare = 0.0
        for color in colors {
            guard let luminance = luminance(hex: color.hex) else { continue }
            if luminance < darkLuminance { darkShare += color.share }
            if luminance > lightLuminance { lightShare += color.share }
        }
        if darkShare >= appearanceShare { return .dark }
        if lightShare >= appearanceShare { return .light }
        return .mixed
    }

    private static func imageLabels(of image: CGImage) -> [String]? {
        let request = VNClassifyImageRequest()
        do {
            try VNImageRequestHandler(cgImage: image).perform([request])
        } catch {
            AppLog.event("library", "capture_library_image_classification_failed", fields: ["error": AppLog.error(error)])
            return nil
        }
        guard let results = request.results else { return nil }
        return results
            .filter { $0.hasMinimumPrecision(labelPrecision, forRecall: labelRecall) }
            .sorted { $0.confidence > $1.confidence }
            .prefix(maximumImageLabels)
            .map { $0.identifier.replacingOccurrences(of: "_", with: " ") }
    }

    static let colorNames = ["black", "white", "gray", "brown", "red", "orange", "yellow", "green", "teal", "blue", "purple", "pink"]

    static func name(red: Double, green: Double, blue: Double) -> String {
        let maximum = max(red, green, blue)
        let minimum = min(red, green, blue)
        let chroma = maximum - minimum
        let saturation = maximum == 0 ? 0 : chroma / maximum
        if chroma < 0.08 || saturation < 0.15 {
            if maximum < 0.2 { return "black" }
            if maximum > 0.85 { return "white" }
            return "gray"
        }
        var hue: Double
        if maximum == red {
            hue = (green - blue) / chroma
        } else if maximum == green {
            hue = (blue - red) / chroma + 2
        } else {
            hue = (red - green) / chroma + 4
        }
        hue = (hue * 60).truncatingRemainder(dividingBy: 360)
        if hue < 0 { hue += 360 }
        switch hue {
        case 15..<45: return maximum < 0.6 ? "brown" : "orange"
        case 45..<70: return maximum < 0.5 ? "brown" : "yellow"
        case 70..<165: return "green"
        case 165..<195: return "teal"
        case 195..<255: return "blue"
        case 255..<290: return "purple"
        case 290..<345: return "pink"
        default: return "red"
        }
    }

    private static func hex(red: Double, green: Double, blue: Double) -> String {
        func byte(_ value: Double) -> Int { Int((min(max(value, 0), 1) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", byte(red), byte(green), byte(blue))
    }

    private static func luminance(hex: String) -> Double? {
        guard hex.count == 7, let value = Int(hex.dropFirst(), radix: 16) else { return nil }
        let red = Double((value >> 16) & 0xFF) / 255
        let green = Double((value >> 8) & 0xFF) / 255
        let blue = Double(value & 0xFF) / 255
        return 0.2126 * red + 0.7152 * green + 0.0722 * blue
    }
}
