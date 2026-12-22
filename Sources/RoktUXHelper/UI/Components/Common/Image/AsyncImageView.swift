import SwiftUI
import Combine
import DcuiSchema

@available(iOS 15, *)
struct AsyncImageView: View {
    @SwiftUI.Environment(\.colorScheme) var colorScheme

    let imageUrl: ThemeUrl?
    let scale: ImageRenderScale?
    var alt: String?
    var imageLoader: RoktUXImageLoader?
    var defersInlineBase64Decode: Bool = false
    var deferredPlaceholderSize: CGSize?
    var resolvesDeferredSizingWhenHeaderMissing: Bool = false
    var onBase64DecodedSize: ((CGSize) -> Void)?

    private var altString: String {
        alt ?? ""
    }

    private var imgURL: String {
        switch colorScheme {
        case .dark:
            imageUrl?.dark ?? ""
        default:
            imageUrl?.light ?? ""
        }
    }

    private var trimmedURLSlice: Substring {
        let whitespace = CharacterSet.whitespacesAndNewlines
        guard let start = imgURL.unicodeScalars.firstIndex(where: { !whitespace.contains($0) }),
              let end = imgURL.unicodeScalars.lastIndex(where: { !whitespace.contains($0) })
        else {
            return imgURL[imgURL.startIndex..<imgURL.startIndex]
        }
        return imgURL[start..<imgURL.unicodeScalars.index(after: end)]
    }

    // True when the trimmed URL begins with a `data:` scheme prefix (case-insensitive).
    // Any `data:` URI that does not match a valid `data:image/<subtype>;base64,` URI or an
    // in-limit non-base64 `data:image/<subtype>,` URI (when a host `imageLoader` is configured)
    // is rejected rather than forwarded to remote image loaders.
    var isDataURI: Bool {
        SelectDecodeLimits.asciiCaseInsensitivePrefixEnd(
            in: trimmedURLSlice.utf8,
            matching: SelectDecodeLimits.dataSchemePrefixUTF8
        ) != nil
    }

    // True when the trimmed URL is a non-base64 `data:image/<subtype>[,;...],<payload>` URI
    // with a non-empty subtype and a non-empty payload within `Base64Image.maxBase64PayloadBytes`.
    var isInLimitNonBase64ImageDataURI: Bool {
        let trimmed = trimmedURLSlice
        guard let prefixEnd = SelectDecodeLimits.asciiCaseInsensitivePrefixEnd(
            in: trimmed.utf8,
            matching: SelectDecodeLimits.dataImagePrefixUTF8
        ),
              let commaIndex = trimmed[prefixEnd...].utf8.firstIndex(of: UInt8(ascii: ","))
        else { return false }

        let headerUTF8 = trimmed[prefixEnd..<commaIndex].utf8
        guard let firstHeaderByte = headerUTF8.first,
              firstHeaderByte != UInt8(ascii: ";"),
              !SelectDecodeLimits.containsASCIICaseInsensitive(SelectDecodeLimits.base64MarkerUTF8, in: headerUTF8)
        else { return false }

        let payloadStart = trimmed.utf8.index(after: commaIndex)
        let payloadUTF8 = trimmed[payloadStart...].utf8
        return !payloadUTF8.isEmpty && payloadUTF8.count <= Base64Image.maxBase64PayloadBytes
    }

    static func base64PayloadSlice(from urlString: String) -> Substring? {
        let whitespace = CharacterSet.whitespacesAndNewlines
        guard let start = urlString.unicodeScalars.firstIndex(where: { !whitespace.contains($0) }),
              let end = urlString.unicodeScalars.lastIndex(where: { !whitespace.contains($0) })
        else { return nil }
        let trimmed = urlString[start..<urlString.unicodeScalars.index(after: end)]
        guard let prefixEnd = SelectDecodeLimits.asciiCaseInsensitivePrefixEnd(
            in: trimmed.utf8,
            matching: SelectDecodeLimits.dataImagePrefixUTF8
        ),
              let commaIndex = trimmed[prefixEnd...].utf8.firstIndex(of: UInt8(ascii: ","))
        else { return nil }

        let headerUTF8 = trimmed[prefixEnd..<commaIndex].utf8
        guard headerUTF8.count > SelectDecodeLimits.base64MarkerUTF8.count,
              SelectDecodeLimits.hasASCIICaseInsensitiveSuffix(SelectDecodeLimits.base64MarkerUTF8, in: headerUTF8)
        else { return nil }

        let payloadStart = trimmed.utf8.index(after: commaIndex)
        return trimmed[payloadStart...]
    }

    var stringBase64: String {
        Self.base64PayloadSlice(from: imgURL).map(String.init) ?? imgURL
    }

    var isURLBase64Image: Bool {
        Self.base64PayloadSlice(from: imgURL) != nil
    }

