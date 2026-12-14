import CryptoKit
import Foundation
import SwiftUI
import UIKit

@available(iOS 15, *)
enum RemoteImageLimits {
    static let maxDownloadBytes = 10_485_760 // 10 MiB
    static let maxAggregateDownloadBytes = 20_971_520 // 20 MiB
    // Two concurrent transfers at 10 MiB each stay within the 20 MiB aggregate transfer cap.
    static let maxConcurrentTransfers = 2
    static let maxPendingTransfers = 64
    static let maxTotalPixels = 4_096 * 4_096 // 16 Mi pixels
    static let maxDecodedCacheCount = 64
    static let maxDecodedCacheBytes = 64 * 1024 * 1024 // 64 MiB
    static let maxRedirects = 5
    static let transferStallTimeoutSeconds: TimeInterval = 60
    static let transferTotalTimeoutSeconds: TimeInterval = 120
    static let queueRetryInitialDelayNanoseconds: UInt64 = 50_000_000
    static let queueRetryMaxDelayNanoseconds: UInt64 = 250_000_000
}

@available(iOS 15, *)
enum RemoteImageFetchError: Error, Equatable {
    case invalidURL
    case invalidRedirect
    case badStatusCode
    case payloadTooLarge
    case queueFull
    case budgetExceeded
    case invalidOrOversizedImage
}

@available(iOS 15, *)
struct RemoteImageResponse: Sendable {
    let data: Data
    let isCacheable: Bool
}

@available(iOS 15, *)
final class RemoteImageCache: @unchecked Sendable {
    static let shared = RemoteImageCache()

    private struct Entry {
        let image: UIImage
        let cost: Int
    }

    let countLimit: Int
    let totalCostLimit: Int
    private let lock = NSLock()
    private var entries: [String: Entry] = [:]
    private var accessOrder: [String] = []
    private var totalCost = 0
    private var memoryWarningObserver: NSObjectProtocol?

    init(
        countLimit: Int = RemoteImageLimits.maxDecodedCacheCount,
        totalCostLimit: Int = RemoteImageLimits.maxDecodedCacheBytes
    ) {
        self.countLimit = max(0, countLimit)
        self.totalCostLimit = max(0, totalCostLimit)
        memoryWarningObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification,
            object: nil,
            queue: nil
        ) { [weak self] _ in
            self?.removeAll()
        }
    }

    deinit {
        if let observer = memoryWarningObserver {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    var currentCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return entries.count
    }

    var currentCost: Int {
        lock.lock()
        defer { lock.unlock() }
        return totalCost
    }

    func image(forContentKey key: String) -> UIImage? {
        lock.lock()
        defer { lock.unlock() }
        guard let entry = entries[key] else { return nil }
        touchLocked(key)
        return entry.image
    }

    func store(_ image: UIImage, forContentKey key: String, encodedByteCount: Int = 0) {
        let cost = Self.decodedByteCost(of: image, encodedByteCount: encodedByteCount)
        guard countLimit > 0, cost <= totalCostLimit else { return }
        lock.lock()
        defer { lock.unlock() }
        if let existing = entries.removeValue(forKey: key) {
            totalCost = max(0, totalCost - existing.cost)
            accessOrder.removeAll { $0 == key }
        }
        while !accessOrder.isEmpty && (entries.count >= countLimit || totalCost > totalCostLimit - cost) {
            let oldestKey = accessOrder.removeFirst()
            if let evicted = entries.removeValue(forKey: oldestKey) {
                totalCost = max(0, totalCost - evicted.cost)
            }
        }
        entries[key] = Entry(image: image, cost: cost)
        accessOrder.append(key)
        totalCost += cost
    }

    func removeAll() {
        lock.lock()
        defer { lock.unlock() }
        entries.removeAll()
        accessOrder.removeAll()
        totalCost = 0
    }

    private func touchLocked(_ key: String) {
        if let index = accessOrder.firstIndex(of: key) {
            accessOrder.remove(at: index)
        }
        accessOrder.append(key)
    }

    static func contentKey(for data: Data, maxTotalPixels: Int) -> String {
        let digest = SHA256.hash(data: data)
        let hex = digest.map { String(format: "%02x", $0) }.joined()
        return "\(hex):\(maxTotalPixels)"
    }

    static func decodedByteCost(of image: UIImage, encodedByteCount: Int = 0) -> Int {
        let bitmapBytes: Int
        if let cgImage = image.cgImage {
            let (bytes, overflow) = cgImage.bytesPerRow.multipliedReportingOverflow(by: cgImage.height)
            bitmapBytes = overflow ? Int.max : max(0, bytes)
        } else {
            bitmapBytes = 0
        }
        let (total, overflow) = bitmapBytes.addingReportingOverflow(max(0, encodedByteCount))
        return overflow ? Int.max : total
    }
}

