import Combine
import CryptoKit
import Foundation
import SwiftUI
import UIKit

@available(iOS 15.0, *)
enum ExternalImageLoadOutcome {
    case success(UIImage, sequence: UInt64, isLate: Bool)
    case failure
    case timedOut
}

@available(iOS 15.0, *)
final class ExternalImageLoaderStore {
    static let maxTrackedSequenceEntries = 512

    private final class InFlightRequest {
        let token: UUID
        let sequence: UInt64
        let startedAt: TimeInterval
        var completions: [UUID: (ExternalImageLoadOutcome) -> Void]
        var hasCompleted = false
        var watchdog: DispatchWorkItem?

        init(
            token: UUID,
            sequence: UInt64,
            startedAt: TimeInterval,
            waiterID: UUID,
            completion: @escaping (ExternalImageLoadOutcome) -> Void
        ) {
            self.token = token
            self.sequence = sequence
            self.startedAt = startedAt
            self.completions = [waiterID: completion]
        }
    }

    private let lock = NSLock()
    private let cache = RemoteImageCache()
    private var inFlight: [String: InFlightRequest] = [:]
    private var nextRequestSequence: UInt64 = 0
    private var latestSuccessSequence: [String: UInt64] = [:]
    private var latestSuccessOrder: [String] = []
    private var evictedSuccessSequenceWatermark: UInt64 = 0

    private func recordSuccessSequence(_ sequence: UInt64, for keyHash: String) {
        if latestSuccessSequence[keyHash] != nil {
            latestSuccessOrder.removeAll { $0 == keyHash }
        }
        latestSuccessOrder.append(keyHash)
        latestSuccessSequence[keyHash] = sequence
        while latestSuccessSequence.count > Self.maxTrackedSequenceEntries, !latestSuccessOrder.isEmpty {
            let evictedKey = latestSuccessOrder.removeFirst()
            if let evictedSequence = latestSuccessSequence.removeValue(forKey: evictedKey) {
                evictedSuccessSequenceWatermark = max(evictedSuccessSequenceWatermark, evictedSequence)
            }
        }
    }

    func cachedImage(for keyHash: String) -> UIImage? {
        lock.lock()
        defer { lock.unlock() }
        return cache.image(forContentKey: keyHash)
    }

    func cachedImageEntry(for keyHash: String) -> (image: UIImage, sequence: UInt64)? {
        lock.lock()
        defer { lock.unlock() }
        guard let image = cache.image(forContentKey: keyHash) else { return nil }
        return (image, latestSuccessSequence[keyHash] ?? nextRequestSequence)
    }

    func cancelWaiter(_ waiterID: UUID, for keyHash: String) {
        lock.lock()
        defer { lock.unlock() }
        inFlight[keyHash]?.completions.removeValue(forKey: waiterID)
    }