    var decodedBase64Image: UIImage? {
        guard let payload = Self.base64PayloadSlice(from: imgURL) else { return nil }
        if case .decoded(let image) = Base64Image.decodeResult(base64Payload: payload) {
            return image
        }
        return nil
    }

    private enum Base64RenderState {
        case notBase64
        case deferred(CGSize?)
        case resolved(Base64Image.DecodeResult)
        case pendingAsyncDecode(Substring, CGSize?)
    }

    private struct Base64TaskID: Equatable {
        let url: String
        let needsDecode: Bool
        let deferred: Bool
        let resolvedUnsupportedFormat: Bool
        let needsDeferredClassification: Bool
    }

    private var base64RenderState: Base64RenderState {
        let url = imgURL
        guard let payload = Self.base64PayloadSlice(from: url) else {
            return .notBase64
        }
        if let retained = decodedBase64State,
           retained.url == url,
           let result = retained.handle.result {
            if case .unsupportedFormat = result {
                return .resolved(result)
            }
            if !defersInlineBase64Decode {
                return .resolved(result)
            }
        }
        if defersInlineBase64Decode {
            if let deferredPlaceholderSize {
                return .deferred(deferredPlaceholderSize)
            }
            if let headerSize = Base64Image.headerPixelSize(base64Payload: payload) {
                return .deferred(headerSize)
            }
            if resolvesDeferredSizingWhenHeaderMissing,
               let cached = Base64Image.cachedDecodeResult(base64Payload: payload) {
                switch cached {
                case .unsupportedFormat where imageLoader != nil:
                    return .resolved(.unsupportedFormat)
                case .decoded(let image):
                    return .deferred(image.size)
                default:
                    return .deferred(nil)
                }
            }
            return .deferred(nil)
        }
        switch Base64Image.syncDecodeResultIfSmall(base64Payload: payload) {
        case .resolved(let result):
            return .resolved(result)
        case .needsAsyncDecode:
            return .pendingAsyncDecode(
                payload,
                deferredPlaceholderSize ?? Base64Image.headerPixelSize(base64Payload: payload)
            )
        }
    }

    @Binding var isImageValid: Bool
    @State private var decodedBase64State: (url: String, handle: Base64Image.RetainedDecodeHandle)?

    init(imageUrl: ThemeUrl?,
         scale: ImageRenderScale?,
         alt: String? = nil,
         imageLoader: RoktUXImageLoader? = nil,
         isImageValid: Binding<Bool>,
         defersInlineBase64Decode: Bool = false,
         deferredPlaceholderSize: CGSize? = nil,
         resolvesDeferredSizingWhenHeaderMissing: Bool = false,
         onBase64DecodedSize: ((CGSize) -> Void)? = nil) {
        self.imageUrl = imageUrl
        self.scale = scale
        self.alt = alt
        self.imageLoader = imageLoader
        self._isImageValid = isImageValid
        self.defersInlineBase64Decode = defersInlineBase64Decode
        self.deferredPlaceholderSize = deferredPlaceholderSize
        self.resolvesDeferredSizingWhenHeaderMissing = resolvesDeferredSizingWhenHeaderMissing
        self.onBase64DecodedSize = onBase64DecodedSize
    }

