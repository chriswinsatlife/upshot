import CoreGraphics
import CryptoKit
import Foundation
import ImageIO

nonisolated enum CaptureImageFingerprint {
    static func pixels(at url: URL) -> String? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              let pixels = image.dataProvider?.data else { return nil }
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let orientation = properties?[kCGImagePropertyOrientation] as? Int ?? 1
        let header = "\(image.width):\(image.height):\(image.bitsPerComponent):\(image.bitsPerPixel):\(image.bytesPerRow):\(image.bitmapInfo.rawValue):\(image.renderingIntent.rawValue):\(orientation)"
        var digest = SHA256()
        digest.update(data: Data(header.utf8))
        if let profile = image.colorSpace?.copyICCData() { digest.update(data: profile as Data) }
        digest.update(data: pixels as Data)
        return digest.finalize().map { String(format: "%02x", $0) }.joined()
    }
}
