import SwiftUI
import DcuiSchema

@available(iOS 15.0, *)
struct ExternalAsyncImage: View {
    private struct RetryTaskKey: Equatable {
        let requestKey: ImageDownloader.RequestKey
        let failedAttempts: Int
    }

    let urlString: String
    let scale: ImageRenderScale?
    let altString: String
    let loader: RoktUXImageLoader
    let onImageChange: ((UIImage?) -> Void)?
    let onInvalid: (() -> Void)?
    @StateObject private var imageDownloader: ImageDownloader

    init(
        urlString: String,
        scale: ImageRenderScale?,
        altString: String,
        loader: RoktUXImageLoader,
        inFlightTimeout: TimeInterval = ImageDownloader.defaultInFlightTimeoutSeconds,
        retryBaseDelay: TimeInterval = ImageDownloader.defaultRetryBaseDelaySeconds,
        onImageChange: ((UIImage?) -> Void)? = nil,
        onInvalid: (() -> Void)? = nil
    ) {
        self.urlString = urlString
        self.scale = scale
        self.altString = altString
        self.loader = loader
        self.onImageChange = onImageChange
        self.onInvalid = onInvalid
        _imageDownloader = StateObject(
            wrappedValue: ImageDownloader(
                urlString: urlString,
                loader: loader,
                inFlightTimeout: inFlightTimeout,
                retryBaseDelay: retryBaseDelay
            )
        )
    }

    private var requestKey: ImageDownloader.RequestKey {
        ImageDownloader.RequestKey(urlString: urlString, loader: loader)
    }

    var body: some View {
        let currentKey = requestKey
        let displayedImage = imageDownloader.image(for: currentKey)
        let failedAttempts = imageDownloader.failedAttempts(for: currentKey)
        // Keep a render node so onChange and task modifiers run before an image loads.
        ZStack {
            if let image = displayedImage {
                Image(uiImage: image)
                    .scaleIfNeeded(scale: scale)
                    .accessibilityLabel(altString)
                    .accessibilityHidden(altString.isEmpty)
            } else {
                Color.clear
                    .frame(width: 0, height: 0)
            }
        }
        .task(id: currentKey) {
            imageDownloader.load(urlString: urlString, loader: loader)
            onImageChange?(imageDownloader.image(for: currentKey))
        }
        .onChange(of: imageDownloader.image) { _ in
            onImageChange?(imageDownloader.image(for: currentKey))
        }
        .onAppear {
            onImageChange?(displayedImage)
            imageDownloader.load(urlString: urlString, loader: loader, allowRetry: true)
        }
        .task(id: RetryTaskKey(requestKey: currentKey, failedAttempts: failedAttempts)) {
            guard !Task.isCancelled else { return }
            let currentFailedAttempts = imageDownloader.failedAttempts(for: currentKey)
            guard currentFailedAttempts > 0, imageDownloader.image(for: currentKey) == nil else { return }
            if currentFailedAttempts > ImageDownloader.maxAutomaticRetries {
                if imageDownloader.hasExplicitFailure(for: currentKey) {
                    onInvalid?()
                }
                return
            }
            let delay = imageDownloader.retryDelayNanoseconds(forAttempt: currentFailedAttempts)
            if delay > 0 {
                try? await Task.sleep(nanoseconds: delay)
            }
            guard !Task.isCancelled else { return }
            imageDownloader.load(
                urlString: urlString,
                loader: loader,
                allowRetry: true,
                bypassRetryCooldown: true
            )
        }
    }
}