    var body: some View {
        if imageUrl != nil {
            let state = base64RenderState
            if case .notBase64 = state {
                nonBase64View
            } else {
                let needsDecode: Bool = {
                    if case .pendingAsyncDecode = state { return true }
                    return false
                }()
                let resolvedUnsupportedFormat: Bool = {
                    if case .resolved(.unsupportedFormat) = state { return true }
                    return false
                }()
                let needsDeferredClassification: Bool = {
                    if defersInlineBase64Decode,
                       resolvesDeferredSizingWhenHeaderMissing,
                       deferredPlaceholderSize == nil,
                       case .deferred(nil) = state {
                        return true
                    }
                    return false
                }()
                ZStack {
                    switch state {
                    case .resolved(let decodeResult):
                        resolvedBase64View(decodeResult)
                    case .pendingAsyncDecode(_, let headerSize), .deferred(let headerSize):
                        placeholderView(headerSize: headerSize)
                    case .notBase64:
                        EmptyView()
                    }
                }
                .task(
                    id: Base64TaskID(
                        url: imgURL,
                        needsDecode: needsDecode,
                        deferred: defersInlineBase64Decode,
                        resolvedUnsupportedFormat: resolvedUnsupportedFormat,
                        needsDeferredClassification: needsDeferredClassification
                    )
                ) {
                    guard !Task.isCancelled else { return }
                    let url = imgURL
                    if defersInlineBase64Decode {
                        if case .resolved(.unsupportedFormat) = state {
                            if decodedBase64State?.url != url || decodedBase64State?.handle.result == nil {
                                decodedBase64State?.handle.release()
                                decodedBase64State = (
                                    url,
                                    Base64Image.retainDecodedResult(.unsupportedFormat, evictable: false)
                                )
                            }
                            return
                        }
                        if needsDeferredClassification, let payload = Self.base64PayloadSlice(from: url) {
                            let result = await Base64Image.decodeResultAsync(base64String: String(payload))
                            guard !Task.isCancelled else { return }
                            switch result {
                            case .unsupportedFormat where imageLoader != nil:
                                decodedBase64State?.handle.release()
                                decodedBase64State = (
                                    url,
                                    Base64Image.retainDecodedResult(.unsupportedFormat, evictable: false)
                                )
                            case .decoded(let image):
                                decodedBase64State?.handle.release()
                                decodedBase64State = nil
                                onBase64DecodedSize?(image.size)
                            default:
                                decodedBase64State?.handle.release()
                                decodedBase64State = nil
                            }
                            return
                        }
                        if let retained = decodedBase64State,
                           retained.url == url,
                           case .unsupportedFormat? = retained.handle.result {
                            return
                        }
                        decodedBase64State?.handle.release()
                        decodedBase64State = nil
                        return
                    }
                    if let retained = decodedBase64State,
                       retained.url == url,
                       retained.handle.result != nil {
                        return
                    }
                    switch state {
                    case .resolved(let decodeResult):
                        guard !Task.isCancelled else { return }
                        decodedBase64State?.handle.release()
                        decodedBase64State = (url, Base64Image.retainDecodedResult(decodeResult, evictable: false))
                        if case .decoded(let image) = decodeResult {
                            onBase64DecodedSize?(image.size)
                        }
                    case .pendingAsyncDecode(let payload, _):
                        let payloadCopy = String(payload)
                        let result = await Base64Image.decodeResultAsync(base64String: payloadCopy)
                        guard !Task.isCancelled else { return }
                        decodedBase64State?.handle.release()
                        decodedBase64State = (url, Base64Image.retainDecodedResult(result, evictable: false))
                        if case .decoded(let image) = result {
                            onBase64DecodedSize?(image.size)
                        }
                    case .notBase64, .deferred:
                        break
                    }
                }
                .onDisappear {
                    decodedBase64State?.handle.release()
                    decodedBase64State = nil
                }
            }
        } else {
            EmptyView()
        }
    }

    @ViewBuilder
    private func placeholderView(headerSize: CGSize?) -> some View {
        if let headerSize, headerSize.width > 0, headerSize.height > 0 {
            switch scale ?? .fit {
            case .crop:
                Color.clear
                    .frame(width: headerSize.width, height: headerSize.height)
            case .fill:
                Color.clear
                    .frame(idealWidth: headerSize.width, idealHeight: headerSize.height)
                    .aspectRatio(headerSize, contentMode: .fill)
                    .clipped()
            case .fit:
                Color.clear
                    .frame(idealWidth: headerSize.width, idealHeight: headerSize.height)
                    .aspectRatio(headerSize, contentMode: .fit)
            }
        } else {
            // Keep a render node so SwiftUI starts the off-main-thread decode task.
            Color.clear
                .frame(width: 0, height: 0)
        }
    }

    @ViewBuilder
    private func resolvedBase64View(_ decodeResult: Base64Image.DecodeResult) -> some View {
        switch decodeResult {
        case .decoded(let base64Image):
            Base64Image(scale: scale,
                        altString: altString,
                        base64Image: base64Image)
        case .unsupportedFormat:
            if let imageLoader {
                ExternalAsyncImage(urlString: imgURL,
                                   scale: scale,
                                   altString: altString,
                                   loader: imageLoader,
                                   onInvalid: { isImageValid = false })
            } else {
                let _ = setImageAsInvalid() // swiftlint:disable:this redundant_discardable_let
                EmptyView()
            }
        case .rejected:
            let _ = setImageAsInvalid() // swiftlint:disable:this redundant_discardable_let
            EmptyView()
        }
    }

    @ViewBuilder
    private var nonBase64View: some View {
        if isInLimitNonBase64ImageDataURI {
            if let imageLoader {
                ExternalAsyncImage(urlString: imgURL,
                                   scale: scale,
                                   altString: altString,
                                   loader: imageLoader,
                                   onInvalid: { isImageValid = false })
            } else {
                let _ = setImageAsInvalid() // swiftlint:disable:this redundant_discardable_let
                EmptyView()
            }
        } else if isDataURI {
            let _ = setImageAsInvalid() // swiftlint:disable:this redundant_discardable_let
            EmptyView()
        } else if let imageLoader {
            ExternalAsyncImage(urlString: imgURL,
                               scale: scale,
                               altString: altString,
                               loader: imageLoader,
                               onInvalid: { isImageValid = false })
        } else {
            BoundedRemoteAsyncImage(urlString: imgURL, scale: scale) { isImageValid = false }
                .accessibilityLabel(altString)
                .accessibilityHidden(altString.isEmpty)
        }
    }

    func setImageAsInvalid() {
        DispatchQueue.main.async {
            isImageValid = false
        }
    }
}
