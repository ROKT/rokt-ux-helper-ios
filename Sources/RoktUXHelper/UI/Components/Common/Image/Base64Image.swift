import SwiftUI
import Combine
import DcuiSchema
import ImageIO

@available(iOS 15, *)
struct Base64Image: View {
    enum DecodeResult {
        case decoded(UIImage)
        case unsupportedFormat
        case rejected
    }

    private final class CachedDecodeResult {
        let result: DecodeResult

        init(_ result: DecodeResult) {
            self.result = result
        }
    }

    private static let decodeCache: NSCache<NSString, CachedDecodeResult> = {
        let cache = NSCache<NSString, CachedDecodeResult>()
        cache.countLimit = 64
        cache.totalCostLimit = 32 * 1024 * 1024
        return cache
    }()

    static func clearDecodeCache() {
        decodeCache.removeAllObjects()
    }

    /// Maximum encoded base64 payload size accepted for an inline `data:image/` URI (1 MiB).
    static let maxBase64PayloadBytes = 1_048_576
    /// Maximum width or height in pixels accepted for an inline base64 image.
    static let maxPixelDimension = 4_096
    /// Maximum total pixel area (`width * height`) accepted for an inline base64 image (4 megapixels).
    static let maxTotalPixels = 2_048 * 2_048

    let scale: ImageRenderScale?
    let altString: String
    let base64Image: UIImage

    /// Decodes a base64-encoded image string only when its encoded size and declared pixel
    /// dimensions fall within safe limits, checking `CGImageSource` header properties before
    /// allocating a bitmap.
    static func decode(base64String: String) -> UIImage? {
        if case .decoded(let image) = decodeResult(base64String: base64String) {
            return image
        }
        return nil
    }

    static func decode(data: Data) -> UIImage? {
        if case .decoded(let image) = decodeResult(data: data) {
            return image
        }
        return nil
    }

    /// Classifies a base64-encoded image payload as `.decoded`, `.unsupportedFormat` (in-limit
    /// payload that is not decodable base64 after percent-decoding and whitespace removal, or
    /// whose container type `ImageIO` does not recognise, such as SVG), or `.rejected` (empty,
    /// exceeding `maxBase64PayloadBytes`, corrupt raster header, or exceeding pixel dimension limits).
    static func decodeResult(base64String: String) -> DecodeResult {
        let trimmedPayload = base64String.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedPayload.isEmpty,
              trimmedPayload.utf8.count <= maxBase64PayloadBytes
        else {
            return .rejected
        }

        let cacheKey = trimmedPayload as NSString
        if let cached = decodeCache.object(forKey: cacheKey) {
            return cached.result
        }

        let normalizedPayload = (trimmedPayload.removingPercentEncoding ?? trimmedPayload)
            .filter { !$0.isWhitespace }
        let result: DecodeResult
        if let data = Data(base64Encoded: normalizedPayload) {
            if !data.isEmpty && data.count <= maxBase64PayloadBytes {
                result = decodeResult(data: data)
            } else {
                result = .rejected
            }
        } else {
            result = .unsupportedFormat
        }

        let cost: Int
        switch result {
        case .decoded(let image):
            if let cgImage = image.cgImage {
                cost = (cgImage.bytesPerRow * cgImage.height) + trimmedPayload.utf8.count
            } else {
                cost = trimmedPayload.utf8.count
            }
        case .unsupportedFormat, .rejected:
            cost = trimmedPayload.utf8.count
        }
        decodeCache.setObject(CachedDecodeResult(result), forKey: cacheKey, cost: cost)
        return result
    }

    static func decodeResult(data: Data) -> DecodeResult {
        decodeResult(
            data: data,
            maxBytes: maxBase64PayloadBytes,
            maxPixelDimension: maxPixelDimension,
            maxTotalPixels: maxTotalPixels
        )
    }

    static func decodeResult(
        data: Data,
        maxBytes: Int,
        maxPixelDimension: Int? = maxPixelDimension,
        maxTotalPixels: Int = maxTotalPixels
    ) -> DecodeResult {
        guard !data.isEmpty,
              data.count <= maxBytes
        else {
            return .rejected
        }

        let sourceOptions: [CFString: Any] = [
            kCGImageSourceShouldCache: false
        ]
        guard let imageSource = CGImageSourceCreateWithData(data as CFData, sourceOptions as CFDictionary),
              CGImageSourceGetType(imageSource) != nil
        else {
            return .unsupportedFormat
        }

        guard CGImageSourceGetCount(imageSource) > 0,
              let properties = CGImageSourceCopyPropertiesAtIndex(
                  imageSource,
                  0,
                  sourceOptions as CFDictionary
              ) as? [CFString: Any],
              let pixelWidth = properties[kCGImagePropertyPixelWidth] as? Int,
              let pixelHeight = properties[kCGImagePropertyPixelHeight] as? Int,
              isWithinPixelLimits(
                  width: pixelWidth,
                  height: pixelHeight,
                  maxDimension: maxPixelDimension,
                  maxArea: maxTotalPixels
              )
        else {
            return .rejected
        }

        let decodeOptions: [CFString: Any] = [
            kCGImageSourceShouldCache: false,
            kCGImageSourceShouldCacheImmediately: false
        ]
        guard let cgImage = CGImageSourceCreateImageAtIndex(imageSource, 0, decodeOptions as CFDictionary),
              isWithinPixelLimits(
                  width: cgImage.width,
                  height: cgImage.height,
                  maxDimension: maxPixelDimension,
                  maxArea: maxTotalPixels
              )
        else {
            return .rejected
        }

        return .decoded(UIImage(cgImage: cgImage, scale: 1.0, orientation: imageOrientation(from: properties)))
    }

    /// Divide rather than multiply so unchecked header dimensions cannot overflow.
    private static func isWithinPixelLimits(width: Int, height: Int, maxDimension: Int?, maxArea: Int) -> Bool {
        guard width > 0, height > 0, width <= maxArea/height else { return false }
        guard let maxDimension else { return true }
        return width <= maxDimension && height <= maxDimension
    }

    private static func imageOrientation(from properties: [CFString: Any]) -> UIImage.Orientation {
        guard let rawOrientation = (properties[kCGImagePropertyOrientation] as? NSNumber)?.uint32Value,
              let cgOrientation = CGImagePropertyOrientation(rawValue: rawOrientation)
        else {
            return .up
        }

        switch cgOrientation {
        case .up:
            return .up
        case .upMirrored:
            return .upMirrored
        case .down:
            return .down
        case .downMirrored:
            return .downMirrored
        case .leftMirrored:
            return .leftMirrored
        case .right:
            return .right
        case .rightMirrored:
            return .rightMirrored
        case .left:
            return .left
        }
    }

    var body: some View {
        Image(uiImage: base64Image)
            .scaleIfNeeded(scale: scale)
            .accessibilityLabel(altString)
            .accessibilityHidden(altString.isEmpty)
    }
}
