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

    private var trimmedURL: String {
        imgURL.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // True when the trimmed URL begins with a `data:` scheme prefix (case-insensitive).
    // Any `data:` URI that does not match a valid `data:image/<subtype>;base64,` URI or an
    // in-limit non-base64 `data:image/<subtype>,` URI (when a host `imageLoader` is configured)
    // is rejected rather than forwarded to remote image loaders.
    var isDataURI: Bool {
        SelectDecodeLimits.asciiCaseInsensitivePrefixEnd(
            in: trimmedURL[...].utf8,
            matching: SelectDecodeLimits.dataSchemePrefixUTF8
        ) != nil
    }

    // True when the trimmed URL is a non-base64 `data:image/<subtype>[,;...],<payload>` URI
    // with a non-empty subtype and a non-empty payload within `Base64Image.maxBase64PayloadBytes`.
    var isInLimitNonBase64ImageDataURI: Bool {
        let trimmed = trimmedURL[...]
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

    // the payload of a data:image/<subtype>;base64,<payload> URI, or nil when the
    // string is not one. The prefix must appear at the start of the trimmed URL
    // and the suffix is searched for after the prefix, so the two markers cannot
    // pair up out of order or match inside a remote URL.
    private static func base64Payload(from urlString: String) -> String? {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)[...]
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
        return String(trimmed[payloadStart...])
    }

    private var base64Payload: String? {
        Self.base64Payload(from: trimmedURL)
    }

    var stringBase64: String {
        base64Payload ?? imgURL
    }

    var isURLBase64Image: Bool {
        base64Payload != nil
    }

    private final class LazyDecodeBox {
        private let lock = NSLock()
        private var lightResult: Base64Image.DecodeResult?
        private var decodedLight = false
        private var darkResult: Base64Image.DecodeResult?
        private var decodedDark = false

        var hasDecodedLight: Bool {
            lock.lock()
            defer { lock.unlock() }
            return decodedLight
        }

        var hasDecodedDark: Bool {
            lock.lock()
            defer { lock.unlock() }
            return decodedDark
        }

        func result(for colorScheme: ColorScheme, urlString: String) -> Base64Image.DecodeResult? {
            lock.lock()
            defer { lock.unlock() }
            switch colorScheme {
            case .dark:
                if !decodedDark {
                    darkResult = AsyncImageView.base64Payload(from: urlString).map {
                        Base64Image.decodeResult(base64String: $0)
                    }
                    decodedDark = true
                }
                return darkResult
            default:
                if !decodedLight {
                    lightResult = AsyncImageView.base64Payload(from: urlString).map {
                        Base64Image.decodeResult(base64String: $0)
                    }
                    decodedLight = true
                }
                return lightResult
            }
        }
    }

    private let decodeBox = LazyDecodeBox()

    var hasDecodedLightBase64: Bool {
        decodeBox.hasDecodedLight
    }

    var hasDecodedDarkBase64: Bool {
        decodeBox.hasDecodedDark
    }

    private var currentDecodeResult: Base64Image.DecodeResult? {
        decodeBox.result(for: colorScheme, urlString: imgURL)
    }

    var decodedBase64Image: UIImage? {
        if case .decoded(let image) = currentDecodeResult {
            return image
        }
        return nil
    }

    @Binding var isImageValid: Bool

    init(imageUrl: ThemeUrl?,
         scale: ImageRenderScale?,
         alt: String? = nil,
         imageLoader: RoktUXImageLoader? = nil,
         isImageValid: Binding<Bool>) {
        self.imageUrl = imageUrl
        self.scale = scale
        self.alt = alt
        self.imageLoader = imageLoader
        self._isImageValid = isImageValid
    }

    var body: some View {
        if imageUrl != nil {
            if let decodeResult = currentDecodeResult {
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
                                           loader: imageLoader)
                    } else {
                        let _ = setImageAsInvalid() // swiftlint:disable:this redundant_discardable_let
                        EmptyView()
                    }
                case .rejected:
                    let _ = setImageAsInvalid() // swiftlint:disable:this redundant_discardable_let
                    EmptyView()
                }
            } else if isInLimitNonBase64ImageDataURI {
                if let imageLoader {
                    ExternalAsyncImage(urlString: imgURL,
                                       scale: scale,
                                       altString: altString,
                                       loader: imageLoader)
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
                                   loader: imageLoader)
            } else {
                BoundedRemoteAsyncImage(urlString: imgURL, scale: scale) { isImageValid = false }
                    .accessibilityLabel(altString)
                    .accessibilityHidden(altString.isEmpty)
            }
        } else {
            EmptyView()
        }
    }

    func setImageAsInvalid() {
        DispatchQueue.main.async {
            isImageValid = false
        }
    }
}
