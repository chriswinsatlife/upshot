import CoreImage
import CoreML
import Foundation
import ImageIO

struct GalleryItem: Decodable {
    let id: String
    let path: String
}

struct QueryResult: Encodable {
    let query_index: Int
    let query: String
    let target_id: String
    let target_rank: Int
    let top_ids: [String]
    let ranked_ids: [String]
}

struct RunOutput: Encodable {
    let model: String
    let preprocessing: String
    let image_size: Int
    let gallery_count: Int
    let image_seconds_total: Double
    let image_failures: [String]
    let results: [QueryResult]
}

func argument(_ name: String) -> String {
    let arguments = CommandLine.arguments
    guard let index = arguments.firstIndex(of: name), index + 1 < arguments.count else {
        FileHandle.standardError.write(Data("missing \(name)\n".utf8))
        exit(2)
    }
    return arguments[index + 1]
}

func compiledModel(_ packageURL: URL, cacheDirectory: URL) throws -> MLModel {
    let compiledURL = cacheDirectory.appendingPathComponent(packageURL.deletingPathExtension().lastPathComponent + ".mlmodelc")
    if !FileManager.default.fileExists(atPath: compiledURL.path) {
        let temporaryURL = try MLModel.compileModel(at: packageURL)
        try FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
        try FileManager.default.moveItem(at: temporaryURL, to: compiledURL)
    }
    let configuration = MLModelConfiguration()
    configuration.computeUnits = .all
    return try MLModel(contentsOf: compiledURL, configuration: configuration)
}

func normalizedVector(_ array: MLMultiArray) -> [Float] {
    var values = [Float](repeating: 0, count: array.count)
    for index in 0..<array.count {
        values[index] = array[index].floatValue
    }
    let magnitude = sqrt(values.reduce(0) { $0 + $1 * $1 })
    return magnitude > 0 ? values.map { $0 / magnitude } : values
}

func squareImage(_ image: CIImage, mode: String, context: CIContext) -> CIImage {
    let extent = image.extent
    let side = mode == "crop" ? min(extent.width, extent.height) : max(extent.width, extent.height)
    if mode == "crop" {
        let x = round((extent.width - side) / 2)
        let y = round((extent.height - side) / 2)
        return image.cropped(to: CGRect(x: extent.minX + x, y: extent.minY + y, width: side, height: side))
            .transformed(by: CGAffineTransform(translationX: -(extent.minX + x), y: -(extent.minY + y)))
    }
    var averageColor = CIColor(red: 0, green: 0, blue: 0)
    if let filter = CIFilter(name: "CIAreaAverage", parameters: [kCIInputImageKey: image, kCIInputExtentKey: CIVector(cgRect: extent)]),
       let output = filter.outputImage {
        var pixel = [UInt8](repeating: 0, count: 4)
        context.render(output, toBitmap: &pixel, rowBytes: 4, bounds: CGRect(x: 0, y: 0, width: 1, height: 1), format: .RGBA8, colorSpace: CGColorSpaceCreateDeviceRGB())
        averageColor = CIColor(red: CGFloat(pixel[0]) / 255, green: CGFloat(pixel[1]) / 255, blue: CGFloat(pixel[2]) / 255)
    }
    let background = CIImage(color: averageColor).cropped(to: CGRect(x: 0, y: 0, width: side, height: side))
    let offsetX = round((side - extent.width) / 2) - extent.minX
    let offsetY = round((side - extent.height) / 2) - extent.minY
    return image.transformed(by: CGAffineTransform(translationX: offsetX, y: offsetY)).composited(over: background)
}

func pixelBuffer(path: String, size: Int, mode: String, context: CIContext) -> CVPixelBuffer? {
    guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil),
          let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, [
              kCGImageSourceCreateThumbnailFromImageAlways: true,
              kCGImageSourceThumbnailMaxPixelSize: 1024,
              kCGImageSourceCreateThumbnailWithTransform: true,
          ] as CFDictionary) else {
        return nil
    }
    let square = squareImage(CIImage(cgImage: thumbnail), mode: mode, context: context)
    let scale = CGFloat(size) / square.extent.width
    let resized = square.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
    var buffer: CVPixelBuffer?
    CVPixelBufferCreate(nil, size, size, kCVPixelFormatType_32ARGB, nil, &buffer)
    guard let buffer else { return nil }
    context.render(resized, to: buffer, bounds: CGRect(x: 0, y: 0, width: size, height: size), colorSpace: CGColorSpaceCreateDeviceRGB())
    return buffer
}