@available(iOS 15, *)
struct BoundedRemoteAsyncImage: View {
    let urlString: String
    let scale: ImageRenderScale?
    let session: RemoteImageSession?
    let cache: RemoteImageCache?
    let retryDelayNanoseconds: UInt64
    let onImagePresenceChange: ((Bool) -> Void)?
    let onInvalid: () -> Void

    @State private var loadedImage: (url: String, image: UIImage)?

    init(
        urlString: String,
        scale: ImageRenderScale?,
        session: RemoteImageSession? = nil,
        cache: RemoteImageCache? = nil,
        retryDelayNanoseconds: UInt64 = RemoteImageLimits.queueRetryInitialDelayNanoseconds,
        onImagePresenceChange: ((Bool) -> Void)? = nil,
        onInvalid: @escaping () -> Void
    ) {
        self.urlString = urlString
        self.scale = scale
        self.session = session
        self.cache = cache
        self.retryDelayNanoseconds = retryDelayNanoseconds
        self.onImagePresenceChange = onImagePresenceChange
        self.onInvalid = onInvalid
    }

    var body: some View {
        // Keep a render node so SwiftUI starts the task before there is an image.
        ZStack {
            if let loadedImage, loadedImage.url == urlString {
                Image(uiImage: loadedImage.image)
                    .scaleIfNeeded(scale: scale)
            } else {
                Color.clear
                    .frame(width: 0, height: 0)
            }
        }
        .task(id: urlString) {
            setLoadedImage(nil)
            guard !urlString.isEmpty else { return }
            let url = URL(string: urlString)
            let maxDelay = max(retryDelayNanoseconds, RemoteImageLimits.queueRetryMaxDelayNanoseconds)
            var delay = retryDelayNanoseconds
            while !Task.isCancelled {
                do {
                    let image = try await BoundedRemoteImageFetcher.load(
                        url: url,
                        session: session,
                        cache: cache
                    )
                    try Task.checkCancellation()
                    setLoadedImage((urlString, image))
                    return
                } catch is CancellationError {
                    return
                } catch RemoteImageFetchError.queueFull {
                    guard !Task.isCancelled else { return }
                    do {
                        try await Task.sleep(nanoseconds: delay)
                    } catch {
                        return
                    }
                    let (doubled, overflow) = delay.multipliedReportingOverflow(by: 2)
                    delay = overflow ? maxDelay : min(doubled, maxDelay)
                } catch {
                    guard !Task.isCancelled else { return }
                    // Never log the URL or network errors that may include it.
                    if let reason = error as? RemoteImageFetchError {
                        RoktUXLogger.shared.warning("Remote image rejected: \(reason)")
                    }
                    onInvalid()
                    return
                }
            }
        }
        .onDisappear {
            setLoadedImage(nil)
        }
    }

    private func setLoadedImage(_ value: (url: String, image: UIImage)?) {
        loadedImage = value
        onImagePresenceChange?(value != nil)
    }
}

