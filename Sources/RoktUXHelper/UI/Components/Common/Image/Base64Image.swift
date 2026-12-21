import CryptoKit
import SwiftUI
import Combine
import DcuiSchema
import ImageIO
import UIKit

private struct WeakRetainedHandle {
    weak var handle: Base64Image.RetainedDecodeHandle?
    let id: UInt64
    let byteCost: Int
    let evictable: Bool
}

private struct PendingDecodeJob {
    let id: UInt64
    var payload: String?
    var continuation: CheckedContinuation<Base64Image.DecodeResult, Never>?
    var work: (@Sendable (String) -> Base64Image.DecodeResult)?
}

@available(iOS 15, *)
struct Base64Image: View {
    enum DecodeResult: @unchecked Sendable {
        case decoded(UIImage)
        case unsupportedFormat
        case rejected
    }

    enum SyncDecodeAttempt {
        case resolved(DecodeResult)
        case needsAsyncDecode
    }

    private final class CachedDecodeResult {
        let result: DecodeResult

        init(_ result: DecodeResult) {
            self.result = result
        }
    }

    private final class CachedHeaderSize {
        let size: CGSize?

        init(_ size: CGSize?) {
            self.size = size
        }
    }

    private static let decodeCache: NSCache<NSString, CachedDecodeResult> = {
        let cache = NSCache<NSString, CachedDecodeResult>()
        cache.countLimit = 64
        cache.totalCostLimit = 32 * 1024 * 1024
        return cache
    }()

    private static let headerSizeCache: NSCache<NSString, CachedHeaderSize> = {
        let cache = NSCache<NSString, CachedHeaderSize>()
        cache.countLimit = 128
        return cache
    }()

    private static let learnedSizeCache: NSCache<NSString, CachedHeaderSize> = {
        let cache = NSCache<NSString, CachedHeaderSize>()
        cache.countLimit = 128
        return cache
    }()

    final class RetainedDecodeHandle: @unchecked Sendable {
        fileprivate let id: UInt64
        fileprivate let byteCost: Int
        fileprivate var storedResult: DecodeResult?

        fileprivate init(id: UInt64, byteCost: Int, result: DecodeResult?) {
            self.id = id
            self.byteCost = byteCost
            self.storedResult = result
        }

        var result: DecodeResult? {
            Base64Image.residentStore.result(for: self)
        }

        func release() {
            Base64Image.residentStore.release(self)
        }

        deinit {
            Base64Image.residentStore.release(self)
        }
    }

    private final class ResidentDecodeStore: @unchecked Sendable {
        private let lock = NSRecursiveLock()
        private var maxBytes: Int
        private var nextID: UInt64 = 1
        private var entries: [WeakRetainedHandle] = []
        private var totalBytes = 0
        private var memoryWarningObserver: NSObjectProtocol?

        init(maxBytes: Int) {
            self.maxBytes = max(0, maxBytes)
            memoryWarningObserver = NotificationCenter.default.addObserver(
                forName: UIApplication.didReceiveMemoryWarningNotification,
                object: nil,
                queue: nil
            ) { [weak self] _ in
                self?.evictEvictable()
            }
        }

        deinit {
            if let observer = memoryWarningObserver {
                NotificationCenter.default.removeObserver(observer)
            }
        }

        var currentResidentBytes: Int {
            lock.lock()
            defer { lock.unlock() }
            pruneDeadEntriesLocked()
            return totalBytes
        }

        var currentMaxBytes: Int {
            lock.lock()
            defer { lock.unlock() }
            return maxBytes
        }

        func setMaxBytes(_ limit: Int) {
            var evictedHandles: [RetainedDecodeHandle] = []
            lock.lock()
            maxBytes = max(0, limit)
            pruneDeadEntriesLocked()
            evictedHandles = evictUntilWithinBudgetLocked(additionalBytes: 0)
            lock.unlock()
            evictedHandles.removeAll()
        }