let modelsDirectory = URL(fileURLWithPath: argument("--models"))
let variant = argument("--variant")
let mode = argument("--mode")
let size = Int(argument("--size"))!
let galleryURL = URL(fileURLWithPath: argument("--gallery"))
let targetsURL = URL(fileURLWithPath: argument("--targets"))
let queriesURL = URL(fileURLWithPath: argument("--queries"))
let outputURL = URL(fileURLWithPath: argument("--output"))

let compiledDirectory = modelsDirectory.appendingPathComponent("compiled")
let imageModel = try compiledModel(modelsDirectory.appendingPathComponent("mobileclip_\(variant)_image.mlpackage"), cacheDirectory: compiledDirectory)
let textModel = try compiledModel(modelsDirectory.appendingPathComponent("mobileclip_\(variant)_text.mlpackage"), cacheDirectory: compiledDirectory)
let imageInputName = imageModel.modelDescription.inputDescriptionsByName.keys.first!
let textInputName = textModel.modelDescription.inputDescriptionsByName.keys.first!
let imageOutputName = imageModel.modelDescription.outputDescriptionsByName.keys.first!
let textOutputName = textModel.modelDescription.outputDescriptionsByName.keys.first!
FileHandle.standardError.write(Data("image input \(imageInputName) output \(imageOutputName); text input \(textInputName) output \(textOutputName)\n".utf8))

let gallery = try JSONDecoder().decode([GalleryItem].self, from: Data(contentsOf: galleryURL))
let targets = try JSONDecoder().decode([GalleryItem].self, from: Data(contentsOf: targetsURL))
let context = CIContext()
var galleryIDs: [String] = []
var galleryVectors: [[Float]] = []
var failures: [String] = []
let imageStart = Date()
for item in gallery {
    guard let buffer = pixelBuffer(path: item.path, size: size, mode: mode, context: context) else {
        failures.append(item.id)
        continue
    }
    let input = try MLDictionaryFeatureProvider(dictionary: [imageInputName: MLFeatureValue(pixelBuffer: buffer)])
    let output = try imageModel.prediction(from: input)
    galleryIDs.append(item.id)
    galleryVectors.append(normalizedVector(output.featureValue(for: imageOutputName)!.multiArrayValue!))
}
let imageSeconds = Date().timeIntervalSince(imageStart)

let tokenizer = CLIPTokenizer()
let queryLines = try String(contentsOf: queriesURL, encoding: .utf8).split(separator: "\n")
var results: [QueryResult] = []
for line in queryLines {
    let fields = line.split(separator: "\t", maxSplits: 1)
    let queryIndex = Int(fields[0])!
    let query = String(fields[1])
    let tokens = tokenizer.encode_full(text: query.lowercased())
    let tokenArray = try MLMultiArray(shape: [1, 77], dataType: .int32)
    for (index, token) in tokens.enumerated() {
        tokenArray[index] = NSNumber(value: token)
    }
    let output = try textModel.prediction(from: MLDictionaryFeatureProvider(dictionary: [textInputName: MLFeatureValue(multiArray: tokenArray)]))
    let queryVector = normalizedVector(output.featureValue(for: textOutputName)!.multiArrayValue!)
    let scores = galleryVectors.map { vector in zip(vector, queryVector).reduce(Float(0)) { $0 + $1.0 * $1.1 } }
    let order = scores.indices.sorted { scores[$0] > scores[$1] }
    let targetID = targets[queryIndex].id
    let rank = (order.firstIndex { galleryIDs[$0] == targetID } ?? -1) + 1
    results.append(QueryResult(query_index: queryIndex, query: query, target_id: targetID, target_rank: rank, top_ids: order.prefix(10).map { galleryIDs[$0] }, ranked_ids: order.map { galleryIDs[$0] }))
}

let run = RunOutput(model: "MobileCLIP-\(variant)", preprocessing: mode, image_size: size, gallery_count: galleryIDs.count, image_seconds_total: imageSeconds, image_failures: failures, results: results)
let encoder = JSONEncoder()
encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
try encoder.encode(run).write(to: outputURL)
FileHandle.standardError.write(Data("done \(galleryIDs.count) images in \(Int(imageSeconds))s\n".utf8))