@available(iOS 15, *)
private struct RemoteImageRedirects {
    private var followed = 0

    mutating func nextRequest(_ request: URLRequest) -> URLRequest? {
        guard followed < RemoteImageLimits.maxRedirects, BoundedRemoteImageFetcher.accepts(request.url) else {
            return nil
        }
        followed += 1
        return request
    }
}

@available(iOS 15, *)
enum BoundedRemoteImageFetcher {
    static func accepts(_ url: URL?) -> Bool {
        url?.scheme?.lowercased() == "https" && url?.host?.isEmpty == false
    }

    static func clearCache() {
        RemoteImageCache.shared.removeAll()
    }

    static func load(
        url: URL?,
        maxBytes: Int = RemoteImageLimits.maxDownloadBytes,
        maxTotalPixels: Int = RemoteImageLimits.maxTotalPixels,
        sessionConfiguration: URLSessionConfiguration? = nil,
        session: RemoteImageSession? = nil,
        cache: RemoteImageCache? = nil
    ) async throws -> UIImage {
        guard let url, accepts(url) else { throw RemoteImageFetchError.invalidURL }
        try Task.checkCancellation()

        let resolvedCache = cache ?? (sessionConfiguration == nil && session == nil ? RemoteImageCache.shared : nil)
        let resolvedSession = session
            ?? sessionConfiguration.map { RemoteImageSession(configuration: $0, singleUse: true) }
            ?? RemoteImageSession.shared
        let response = try await resolvedSession.fetchResponse(url: url, maxBytes: maxBytes)
        try Task.checkCancellation()

        let contentKey = RemoteImageCache.contentKey(for: response.data, maxTotalPixels: maxTotalPixels)
        if response.isCacheable, let cached = resolvedCache?.image(forContentKey: contentKey) {
            return cached
        }

        switch Base64Image.decodeResult(data: response.data, maxBytes: maxBytes,
                                        maxPixelDimension: nil, maxTotalPixels: maxTotalPixels) {
        case .decoded(let image):
            if response.isCacheable {
                resolvedCache?.store(image, forContentKey: contentKey, encodedByteCount: response.data.count)
            }
            return image
        case .unsupportedFormat, .rejected:
            throw RemoteImageFetchError.invalidOrOversizedImage
        }
    }
}