        func retain(_ result: DecodeResult, byteCost: Int, evictable: Bool) -> RetainedDecodeHandle {
            let cost = max(0, byteCost)
            if cost == 0 {
                return RetainedDecodeHandle(id: 0, byteCost: 0, result: result)
            }
            var evictedHandles: [RetainedDecodeHandle] = []
            let handle: RetainedDecodeHandle
            lock.lock()
            pruneDeadEntriesLocked()
            let id = nextID
            nextID &+= 1
            evictedHandles = evictUntilWithinBudgetLocked(additionalBytes: cost)
            if evictable && exceedsBudgetLocked(additionalBytes: cost) {
                handle = RetainedDecodeHandle(id: id, byteCost: 0, result: nil)
            } else {
                handle = RetainedDecodeHandle(id: id, byteCost: cost, result: result)
                entries.append(WeakRetainedHandle(handle: handle, id: id, byteCost: cost, evictable: evictable))
                totalBytes += cost
            }
            lock.unlock()
            evictedHandles.removeAll()
            return handle
        }

        func result(for handle: RetainedDecodeHandle) -> DecodeResult? {
            lock.lock()
            defer { lock.unlock() }
            return handle.storedResult
        }

        func release(_ handle: RetainedDecodeHandle) {
            guard handle.id != 0 else {
                lock.lock()
                handle.storedResult = nil
                lock.unlock()
                return
            }
            lock.lock()
            defer { lock.unlock() }
            handle.storedResult = nil
            if let index = entries.firstIndex(where: { $0.id == handle.id }) {
                totalBytes = max(0, totalBytes - entries[index].byteCost)
                entries.remove(at: index)
            }
        }

        func evictEvictable() {
            var evictedHandles: [RetainedDecodeHandle] = []
            lock.lock()
            pruneDeadEntriesLocked()
            var index = 0
            while index < entries.count {
                if !entries[index].evictable {
                    index += 1
                    continue
                }
                let evicted = entries.remove(at: index)
                totalBytes = max(0, totalBytes - evicted.byteCost)
                if let handle = evicted.handle {
                    handle.storedResult = nil
                    evictedHandles.append(handle)
                }
            }
            lock.unlock()
            evictedHandles.removeAll()
        }

        func clear() {
            var evictedHandles: [RetainedDecodeHandle] = []
            lock.lock()
            evictedHandles = evictAllLocked()
            lock.unlock()
            evictedHandles.removeAll()
        }

        private func exceedsBudgetLocked(additionalBytes: Int) -> Bool {
            let (projected, overflow) = totalBytes.addingReportingOverflow(additionalBytes)
            return overflow || projected > maxBytes
        }

        private func pruneDeadEntriesLocked() {
            entries.removeAll { entry in
                if entry.handle == nil {
                    totalBytes = max(0, totalBytes - entry.byteCost)
                    return true
                }
                return false
            }
        }

        private func evictUntilWithinBudgetLocked(additionalBytes: Int) -> [RetainedDecodeHandle] {
            var evictedHandles: [RetainedDecodeHandle] = []
            var index = 0
            while index < entries.count && exceedsBudgetLocked(additionalBytes: additionalBytes) {
                if !entries[index].evictable {
                    index += 1
                    continue
                }
                let evicted = entries.remove(at: index)
                totalBytes = max(0, totalBytes - evicted.byteCost)
                if let handle = evicted.handle {
                    handle.storedResult = nil
                    evictedHandles.append(handle)
                }
            }
            return evictedHandles
        }

        private func evictAllLocked() -> [RetainedDecodeHandle] {
            var evictedHandles: [RetainedDecodeHandle] = []
            for entry in entries {
                if let handle = entry.handle {
                    handle.storedResult = nil
                    evictedHandles.append(handle)
                }
            }
            entries.removeAll()
            totalBytes = 0
            return evictedHandles
        }
    }

    private final class DecodeScheduler: @unchecked Sendable {
        private let lock = NSLock()
        private let workerQueue = DispatchQueue(
            label: "com.rokt.uxhelper.base64-image-decode",
            qos: .userInitiated,
            attributes: .concurrent
        )
        private let maxConcurrent: Int
        private var activeCount = 0
        private var nextID: UInt64 = 1
        private var pending: [PendingDecodeJob] = []
        private var knownIDs: Set<UInt64> = []
        private var cancelledIDs: Set<UInt64> = []

        init(maxConcurrent: Int = 2) {
            self.maxConcurrent = max(1, maxConcurrent)
        }

        var pendingCount: Int {
            lock.lock()
            defer { lock.unlock() }
            return pending.count
        }

        func registerJobID() -> UInt64 {
            lock.lock()
            defer { lock.unlock() }
            let id = nextID
            nextID &+= 1
            knownIDs.insert(id)
            return id
        }