    func loadImage(
        urlString: String,
        keyHash: String,
        loader: RoktUXImageLoader,
        waiterID: UUID,
        now: TimeInterval,
        inFlightTimeout: TimeInterval,
        completion: @escaping (ExternalImageLoadOutcome) -> Void
    ) {
        let activeRequest: InFlightRequest?
        let cachedEntry: (image: UIImage, sequence: UInt64)?

        lock.lock()
        if let existing = cache.image(forContentKey: keyHash) {
            cachedEntry = (existing, latestSuccessSequence[keyHash] ?? nextRequestSequence)
            activeRequest = nil
        } else if let existingRequest = inFlight[keyHash],
                  now - existingRequest.startedAt < inFlightTimeout {
            existingRequest.completions[waiterID] = completion
            cachedEntry = nil
            activeRequest = nil
        } else {
            nextRequestSequence &+= 1
            let token = UUID()
            let request = InFlightRequest(
                token: token,
                sequence: nextRequestSequence,
                startedAt: now,
                waiterID: waiterID,
                completion: completion
            )
            // Carry forward still-mounted waiters if an earlier host request expired without calling back.
            if let expiredRequest = inFlight[keyHash] {
                expiredRequest.watchdog?.cancel()
                expiredRequest.watchdog = nil
                for (existingWaiterID, existingCompletion) in expiredRequest.completions {
                    request.completions[existingWaiterID] = existingCompletion
                }
            }
            inFlight[keyHash] = request
            cachedEntry = nil
            activeRequest = request
        }
        lock.unlock()

        if let cachedEntry {
            completion(.success(cachedEntry.image, sequence: cachedEntry.sequence, isLate: false))
            return
        }

        guard let request = activeRequest else { return }
        let requestToken = request.token

        // Actively expire abandoned host requests so waiters recover and entries do not accumulate.
        if inFlightTimeout > 0, inFlightTimeout.isFinite {
            let watchdog = DispatchWorkItem { [weak self, weak request] in
                guard let self, let request else { return }
                self.lock.lock()
                request.watchdog = nil
                guard !request.hasCompleted,
                      self.inFlight[keyHash]?.token == requestToken,
                      let expiredRequest = self.inFlight.removeValue(forKey: keyHash) else {
                    self.lock.unlock()
                    return
                }
                let waitingCompletions = Array(expiredRequest.completions.values)
                self.lock.unlock()

                for waitingCompletion in waitingCompletions {
                    waitingCompletion(.timedOut)
                }
            }
            lock.lock()
            if !request.hasCompleted, self.inFlight[keyHash]?.token == requestToken {
                request.watchdog = watchdog
                DispatchQueue.global(qos: .utility).asyncAfter(
                    deadline: .now() + inFlightTimeout,
                    execute: watchdog
                )
            }
            lock.unlock()
        }

        loader.loadImage(urlString: urlString) { [weak self] result in
            guard let self else { return }
            let loadedImage: UIImage?
            switch result {
            case .success(let image):
                loadedImage = image
            case .failure:
                loadedImage = nil
            }

            self.lock.lock()
            guard !request.hasCompleted else {
                self.lock.unlock()
                return
            }
            request.hasCompleted = true
            request.watchdog?.cancel()
            request.watchdog = nil

            let wasStillActive = self.inFlight[keyHash]?.token == requestToken
            if wasStillActive {
                self.inFlight.removeValue(forKey: keyHash)
            }
            let outcomeToDeliver: ExternalImageLoadOutcome?
            if let loadedImage {
                if let winningSequence = self.latestSuccessSequence[keyHash],
                   winningSequence > request.sequence {
                    if let winningImage = self.cache.image(forContentKey: keyHash) {
                        outcomeToDeliver = .success(winningImage, sequence: winningSequence, isLate: true)
                    } else {
                        outcomeToDeliver = nil
                    }
                } else if !wasStillActive,
                          self.latestSuccessSequence[keyHash] == nil,
                          request.sequence <= self.evictedSuccessSequenceWatermark {
                    outcomeToDeliver = nil
                } else {
                    self.recordSuccessSequence(request.sequence, for: keyHash)
                    self.cache.store(loadedImage, forContentKey: keyHash)
                    outcomeToDeliver = .success(loadedImage, sequence: request.sequence, isLate: !wasStillActive)
                }
            } else {
                // Deliver normal failures; drop late failures for already-expired requests.
                outcomeToDeliver = wasStillActive ? .failure : nil
            }
            let waitingCompletions = Array(request.completions.values)
            self.lock.unlock()

            guard let outcome = outcomeToDeliver else { return }
            for waitingCompletion in waitingCompletions {
                waitingCompletion(outcome)
            }
        }
    }
}

@available(iOS 15.0, *)
class ImageDownloader: ObservableObject {
    struct RequestKey: Equatable {
        let urlHash: String
        let loaderID: ObjectIdentifier

        init(urlString: String, loader: RoktUXImageLoader) {
            self.urlHash = ImageDownloader.cacheKey(for: urlString)
            self.loaderID = ObjectIdentifier(loader)
        }
    }

    static let defaultInFlightTimeoutSeconds: TimeInterval = 30
    static let defaultRetryBaseDelaySeconds: TimeInterval = 2
    static let maxAutomaticRetries = 3

    private static let storesLock = NSLock()
    private static let stores = NSMapTable<AnyObject, ExternalImageLoaderStore>(
        keyOptions: [.weakMemory, .objectPointerPersonality],
        valueOptions: [.strongMemory]
    )

    private static func store(for loader: RoktUXImageLoader) -> ExternalImageLoaderStore {
        storesLock.lock()
        defer { storesLock.unlock() }
        if let existing = stores.object(forKey: loader) {
            return existing
        }
        let created = ExternalImageLoaderStore()
        stores.setObject(created, forKey: loader)
        return created
    }

