import Foundation
import SwiftUI
import UIKit

@available(iOS 15, *)
enum RemoteImageLimits {
    static let maxDownloadBytes = 10_485_760 // 10 MiB
    static let maxTotalPixels = 4_096 * 4_096 // 16 Mi pixels
    static let maxRedirects = 5
}

@available(iOS 15, *)
enum RemoteImageFetchError: Error, Equatable {
    case invalidURL
    case invalidRedirect
    case badStatusCode
    case payloadTooLarge
    case invalidOrOversizedImage
}

@available(iOS 15, *)
struct BoundedRemoteAsyncImage: View {
    let urlString: String
    let scale: ImageRenderScale?
    let onInvalid: () -> Void

    @State private var loadedImage: (url: String, image: UIImage)?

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
            loadedImage = nil
            guard !urlString.isEmpty else { return }
            do {
                let url = URL(string: urlString)
                let image = try await BoundedRemoteImageFetcher.load(url: url)
                try Task.checkCancellation()
                loadedImage = (urlString, image)
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled else { return }
                // Never log the URL or network errors that may include it.
                if let reason = error as? RemoteImageFetchError {
                    RoktUXLogger.shared.warning("Remote image rejected: \(reason)")
                }
                onInvalid()
            }
        }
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

    static func load(
        url: URL?,
        maxBytes: Int = RemoteImageLimits.maxDownloadBytes,
        maxTotalPixels: Int = RemoteImageLimits.maxTotalPixels,
        sessionConfiguration: URLSessionConfiguration? = nil
    ) async throws -> UIImage {
        guard let url, accepts(url) else { throw RemoteImageFetchError.invalidURL }
        try Task.checkCancellation()

        let session = sessionConfiguration.map { RemoteImageSession(configuration: $0, singleUse: true) }
            ?? RemoteImageSession.shared
        let data = try await session.fetch(url: url, maxBytes: maxBytes)
        try Task.checkCancellation()

        switch Base64Image.decodeResult(data: data, maxBytes: maxBytes,
                                        maxPixelDimension: nil, maxTotalPixels: maxTotalPixels) {
        case .decoded(let image):
            return image
        case .unsupportedFormat, .rejected:
            throw RemoteImageFetchError.invalidOrOversizedImage
        }
    }
}

@available(iOS 15, *)
final class RemoteImageSession: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    static let shared = RemoteImageSession(configuration: .default)

    // The delegate and explicit start/cancel operations run on the same serial queue.
    private final class Transfer: @unchecked Sendable {
        let maxBytes: Int
        var data = Data()
        var redirects = RemoteImageRedirects()
        var cancelled = false
        var task: URLSessionDataTask?
        var completion: CheckedContinuation<Data, Error>?

        init(maxBytes: Int) {
            self.maxBytes = maxBytes
        }
    }

    private let configuration: URLSessionConfiguration
    private let singleUse: Bool
    private let queue: OperationQueue = {
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 1
        return queue
    }()
    private lazy var session = URLSession(configuration: configuration, delegate: self, delegateQueue: queue)
    private var transfers: [Int: Transfer] = [:]

    init(configuration: URLSessionConfiguration, singleUse: Bool = false) {
        self.configuration = configuration
        self.singleUse = singleUse
    }

    func activeTransferCount() -> Int {
        var count = 0
        let operation = BlockOperation { count = self.transfers.count }
        queue.addOperations([operation], waitUntilFinished: true)
        return count
    }

    func invalidate() {
        session.invalidateAndCancel()
    }

    func fetch(url: URL, maxBytes: Int) async throws -> Data {
        let transfer = Transfer(maxBytes: maxBytes)
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                queue.addOperation {
                    guard !transfer.cancelled else {
                        continuation.resume(throwing: CancellationError())
                        return
                    }
                    let task = self.session.dataTask(with: url)
                    transfer.task = task
                    transfer.completion = continuation
                    self.transfers[task.taskIdentifier] = transfer
                    task.resume()
                    if self.singleUse {
                        self.session.finishTasksAndInvalidate()
                    }
                }
            }
        } onCancel: {
            self.queue.addOperation {
                transfer.cancelled = true
                guard let task = transfer.task else { return }
                self.finish(task, with: .failure(CancellationError()))
                task.cancel()
            }
        }
    }

    private func finish(_ task: URLSessionTask, with result: Result<Data, Error>) {
        guard let transfer = transfers.removeValue(forKey: task.taskIdentifier) else { return }
        transfer.task = nil
        transfer.data = Data()
        transfer.completion?.resume(with: result)
        transfer.completion = nil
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
        guard let nextRequest = transfer.redirects.nextRequest(request) else {
            completionHandler(nil)
            finish(task, with: .failure(RemoteImageFetchError.invalidRedirect))
            task.cancel()
            return
        }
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
        guard response.expectedContentLength <= Int64(transfer.maxBytes) else {
            completionHandler(.cancel)
            finish(dataTask, with: .failure(RemoteImageFetchError.payloadTooLarge))
            return
        }
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard let transfer = transfers[dataTask.taskIdentifier] else { return }
        guard data.count <= transfer.maxBytes - transfer.data.count else {
            finish(dataTask, with: .failure(RemoteImageFetchError.payloadTooLarge))
            dataTask.cancel()
            return
        }
        transfer.data.append(data)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let transfer = transfers[task.taskIdentifier] else { return }
        finish(task, with: error.map { .failure($0) } ?? .success(transfer.data))
    }
}