        func enqueue(
            id: UInt64,
            payload: String,
            continuation: CheckedContinuation<DecodeResult, Never>,
            work: @escaping @Sendable (String) -> DecodeResult
        ) {
            lock.lock()
            if cancelledIDs.remove(id) != nil {
                knownIDs.remove(id)
                lock.unlock()
                continuation.resume(returning: .rejected)
                return
            }
            let job = PendingDecodeJob(id: id, payload: payload, continuation: continuation, work: work)
            if activeCount < maxConcurrent {
                activeCount += 1
                lock.unlock()
                run(job)
            } else {
                pending.append(job)
                lock.unlock()
            }
        }

        func cancel(id: UInt64) {
            lock.lock()
            if let index = pending.firstIndex(where: { $0.id == id }) {
                var job = pending.remove(at: index)
                knownIDs.remove(id)
                cancelledIDs.remove(id)
                let continuation = job.continuation
                job.continuation = nil
                job.payload = nil
                job.work = nil
                lock.unlock()
                continuation?.resume(returning: .rejected)
                return
            }
            if knownIDs.contains(id) {
                cancelledIDs.insert(id)
            }
            lock.unlock()
        }

        private func run(_ job: PendingDecodeJob) {
            workerQueue.async { [weak self] in
                guard let self else {
                    job.continuation?.resume(returning: .rejected)
                    return
                }
                let result: DecodeResult
                if self.consumeCancellation(id: job.id) {
                    result = .rejected
                } else if let payload = job.payload, let work = job.work {
                    result = work(payload)
                } else {
                    result = .rejected
                }
                job.continuation?.resume(returning: result)
                self.finishAndStartNext(completedID: job.id)
            }
        }

        private func consumeCancellation(id: UInt64) -> Bool {
            lock.lock()
            defer { lock.unlock() }
            return cancelledIDs.remove(id) != nil
        }

        private func finishAndStartNext(completedID: UInt64) {
            lock.lock()
            knownIDs.remove(completedID)
            cancelledIDs.remove(completedID)
            if !pending.isEmpty {
                let nextJob = pending.removeFirst()
                lock.unlock()
                run(nextJob)
            } else {
                activeCount -= 1
                lock.unlock()
            }
        }
    }

    private static let decodeScheduler = DecodeScheduler(maxConcurrent: 2)
    private static let residentStore = ResidentDecodeStore(maxBytes: maxResidentDecodedBytes)
    private static let decodeObserverLock = NSLock()
    private static var decodeObserver: (@Sendable (Bool) -> Void)?

    static func clearDecodeCache() {
        decodeCache.removeAllObjects()
        headerSizeCache.removeAllObjects()
        learnedSizeCache.removeAllObjects()
    }

    static var residentDecodedBytes: Int {
        residentStore.currentResidentBytes
    }

    static var residentDecodedByteLimit: Int {
        residentStore.currentMaxBytes
    }

    static func estimatedBitmapByteCost(base64Payload: Substring) -> Int {
        guard let size = headerPixelSize(base64Payload: base64Payload) else { return 0 }
        let width = max(0, Int(ceil(size.width)))
        let height = max(0, Int(ceil(size.height)))
        let (pixels, pOverflow) = width.multipliedReportingOverflow(by: height)
        guard !pOverflow else { return Int.max }
        let (bytes, bOverflow) = pixels.multipliedReportingOverflow(by: 4)
        return bOverflow ? Int.max : bytes
    }

    static var pendingAsyncDecodeCount: Int {
        decodeScheduler.pendingCount
    }

    static func clearResidentDecodedImages() {
        residentStore.clear()
    }

    static func setResidentDecodedByteLimitForTesting(_ limit: Int) {
        residentStore.setMaxBytes(limit)
    }

    static func setDecodeThreadObserver(_ observer: (@Sendable (Bool) -> Void)?) {
        decodeObserverLock.lock()
        decodeObserver = observer
        decodeObserverLock.unlock()
    }

    static func retainDecodedResult(_ result: DecodeResult, evictable: Bool = true) -> RetainedDecodeHandle {
        residentStore.retain(result, byteCost: bitmapByteCost(of: result), evictable: evictable)
    }