    static func cacheKey(for urlString: String) -> String {
        let digest = SHA256.hash(data: Data(urlString.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    @Published private(set) var image: UIImage?
    @Published private(set) var loadedKey: RequestKey?
    @Published private(set) var failedAttempts = 0
    private var failedKey: RequestKey?
    private var lastFailureWasExplicit = false

    private struct ActiveWaiter {
        let store: ExternalImageLoaderStore
        let keyHash: String
        let waiterID: UUID
    }

    private let stateLock = NSLock()
    private let inFlightTimeout: TimeInterval
    private let retryBaseDelay: TimeInterval
    private let clock: () -> TimeInterval
    private var currentRequestKey: RequestKey?
    private var activeRequestGeneration: UInt64 = 0
    private var activeWaiter: ActiveWaiter?
    private var isRequestInFlight = false
    private var loadedSequence: UInt64?
    private var lastFailedAt: TimeInterval?

    init(
        urlString: String,
        loader: RoktUXImageLoader,
        inFlightTimeout: TimeInterval = ImageDownloader.defaultInFlightTimeoutSeconds,
        retryBaseDelay: TimeInterval = ImageDownloader.defaultRetryBaseDelaySeconds,
        clock: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
    ) {
        self.inFlightTimeout = inFlightTimeout
        self.retryBaseDelay = retryBaseDelay
        self.clock = clock
        load(urlString: urlString, loader: loader)
    }

    deinit {
        stateLock.lock()
        let waiter = activeWaiter
        activeWaiter = nil
        stateLock.unlock()
        if let waiter {
            waiter.store.cancelWaiter(waiter.waiterID, for: waiter.keyHash)
        }
    }

    func image(for key: RequestKey) -> UIImage? {
        loadedKey == key ? image : nil
    }

    func failedAttempts(for key: RequestKey) -> Int {
        failedKey == key ? failedAttempts : 0
    }

    func hasExplicitFailure(for key: RequestKey) -> Bool {
        failedKey == key && lastFailureWasExplicit
    }

    func retryDelayNanoseconds(forAttempt attempt: Int) -> UInt64 {
        let clampedAttempt = max(1, min(attempt, Self.maxAutomaticRetries))
        let seconds = retryBaseDelay * pow(2.0, Double(clampedAttempt - 1))
        return UInt64(max(0, seconds) * 1_000_000_000)
    }

    func load(
        urlString: String,
        loader: RoktUXImageLoader,
        allowRetry: Bool = false,
        bypassRetryCooldown: Bool = false
    ) {
        let key = RequestKey(urlString: urlString, loader: loader)
        let now = clock()
        let previousWaiter: ActiveWaiter?

        stateLock.lock()
        if currentRequestKey == key {
            if !allowRetry {
                stateLock.unlock()
                return
            }
            if isRequestInFlight || loadedKey == key {
                stateLock.unlock()
                return
            }
            if !bypassRetryCooldown, let lastFailedAt, now - lastFailedAt < retryBaseDelay {
                stateLock.unlock()
                return
            }
        } else {
            lastFailedAt = nil
        }

        let isKeySwitch = currentRequestKey != key
        if isKeySwitch {
            loadedSequence = nil
        }
        previousWaiter = activeWaiter
        activeWaiter = nil
        currentRequestKey = key
        activeRequestGeneration &+= 1
        let generation = activeRequestGeneration
        stateLock.unlock()

        if let previousWaiter {
            previousWaiter.store.cancelWaiter(previousWaiter.waiterID, for: previousWaiter.keyHash)
        }

        let store = Self.store(for: loader)
        if let cached = store.cachedImageEntry(for: key.urlHash) {
            applySuccess(
                cached.image,
                forKey: key,
                generation: generation,
                requestSequence: cached.sequence
            )
            return
        }

        if isKeySwitch {
            applyCleared(forGeneration: generation, resetFailureCount: true)
        }

        let waiterID = UUID()
        stateLock.lock()
        if activeRequestGeneration == generation {
            isRequestInFlight = true
            activeWaiter = ActiveWaiter(store: store, keyHash: key.urlHash, waiterID: waiterID)
        }
        stateLock.unlock()

        store.loadImage(
            urlString: urlString,
            keyHash: key.urlHash,
            loader: loader,
            waiterID: waiterID,
            now: now,
            inFlightTimeout: inFlightTimeout
        ) { [weak self] outcome in
            guard let self else { return }
            switch outcome {
            case .success(let loadedImage, let requestSequence, let isLateSuccess):
                self.applySuccess(
                    loadedImage,
                    forKey: key,
                    generation: generation,
                    requestSequence: requestSequence,
                    acceptLateForSameKey: isLateSuccess
                )
            case .failure:
                self.applyFailure(forKey: key, forGeneration: generation, isExplicitFailure: true)
            case .timedOut:
                self.applyFailure(forKey: key, forGeneration: generation, isExplicitFailure: false)
            }
        }
    }

    private func applySuccess(
        _ newImage: UIImage,
        forKey key: RequestKey,
        generation: UInt64,
        requestSequence: UInt64,
        acceptLateForSameKey: Bool = false
    ) {
        let update = { [weak self] in
            guard let self else { return }
            self.stateLock.lock()
            let isSameGeneration = self.activeRequestGeneration == generation
            let isLateRecovery = acceptLateForSameKey && self.currentRequestKey == key
            let isNewerOrEqualSequence = self.loadedSequence.map { requestSequence >= $0 } ?? true
            let isCurrent = (isSameGeneration || isLateRecovery) && isNewerOrEqualSequence
            let supersededWaiter: ActiveWaiter?
            if isCurrent {
                supersededWaiter = isSameGeneration ? nil : self.activeWaiter
                if !isSameGeneration {
                    self.activeRequestGeneration &+= 1
                }
                self.loadedSequence = requestSequence
                self.isRequestInFlight = false
                self.activeWaiter = nil
                self.lastFailedAt = nil
            } else {
                supersededWaiter = nil
            }
            self.stateLock.unlock()
            if let supersededWaiter {
                supersededWaiter.store.cancelWaiter(
                    supersededWaiter.waiterID,
                    for: supersededWaiter.keyHash
                )
            }
            guard isCurrent else { return }
            self.loadedKey = key
            if self.image !== newImage {
                self.image = newImage
            }
            if self.failedKey != nil {
                self.failedKey = nil
            }
            if self.lastFailureWasExplicit {
                self.lastFailureWasExplicit = false
            }
            if self.failedAttempts != 0 {
                self.failedAttempts = 0
            }
        }
        if Thread.isMainThread {
            update()
        } else {
            DispatchQueue.main.async(execute: update)
        }
    }

    private func applyFailure(
        forKey key: RequestKey,
        forGeneration generation: UInt64,
        isExplicitFailure: Bool
    ) {
        let failedAt = clock()
        let update = { [weak self] in
            guard let self else { return }
            self.stateLock.lock()
            let isCurrent = self.activeRequestGeneration == generation
            if isCurrent {
                self.isRequestInFlight = false
                self.activeWaiter = nil
                self.lastFailedAt = failedAt
            }
            self.stateLock.unlock()
            guard isCurrent else { return }
            if self.image != nil {
                self.image = nil
            }
            if self.loadedKey != nil {
                self.loadedKey = nil
            }
            self.failedKey = key
            self.lastFailureWasExplicit = isExplicitFailure
            self.failedAttempts += 1
        }
        if Thread.isMainThread {
            update()
        } else {
            DispatchQueue.main.async(execute: update)
        }
    }

    private func applyCleared(forGeneration generation: UInt64, resetFailureCount: Bool) {
        let update = { [weak self] in
            guard let self else { return }
            self.stateLock.lock()
            let isCurrent = self.activeRequestGeneration == generation
            self.stateLock.unlock()
            guard isCurrent else { return }
            if self.image != nil {
                self.image = nil
            }
            if self.loadedKey != nil {
                self.loadedKey = nil
            }
            if resetFailureCount {
                if self.failedKey != nil {
                    self.failedKey = nil
                }
                if self.lastFailureWasExplicit {
                    self.lastFailureWasExplicit = false
                }
                if self.failedAttempts != 0 {
                    self.failedAttempts = 0
                }
            }
        }
        if Thread.isMainThread {
            update()
        } else {
            DispatchQueue.main.async(execute: update)
        }
    }
}