@available(iOS 15, *)
final class RemoteImageSession: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    static let shared: RemoteImageSession = {
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = RemoteImageLimits.transferStallTimeoutSeconds
        configuration.timeoutIntervalForResource = RemoteImageLimits.transferTotalTimeoutSeconds
        return RemoteImageSession(configuration: configuration)
    }()

    private struct TransferKey: Hashable {
        let url: URL
        let maxBytes: Int
    }

    private final class WaiterHandle: @unchecked Sendable {
        let id = UUID()
        var cancelled = false
        weak var transfer: Transfer?
    }

    // The delegate and explicit start/cancel operations run on the same serial queue.
    private final class Transfer: @unchecked Sendable {
        let key: TransferKey
        var data = Data()
        var isCacheable = true
        var redirects = RemoteImageRedirects()
        var task: URLSessionDataTask?
        var stallTimer: DispatchSourceTimer?
        var stallDeadlineUptime: UInt64 = 0
        var totalTimer: DispatchSourceTimer?
        var waiters: [UUID: CheckedContinuation<RemoteImageResponse, Error>] = [:]

        init(key: TransferKey) {
            self.key = key
        }
    }

    private let configuration: URLSessionConfiguration
    private let singleUse: Bool
    private let maxConcurrentTransfers: Int
    private let maxPendingTransfers: Int
    private let maxAggregateBytes: Int
    private let stallTimeout: TimeInterval
    private let totalTimeout: TimeInterval
    private let queue: OperationQueue = {
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 1
        return queue
    }()
    private lazy var session = URLSession(configuration: configuration, delegate: self, delegateQueue: queue)
    private var transfers: [Int: Transfer] = [:]
    private var transfersByKey: [TransferKey: Transfer] = [:]
    private var pendingTransfers: [Transfer] = []
    private var activeBytes = 0
    private var queueFullRejections = 0
    private var isInvalidated = false

    init(
        configuration: URLSessionConfiguration,
        singleUse: Bool = false,
        maxConcurrentTransfers: Int = RemoteImageLimits.maxConcurrentTransfers,
        maxPendingTransfers: Int = RemoteImageLimits.maxPendingTransfers,
        maxAggregateBytes: Int = RemoteImageLimits.maxAggregateDownloadBytes,
        stallTimeout: TimeInterval = RemoteImageLimits.transferStallTimeoutSeconds,
        totalTimeout: TimeInterval = RemoteImageLimits.transferTotalTimeoutSeconds
    ) {
        self.configuration = configuration
        self.singleUse = singleUse
        self.maxConcurrentTransfers = max(1, maxConcurrentTransfers)
        self.maxPendingTransfers = max(0, maxPendingTransfers)
        self.maxAggregateBytes = max(1, maxAggregateBytes)
        self.stallTimeout = max(0, stallTimeout)
        self.totalTimeout = max(0, totalTimeout)
    }

    func activeTransferCount() -> Int {
        var count = 0
        let operation = BlockOperation { count = self.transfers.count }
        queue.addOperations([operation], waitUntilFinished: true)
        return count
    }

    func pendingTransferCount() -> Int {
        var count = 0
        let operation = BlockOperation { count = self.pendingTransfers.count }
        queue.addOperations([operation], waitUntilFinished: true)
        return count
    }

    func activeByteCount() -> Int {
        var bytes = 0
        let operation = BlockOperation { bytes = self.activeBytes }
        queue.addOperations([operation], waitUntilFinished: true)
        return bytes
    }

    func totalWaiterCount() -> Int {
        var count = 0
        let operation = BlockOperation {
            count = self.transfersByKey.values.reduce(0) { $0 + $1.waiters.count }
        }
        queue.addOperations([operation], waitUntilFinished: true)
        return count
    }

    func queueFullRejectionCount() -> Int {
        var count = 0
        let operation = BlockOperation { count = self.queueFullRejections }
        queue.addOperations([operation], waitUntilFinished: true)
        return count
    }

    func invalidate() {
        let teardown: () -> Void = {
            self.isInvalidated = true
            for transfer in self.transfers.values {
                transfer.stallTimer?.cancel()
                transfer.stallTimer = nil
                transfer.totalTimer?.cancel()
                transfer.totalTimer = nil
            }
            let pending = self.pendingTransfers
            self.pendingTransfers.removeAll()
            for transfer in pending {
                if self.transfersByKey[transfer.key] === transfer {
                    self.transfersByKey.removeValue(forKey: transfer.key)
                }
                self.resumeWaiters(of: transfer, with: .failure(CancellationError()))
            }
            self.session.invalidateAndCancel()
        }
        if OperationQueue.current === queue {
            teardown()
        } else {
            queue.addOperations([BlockOperation(block: teardown)], waitUntilFinished: true)
        }
    }

    func fetch(url: URL, maxBytes: Int) async throws -> Data {
        try await fetchResponse(url: url, maxBytes: maxBytes).data
    }

    func fetchResponse(url: URL, maxBytes: Int) async throws -> RemoteImageResponse {
        let key = TransferKey(url: url, maxBytes: maxBytes)
        let handle = WaiterHandle()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                queue.addOperation {
                    guard !handle.cancelled, !self.isInvalidated else {
                        continuation.resume(throwing: CancellationError())
                        return
                    }
                    if let existing = self.transfersByKey[key] {
                        existing.waiters[handle.id] = continuation
                        handle.transfer = existing
                        return
                    }
                    guard self.transfers.count < self.maxConcurrentTransfers ||
                        self.pendingTransfers.count < self.maxPendingTransfers
                    else {
                        self.queueFullRejections += 1
                        continuation.resume(throwing: RemoteImageFetchError.queueFull)
                        return
                    }
                    let transfer = Transfer(key: key)
                    transfer.waiters[handle.id] = continuation
                    handle.transfer = transfer
                    self.transfersByKey[key] = transfer
                    if self.transfers.count < self.maxConcurrentTransfers {
                        self.start(transfer)
                    } else {
                        self.pendingTransfers.append(transfer)
                    }
                }
            }
        } onCancel: {
            self.queue.addOperation {
                handle.cancelled = true
                guard let transfer = handle.transfer,
                      let continuation = transfer.waiters.removeValue(forKey: handle.id)
                else { return }
                continuation.resume(throwing: CancellationError())
                guard transfer.waiters.isEmpty else { return }
                if let task = transfer.task {
                    task.cancel()
                    self.finish(task, with: .failure(CancellationError()))
                } else {
                    if self.transfersByKey[transfer.key] === transfer {
                        self.transfersByKey.removeValue(forKey: transfer.key)
                    }
                    self.pendingTransfers.removeAll { $0 === transfer }
                }
            }
        }
    }

    private func start(_ transfer: Transfer) {
        let task = session.dataTask(with: transfer.key.url)
        transfer.task = task
        transfers[task.taskIdentifier] = transfer
        armStallTimer(for: transfer, task: task)
        armTotalTimer(for: transfer, task: task)
        task.resume()
        if singleUse {
            session.finishTasksAndInvalidate()
        }
    }

    private func armStallTimer(for transfer: Transfer, task: URLSessionTask) {
        guard stallTimeout > 0 else { return }
        let deadline = DispatchTime.now() + stallTimeout
        transfer.stallDeadlineUptime = deadline.uptimeNanoseconds
        if let existing = transfer.stallTimer {
            existing.schedule(deadline: deadline)
            return
        }
        let taskIdentifier = task.taskIdentifier
        let timer = DispatchSource.makeTimerSource(queue: DispatchQueue.global())
        timer.schedule(deadline: deadline)
        timer.setEventHandler { [weak self, weak transfer] in
            guard let self else { return }
            self.queue.addOperation {
                guard let transfer,
                      self.transfers[taskIdentifier] === transfer,
                      DispatchTime.now().uptimeNanoseconds >= transfer.stallDeadlineUptime,
                      let activeTask = transfer.task
                else { return }
                activeTask.cancel()
                self.finish(activeTask, with: .failure(URLError(.timedOut)))
            }
        }
        transfer.stallTimer = timer
        timer.resume()
    }

    private func armTotalTimer(for transfer: Transfer, task: URLSessionTask) {
        guard totalTimeout > 0, transfer.totalTimer == nil else { return }
        let taskIdentifier = task.taskIdentifier
        let timer = DispatchSource.makeTimerSource(queue: DispatchQueue.global())
        timer.schedule(deadline: .now() + totalTimeout)
        timer.setEventHandler { [weak self, weak transfer] in
            guard let self else { return }
            self.queue.addOperation {
                guard !self.isInvalidated,
                      let transfer,
                      self.transfers[taskIdentifier] === transfer,
                      let activeTask = transfer.task
                else { return }
                activeTask.cancel()
                self.finish(activeTask, with: .failure(URLError(.timedOut)))
            }
        }
        transfer.totalTimer = timer
        timer.resume()
    }

    private func drainQueue() {
        guard !isInvalidated else { return }
        while transfers.count < maxConcurrentTransfers, !pendingTransfers.isEmpty {
            let next = pendingTransfers.removeFirst()
            guard !next.waiters.isEmpty else {
                if transfersByKey[next.key] === next {
                    transfersByKey.removeValue(forKey: next.key)
                }
                continue
            }
            start(next)
        }
    }

    private func finish(_ task: URLSessionTask, with result: Result<RemoteImageResponse, Error>) {
        guard let transfer = transfers.removeValue(forKey: task.taskIdentifier) else { return }
        transfer.stallTimer?.cancel()
        transfer.stallTimer = nil
        transfer.totalTimer?.cancel()
        transfer.totalTimer = nil
        if transfersByKey[transfer.key] === transfer {
            transfersByKey.removeValue(forKey: transfer.key)
        }
        activeBytes = max(0, activeBytes - transfer.data.count)
        transfer.task = nil
        transfer.data = Data()
        resumeWaiters(of: transfer, with: result)
        drainQueue()
    }

    private func resumeWaiters(of transfer: Transfer, with result: Result<RemoteImageResponse, Error>) {
        let waiters = transfer.waiters
        transfer.waiters.removeAll()
        for continuation in waiters.values {
            continuation.resume(with: result)
        }
    }

    private static func allowsInMemoryCache(response: HTTPURLResponse) -> Bool {
        guard let cacheControl = response.value(forHTTPHeaderField: "Cache-Control")?.lowercased() else {
            return true
        }
        let directives = cacheControl.split(separator: ",").map {
            $0.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return !directives.contains("no-store")
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        guard let transfer = transfers[task.taskIdentifier] else {
            completionHandler(nil)
            return
        }
        if !Self.allowsInMemoryCache(response: response) {
            transfer.isCacheable = false
        }
        guard let nextRequest = transfer.redirects.nextRequest(request) else {
            completionHandler(nil)
            task.cancel()
            finish(task, with: .failure(RemoteImageFetchError.invalidRedirect))
            return
        }
        armStallTimer(for: transfer, task: task)
        completionHandler(nextRequest)
    }

    func urlSession(
        _ session: URLSession,
        dataTask: URLSessionDataTask,
        didReceive response: URLResponse,
        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
    ) {
        guard let transfer = transfers[dataTask.taskIdentifier] else {
            completionHandler(.cancel)
            return
        }
        guard let http = response as? HTTPURLResponse, BoundedRemoteImageFetcher.accepts(http.url),
              (200..<300).contains(http.statusCode)
        else {
            completionHandler(.cancel)
            finish(dataTask, with: .failure(RemoteImageFetchError.badStatusCode))
            return
        }
        guard response.expectedContentLength <= Int64(transfer.key.maxBytes) else {
            completionHandler(.cancel)
            finish(dataTask, with: .failure(RemoteImageFetchError.payloadTooLarge))
            return
        }
        guard response.expectedContentLength <= 0 ||
            response.expectedContentLength <= Int64(maxAggregateBytes - activeBytes)
        else {
            completionHandler(.cancel)
            finish(dataTask, with: .failure(RemoteImageFetchError.budgetExceeded))
            return
        }
        if !Self.allowsInMemoryCache(response: http) {
            transfer.isCacheable = false
        }
        armStallTimer(for: transfer, task: dataTask)
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard let transfer = transfers[dataTask.taskIdentifier] else { return }
        guard data.count <= transfer.key.maxBytes - transfer.data.count else {
            dataTask.cancel()
            finish(dataTask, with: .failure(RemoteImageFetchError.payloadTooLarge))
            return
        }
        guard data.count <= maxAggregateBytes - activeBytes else {
            dataTask.cancel()
            finish(dataTask, with: .failure(RemoteImageFetchError.budgetExceeded))
            return
        }
        transfer.data.append(data)
        activeBytes += data.count
        if !data.isEmpty {
            armStallTimer(for: transfer, task: dataTask)
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let transfer = transfers[task.taskIdentifier] else { return }
        let response = RemoteImageResponse(data: transfer.data, isCacheable: transfer.isCacheable)
        finish(task, with: error.map { .failure($0) } ?? .success(response))
    }
}