    static func bitmapByteCost(of result: DecodeResult) -> Int {
        guard case .decoded(let image) = result else { return 0 }
        if let cgImage = image.cgImage {
            let (bytes, overflow) = cgImage.bytesPerRow.multipliedReportingOverflow(by: cgImage.height)
            return overflow ? Int.max : max(0, bytes)
        }
        let width = max(0, Int(ceil(image.size.width * image.scale)))
        let height = max(0, Int(ceil(image.size.height * image.scale)))
        let (pixels, pOverflow) = width.multipliedReportingOverflow(by: height)
        guard !pOverflow else { return Int.max }
        let (bytes, bOverflow) = pixels.multipliedReportingOverflow(by: 4)
        return bOverflow ? Int.max : bytes
    }

    /// Maximum encoded base64 payload size accepted for an inline `data:image/` URI (1 MiB).
    static let maxBase64PayloadBytes = 1_048_576
    /// Maximum width or height in pixels accepted for an inline base64 image.
    static let maxPixelDimension = 4_096
    /// Maximum total pixel area (`width * height`) accepted for an inline base64 image (4 megapixels).
    static let maxTotalPixels = 2_048 * 2_048
    static let maxSyncDecodePayloadBytes = 4_096
    static let maxSyncDecodeTotalPixels = 64 * 64
    static let maxResidentDecodedBytes = 32 * 1024 * 1024
    private static let maxHeaderProbeInitialBase64Bytes = 4_096
    private static let maxHeaderProbeFallbackBase64Bytes = 65_536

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
        decodeResult(base64Payload: base64String[...])
    }

    static func decodeResult(base64Payload: Substring) -> DecodeResult {
        decodeResult(base64Payload: base64Payload, materializeBitmap: false)
    }

    private static func decodeResult(base64Payload: Substring, materializeBitmap: Bool) -> DecodeResult {
        guard let trimmed = trimmedSlice(of: base64Payload),
              trimmed.utf8.count <= maxBase64PayloadBytes
        else {
            return .rejected
        }

        let key = cacheKey(for: trimmed)
        if let cached = decodeCache.object(forKey: key) {
            return cached.result
        }

        switch decodeNormalizedAndStore(
            trimmedPayload: trimmed,
            cacheKey: key,
            deferIfPixelAreaExceeds: nil,
            materializeBitmap: materializeBitmap
        ) {
        case .resolved(let result):
            return result
        case .needsAsyncDecode:
            return .rejected
        }
    }

    static func cachedDecodeResult(base64Payload: Substring) -> DecodeResult? {
        guard let trimmed = trimmedSlice(of: base64Payload),
              trimmed.utf8.count <= maxBase64PayloadBytes
        else {
            return .rejected
        }
        return decodeCache.object(forKey: cacheKey(for: trimmed))?.result
    }

    static func headerPixelSize(base64Payload: Substring) -> CGSize? {
        guard let trimmed = trimmedSlice(of: base64Payload),
              trimmed.utf8.count <= maxBase64PayloadBytes
        else {
            return nil
        }

        let headerKey = headerCacheKey(for: trimmed)
        let probedSize: CGSize?
        if let cached = headerSizeCache.object(forKey: headerKey) {
            probedSize = cached.size
        } else {
            let size = probeHeaderPixelSize(trimmedPayload: trimmed)
            headerSizeCache.setObject(CachedHeaderSize(size), forKey: headerKey)
            probedSize = size
        }

        if let probedSize {
            return probedSize
        }

        let fullKey = cacheKey(for: trimmed)
        if let learned = learnedSizeCache.object(forKey: fullKey) {
            return learned.size
        }
        if case .decoded(let image) = decodeCache.object(forKey: fullKey)?.result {
            learnedSizeCache.setObject(CachedHeaderSize(image.size), forKey: fullKey)
            return image.size
        }
        return nil
    }

    static func syncDecodeResultIfSmall(base64Payload: Substring) -> SyncDecodeAttempt {
        guard let trimmed = trimmedSlice(of: base64Payload),
              trimmed.utf8.count <= maxBase64PayloadBytes
        else {
            return .resolved(.rejected)
        }

        let key = cacheKey(for: trimmed)
        if let cached = decodeCache.object(forKey: key) {
            return .resolved(cached.result)
        }

        guard trimmed.utf8.count <= maxSyncDecodePayloadBytes else {
            return .needsAsyncDecode
        }

        return decodeNormalizedAndStore(
            trimmedPayload: trimmed,
            cacheKey: key,
            deferIfPixelAreaExceeds: maxSyncDecodeTotalPixels,
            materializeBitmap: false
        )
    }

    static func decodeResultAsync(base64String: String) async -> DecodeResult {
        if Task.isCancelled { return .rejected }
        let jobID = decodeScheduler.registerJobID()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                decodeScheduler.enqueue(id: jobID, payload: base64String, continuation: continuation) { payload in
                    decodeResult(base64Payload: payload[...], materializeBitmap: true)
                }
            }
        } onCancel: {
            decodeScheduler.cancel(id: jobID)
        }
    }

    private static func trimmedSlice(of payload: Substring) -> Substring? {
        let whitespace = CharacterSet.whitespacesAndNewlines
        guard let start = payload.unicodeScalars.firstIndex(where: { !whitespace.contains($0) }),
              let end = payload.unicodeScalars.lastIndex(where: { !whitespace.contains($0) })
        else {
            return nil
        }
        return payload[start..<payload.unicodeScalars.index(after: end)]
    }

    private static func headerCacheKey(for trimmedPayload: Substring) -> NSString {
        var hasher = SHA256()
        let totalCount = trimmedPayload.utf8.count
        withUnsafeBytes(of: totalCount.littleEndian) { hasher.update(bufferPointer: $0) }
        var copy = trimmedPayload
        copy.withUTF8 { buffer in
            let count = min(buffer.count, maxHeaderProbeFallbackBase64Bytes)
            if let baseAddress = buffer.baseAddress, count > 0 {
                hasher.update(bufferPointer: UnsafeRawBufferPointer(start: baseAddress, count: count))
            }
        }
        let digest = hasher.finalize()
        return digest.map { String(format: "%02x", $0) }.joined() as NSString
    }

    private static func probeHeaderPixelSize(trimmedPayload: Substring) -> CGSize? {
        guard let initial = decodeBase64Prefix(
            from: trimmedPayload,
            maxCleanChars: maxHeaderProbeInitialBase64Bytes
        ) else {
            return nil
        }
        if let size = headerPixelSize(from: initial.data, isComplete: initial.isComplete) {
            return size
        }
        guard !initial.isComplete else { return nil }
        guard let expanded = decodeBase64Prefix(
            from: trimmedPayload,
            maxCleanChars: maxHeaderProbeFallbackBase64Bytes
        ) else {
            return nil
        }
        return headerPixelSize(from: expanded.data, isComplete: expanded.isComplete)
    }

    private enum DecodedPrefixByte {
        case byte(UInt8, nextIndex: String.Index, rawCount: Int)
        case limitReached
        case invalid
    }

    private static func nextDecodedByte(
        in utf8: Substring.UTF8View,
        from index: String.Index,
        remainingRawBytes: Int
    ) -> DecodedPrefixByte {
        let byte = utf8[index]
        if byte == UInt8(ascii: "%") {
            guard remainingRawBytes >= 3 else { return .limitReached }
            let firstHexIndex = utf8.index(after: index)
            guard firstHexIndex < utf8.endIndex else { return .invalid }
            let secondHexIndex = utf8.index(after: firstHexIndex)
            guard secondHexIndex < utf8.endIndex,
                  let high = asciiHexValue(utf8[firstHexIndex]),
                  let low = asciiHexValue(utf8[secondHexIndex])
            else {
                return .invalid
            }
            return .byte((high << 4) | low, nextIndex: utf8.index(after: secondHexIndex), rawCount: 3)
        }
        guard remainingRawBytes >= 1 else { return .limitReached }
        return .byte(byte, nextIndex: utf8.index(after: index), rawCount: 1)
    }

    private static func utf8SequenceLength(forLeadingByte byte: UInt8) -> Int? {
        switch byte {
        case 0xC2...0xDF:
            return 2
        case 0xE0...0xEF:
            return 3
        case 0xF0...0xF4:
            return 4
        default:
            return nil
        }
    }

    private static func decodeBase64Prefix(
        from trimmedPayload: Substring,
        maxCleanChars: Int
    ) -> (data: Data, isComplete: Bool)? {
        let utf8 = trimmedPayload.utf8
        let maxRawBytes = maxHeaderProbeFallbackBase64Bytes
        var bytes: [UInt8] = []
        bytes.reserveCapacity(min(utf8.count, maxCleanChars))
        var index = utf8.startIndex
        var scannedRawBytes = 0
        scanLoop: while index < utf8.endIndex && bytes.count < maxCleanChars && scannedRawBytes < maxRawBytes {
            let remaining = maxRawBytes - scannedRawBytes
            switch nextDecodedByte(in: utf8, from: index, remainingRawBytes: remaining) {
            case .limitReached:
                break scanLoop
            case .invalid:
                return nil
            case .byte(let decodedByte, let nextIndex, let rawCount):
                if decodedByte < 0x80 {
                    if !isASCIIWhitespace(decodedByte) {
                        bytes.append(decodedByte)
                    }
                    scannedRawBytes += rawCount
                    index = nextIndex
                } else {
                    guard let expectedLength = utf8SequenceLength(forLeadingByte: decodedByte) else {
                        return nil
                    }
                    var sequence: [UInt8] = [decodedByte]
                    sequence.reserveCapacity(expectedLength)
                    var cursor = nextIndex
                    var usedRaw = rawCount
                    while sequence.count < expectedLength {
                        guard cursor < utf8.endIndex else { return nil }
                        switch nextDecodedByte(in: utf8, from: cursor, remainingRawBytes: remaining - usedRaw) {
                        case .limitReached:
                            break scanLoop
                        case .invalid:
                            return nil
                        case .byte(let continuationByte, let afterContinuation, let continuationRaw):
                            guard (continuationByte & 0xC0) == 0x80 else { return nil }
                            sequence.append(continuationByte)
                            cursor = afterContinuation
                            usedRaw += continuationRaw
                        }
                    }
                    guard let decodedString = String(bytes: sequence, encoding: .utf8),
                          decodedString.unicodeScalars.count == 1,
                          let character = decodedString.first,
                          character.isWhitespace
                    else {
                        return nil
                    }
                    scannedRawBytes += usedRaw
                    index = cursor
                }
            }
        }

        let isComplete = index == utf8.endIndex
        if !isComplete {
            let usableCount = (bytes.count/4) * 4
            guard usableCount > 0,
                  let data = Data(base64Encoded: Data(bytes.prefix(usableCount))),
                  !data.isEmpty
            else {
                return nil
            }
            return (data, false)
        }

        guard !bytes.isEmpty,
              let data = Data(base64Encoded: Data(bytes)),
              !data.isEmpty,
              data.count <= maxBase64PayloadBytes
        else {
            return nil
        }
        return (data, true)
    }

    private static func isASCIIWhitespace(_ byte: UInt8) -> Bool {
        byte == 0x20 || (byte >= 0x09 && byte <= 0x0D)
    }

    private static func asciiHexValue(_ byte: UInt8) -> UInt8? {
        switch byte {
        case UInt8(ascii: "0")...UInt8(ascii: "9"):
            return byte - UInt8(ascii: "0")
        case UInt8(ascii: "a")...UInt8(ascii: "f"):
            return byte - UInt8(ascii: "a") + 10
        case UInt8(ascii: "A")...UInt8(ascii: "F"):
            return byte - UInt8(ascii: "A") + 10
        default:
            return nil
        }
    }

    private static func headerPixelSize(from data: Data, isComplete: Bool) -> CGSize? {
        let sourceOptions: [CFString: Any] = [
            kCGImageSourceShouldCache: false
        ]
        let imageSource: CGImageSource
        if isComplete {
            guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions as CFDictionary),
                  CGImageSourceGetCount(source) > 0
            else {
                return nil
            }
            imageSource = source
        } else {
            let source = CGImageSourceCreateIncremental(sourceOptions as CFDictionary)
            CGImageSourceUpdateData(source, data as CFData, false)
            imageSource = source
        }

        guard CGImageSourceGetType(imageSource) != nil,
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
            return nil
        }

        switch imageOrientation(from: properties) {
        case .left, .leftMirrored, .right, .rightMirrored:
            return CGSize(width: pixelHeight, height: pixelWidth)
        default:
            return CGSize(width: pixelWidth, height: pixelHeight)
        }
    }

    private static func cacheKey(for trimmedPayload: Substring) -> NSString {
        var hasher = SHA256()
        var copy = trimmedPayload
        copy.withUTF8 { buffer in
            hasher.update(bufferPointer: UnsafeRawBufferPointer(buffer))
        }
        let digest = hasher.finalize()
        return digest.map { String(format: "%02x", $0) }.joined() as NSString
    }

    private static func normalizedBase64String(from trimmedPayload: Substring) -> String {
        let baseString = String(trimmedPayload)
        let afterPercent = baseString.utf8.contains(UInt8(ascii: "%"))
            ? (baseString.removingPercentEncoding ?? baseString)
            : baseString
        guard afterPercent.unicodeScalars.contains(where: { $0.properties.isWhitespace }) else {
            return afterPercent
        }
        return afterPercent.filter { !$0.isWhitespace }
    }

    private static func decodeNormalizedAndStore(
        trimmedPayload: Substring,
        cacheKey: NSString,
        deferIfPixelAreaExceeds deferPixelLimit: Int?,
        materializeBitmap: Bool
    ) -> SyncDecodeAttempt {
        let normalizedPayload = normalizedBase64String(from: trimmedPayload)
        let attempt: SyncDecodeAttempt
        if let data = Data(base64Encoded: normalizedPayload) {
            if !data.isEmpty && data.count <= maxBase64PayloadBytes {
                attempt = decodeAttempt(
                    data: data,
                    maxBytes: maxBase64PayloadBytes,
                    maxPixelDimension: maxPixelDimension,
                    maxTotalPixels: maxTotalPixels,
                    deferIfPixelAreaExceeds: deferPixelLimit,
                    materializeBitmap: materializeBitmap
                )
            } else {
                attempt = .resolved(.rejected)
            }
        } else {
            attempt = .resolved(.unsupportedFormat)
        }

        guard case .resolved(let result) = attempt else {
            return .needsAsyncDecode
        }

        let payloadBytes = trimmedPayload.utf8.count
        let cost: Int
        switch result {
        case .decoded(let image):
            learnedSizeCache.setObject(
                CachedHeaderSize(image.size),
                forKey: cacheKey
            )
            if let cgImage = image.cgImage {
                let (bitmapBytes, mulOverflow) = cgImage.bytesPerRow.multipliedReportingOverflow(by: cgImage.height)
                let (total, addOverflow) = bitmapBytes.addingReportingOverflow(payloadBytes)
                cost = (mulOverflow || addOverflow) ? Int.max : max(0, total)
            } else {
                cost = payloadBytes
            }
        case .unsupportedFormat, .rejected:
            cost = payloadBytes
        }
        decodeCache.setObject(CachedDecodeResult(result), forKey: cacheKey, cost: cost)
        return .resolved(result)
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
        switch decodeAttempt(
            data: data,
            maxBytes: maxBytes,
            maxPixelDimension: maxPixelDimension,
            maxTotalPixels: maxTotalPixels,
            deferIfPixelAreaExceeds: nil,
            materializeBitmap: false
        ) {
        case .resolved(let result):
            return result
        case .needsAsyncDecode:
            return .rejected
        }
    }

    private static func decodeAttempt(
        data: Data,
        maxBytes: Int,
        maxPixelDimension: Int?,
        maxTotalPixels: Int,
        deferIfPixelAreaExceeds deferPixelLimit: Int?,
        materializeBitmap: Bool
    ) -> SyncDecodeAttempt {
        guard !data.isEmpty,
              data.count <= maxBytes
        else {
            return .resolved(.rejected)
        }

        let sourceOptions: [CFString: Any] = [
            kCGImageSourceShouldCache: false
        ]
        guard let imageSource = CGImageSourceCreateWithData(data as CFData, sourceOptions as CFDictionary),
              CGImageSourceGetType(imageSource) != nil
        else {
            return .resolved(.unsupportedFormat)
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
            return .resolved(.rejected)
        }

        if let deferPixelLimit,
           !isWithinPixelLimits(
               width: pixelWidth,
               height: pixelHeight,
               maxDimension: nil,
               maxArea: deferPixelLimit
           ) {
            return .needsAsyncDecode
        }

        let observer: (@Sendable (Bool) -> Void)?
        decodeObserverLock.lock()
        observer = decodeObserver
        decodeObserverLock.unlock()
        observer?(Thread.isMainThread)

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
            return .resolved(.rejected)
        }

        let decodedImage = UIImage(
            cgImage: cgImage,
            scale: 1.0,
            orientation: imageOrientation(from: properties)
        )
        let readyImage = materializeBitmap ? (decodedImage.preparingForDisplay() ?? decodedImage) : decodedImage
        return .resolved(.decoded(readyImage))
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
