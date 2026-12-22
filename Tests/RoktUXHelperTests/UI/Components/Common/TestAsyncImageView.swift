import XCTest
import SwiftUI
import ViewInspector
import DcuiSchema
@testable import RoktUXHelper

@available(iOS 15.0, *)
final class TestAsyncImageView: XCTestCase {

    private final class SpyImageLoader: RoktUXImageLoader {
        private(set) var requestedURLs: [String] = []

        func loadImage(urlString: String,
                       completion: @escaping (Result<UIImage?, Error>) -> Void) {
            requestedURLs.append(urlString)
        }
    }

    private func sut(_ url: String,
                     imageLoader: RoktUXImageLoader? = nil,
                     isImageValid: Binding<Bool> = .constant(true)) -> AsyncImageView {
        AsyncImageView(imageUrl: ThemeUrl(light: url, dark: url),
                       scale: nil,
                       alt: nil,
                       imageLoader: imageLoader,
                       isImageValid: isImageValid)
    }

    // MARK: - Well formed data URIs

    func test_dataURI_stripsTheScheme() {
        let view = sut("data:image/png;base64,iVBORw0KGgo=")

        XCTAssertTrue(view.isURLBase64Image)
        XCTAssertEqual(view.stringBase64, "iVBORw0KGgo=")
    }

    func test_dataURI_withSubtypeContainingPunctuation_stripsTheScheme() {
        let view = sut("data:image/svg+xml;base64,PHN2Zz48L3N2Zz4=")

        XCTAssertTrue(view.isURLBase64Image)
        XCTAssertEqual(view.stringBase64, "PHN2Zz48L3N2Zz4=")
    }

    func test_dataURI_withSurroundingWhitespace_stripsTheScheme() {
        let view = sut("  \n\tdata:image/png;base64,iVBORw0KGgo=\n  ")

        XCTAssertTrue(view.isURLBase64Image)
        XCTAssertEqual(view.stringBase64, "iVBORw0KGgo=")
    }

    func test_dataURI_whenPayloadContainsSchemeMarker_preservesPayload() {
        let view = sut("data:image/png;base64,iVBORw0KGgo=data:image/png;base64,")

        XCTAssertTrue(view.isURLBase64Image)
        XCTAssertEqual(view.stringBase64, "iVBORw0KGgo=data:image/png;base64,")
    }

    // MARK: - Strings that are not data URIs

    func test_remoteURL_isLeftAlone() {
        let view = sut("https://example.test/logo.png")

        XCTAssertFalse(view.isURLBase64Image)
        XCTAssertEqual(view.stringBase64, "https://example.test/logo.png")
    }

    func test_emptyURL_isLeftAlone() {
        let view = sut("")

        XCTAssertFalse(view.isURLBase64Image)
        XCTAssertEqual(view.stringBase64, "")
    }

    func test_dataURISubstringInsideRemoteURL_isNotTreatedAsBase64Image() throws {
        let remoteWithEmbeddedDataURI = "https://example.test/track?img=data:image/png;base64,iVBORw0KGgo="
        let view = sut(remoteWithEmbeddedDataURI)

        XCTAssertFalse(view.isURLBase64Image)
        XCTAssertEqual(view.stringBase64, remoteWithEmbeddedDataURI)
        XCTAssertNil(view.decodedBase64Image)
        XCTAssertNoThrow(try view.inspect().find(BoundedRemoteAsyncImage.self))
    }

    func test_dataURIWithEmptySubtype_isRejectedAndDoesNotReachLoaders() {
        let loader = SpyImageLoader()
        let viewWithoutLoader = sut("data:image/;base64,iVBORw0KGgo=")
        let viewWithLoader = sut("data:image/;base64,iVBORw0KGgo=", imageLoader: loader)

        XCTAssertTrue(viewWithoutLoader.isDataURI)
        XCTAssertFalse(viewWithoutLoader.isURLBase64Image)
        XCTAssertEqual(viewWithoutLoader.stringBase64, "data:image/;base64,iVBORw0KGgo=")
        XCTAssertThrowsError(try viewWithoutLoader.inspect().find(BoundedRemoteAsyncImage.self))
        XCTAssertThrowsError(try viewWithLoader.inspect().find(ExternalAsyncImage.self))
        XCTAssertTrue(loader.requestedURLs.isEmpty)
    }

    func test_malformedOrNonImageDataURIs_areRejectedAndDoNotReachLoaders() {
        let malformedDataURIs = [
            "data:application/octet-stream;base64,iVBORw0KGgo=",
            "data:image/,rawbytes",
            "data:image/png;base64",
            "data:text/plain,hello",
            "  DATA:text/plain;base64,SGVsbG8= "
        ]

        for uri in malformedDataURIs {
            let loader = SpyImageLoader()
            let viewWithoutLoader = sut(uri)
            let viewWithLoader = sut(uri, imageLoader: loader)

            XCTAssertTrue(viewWithoutLoader.isDataURI, "Expected isDataURI to be true for \(uri)")
            XCTAssertFalse(viewWithoutLoader.isURLBase64Image, "Expected isURLBase64Image to be false for \(uri)")
            XCTAssertFalse(viewWithoutLoader.isInLimitNonBase64ImageDataURI,
                           "Expected isInLimitNonBase64ImageDataURI to be false for \(uri)")
            XCTAssertThrowsError(try viewWithoutLoader.inspect().find(Base64Image.self))
            XCTAssertThrowsError(try viewWithoutLoader.inspect().find(BoundedRemoteAsyncImage.self))
            XCTAssertThrowsError(try viewWithLoader.inspect().find(ExternalAsyncImage.self))
            XCTAssertTrue(loader.requestedURLs.isEmpty)
        }
    }

    // MARK: - Markers in the wrong order

    func test_suffixBeforePrefix_isLeftAlone() {
        let view = sut("https://example.test/a;base64,b#data:image/png")

        XCTAssertFalse(view.isDataURI)
        XCTAssertFalse(view.isURLBase64Image)
        XCTAssertEqual(view.stringBase64, "https://example.test/a;base64,b#data:image/png")
    }

    func test_suffixBeforePrefix_rendersAsARemoteImage() throws {
        let view = sut("https://example.test/a;base64,b#data:image/png")

        XCTAssertNoThrow(try view.inspect().find(BoundedRemoteAsyncImage.self))
    }

    func test_suffixWithoutItsComma_isLeftAlone() {
        let view = sut("data:image/png;base64")

        XCTAssertTrue(view.isDataURI)
        XCTAssertFalse(view.isURLBase64Image)
        XCTAssertEqual(view.stringBase64, "data:image/png;base64")
        XCTAssertThrowsError(try view.inspect().find(BoundedRemoteAsyncImage.self))
    }

    // MARK: - Bounded decoding (payload size and pixel dimensions)

    func test_validSmallPNGDataURI_decodesAndRendersBase64Image() throws {
        let oneByOnePNG = "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII="
        let view = sut(oneByOnePNG)

        XCTAssertTrue(view.isURLBase64Image)
        XCTAssertNotNil(view.decodedBase64Image)
        XCTAssertEqual(view.decodedBase64Image?.size, CGSize(width: 1, height: 1))
        XCTAssertNoThrow(try view.inspect().find(Base64Image.self))
    }

    func test_percentEncodedOrLineWrappedPNGDataURI_decodesAndRendersBase64Image() throws {
        let uris = [
            "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII%3D",
            "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAA\nC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII="
        ]

        for uri in uris {
            let view = sut(uri)

            XCTAssertTrue(view.isURLBase64Image)
            XCTAssertEqual(view.decodedBase64Image?.size, CGSize(width: 1, height: 1))
            XCTAssertNoThrow(try view.inspect().find(Base64Image.self))
        }
    }

    @MainActor
    func test_undecodableBase64PayloadWithinSizeLimit_withImageLoader_fallsBackToExternalAsyncImage() throws {
        let uri = "data:image/png;base64,not*valid*base64"
        let loader = SpyImageLoader()
        let view = sut(uri, imageLoader: loader)

        XCTAssertTrue(view.isURLBase64Image)
        XCTAssertNil(view.decodedBase64Image)
        XCTAssertNoThrow(try view.inspect().find(ExternalAsyncImage.self))
        let host = UIHostingController(rootView: view)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 100, height: 100))
        window.rootViewController = host
        window.isHidden = false
        defer {
            window.isHidden = true
            window.rootViewController = nil
        }
        host.view.layoutIfNeeded()
        XCTAssertEqual(loader.requestedURLs, [uri])
    }

    func test_undecodableBase64PayloadWithinSizeLimit_withoutImageLoader_isRejected() {
        let view = sut("data:image/png;base64,not*valid*base64")

        XCTAssertTrue(view.isURLBase64Image)
        XCTAssertNil(view.decodedBase64Image)
        XCTAssertThrowsError(try view.inspect().find(Base64Image.self))
        XCTAssertThrowsError(try view.inspect().find(ExternalAsyncImage.self))
        XCTAssertThrowsError(try view.inspect().find(BoundedRemoteAsyncImage.self))
    }

    @MainActor
    func test_svgDataURIWithinSizeLimit_withImageLoader_fallsBackToExternalAsyncImage() throws {
        let svgURI = "data:image/svg+xml;base64,PHN2Zz48L3N2Zz4="
        let loader = SpyImageLoader()
        let view = sut(svgURI, imageLoader: loader)

        XCTAssertTrue(view.isURLBase64Image)
        XCTAssertNil(view.decodedBase64Image)
        XCTAssertNoThrow(try view.inspect().find(ExternalAsyncImage.self))
        let host = UIHostingController(rootView: view)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 100, height: 100))
        window.rootViewController = host
        window.isHidden = false
        defer {
            window.isHidden = true
            window.rootViewController = nil
        }
        host.view.layoutIfNeeded()
        XCTAssertEqual(loader.requestedURLs, [svgURI])
    }

    func test_svgDataURIWithinSizeLimit_withoutImageLoader_isRejectedWithoutAsyncImageFallback() {
        let svgURI = "data:image/svg+xml;base64,PHN2Zz48L3N2Zz4="
        let view = sut(svgURI)

        XCTAssertTrue(view.isURLBase64Image)
        XCTAssertNil(view.decodedBase64Image)
        XCTAssertThrowsError(try view.inspect().find(Base64Image.self))
        XCTAssertThrowsError(try view.inspect().find(ExternalAsyncImage.self))
        XCTAssertThrowsError(try view.inspect().find(BoundedRemoteAsyncImage.self))
    }

    @MainActor
    func test_nonBase64SVGDataURIWithinSizeLimit_withImageLoader_fallsBackToExternalAsyncImage() throws {
        let svgURIs = [
            "data:image/svg+xml,%3Csvg%20xmlns%3D%22http://www.w3.org/2000/svg%22%3E%3C/svg%3E",
            "data:image/svg+xml;utf8,<svg xmlns=\"http://www.w3.org/2000/svg\"></svg>"
        ]

        for svgURI in svgURIs {
            let loader = SpyImageLoader()
            let view = sut(svgURI, imageLoader: loader)

            XCTAssertTrue(view.isDataURI)
            XCTAssertFalse(view.isURLBase64Image)
            XCTAssertTrue(view.isInLimitNonBase64ImageDataURI)
            XCTAssertNoThrow(try view.inspect().find(ExternalAsyncImage.self))
            let host = UIHostingController(rootView: view)
            let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 100, height: 100))
            window.rootViewController = host
            window.isHidden = false
            defer {
                window.isHidden = true
                window.rootViewController = nil
            }
            host.view.layoutIfNeeded()
            XCTAssertEqual(loader.requestedURLs, [svgURI])
        }
    }

    func test_nonBase64SVGDataURIWithinSizeLimit_withoutImageLoader_marksInvalidAndIsRejected() {
        let svgURIs = [
            "data:image/svg+xml,%3Csvg%20xmlns%3D%22http://www.w3.org/2000/svg%22%3E%3C/svg%3E",
            "data:image/svg+xml;utf8,<svg xmlns=\"http://www.w3.org/2000/svg\"></svg>"
        ]

        for svgURI in svgURIs {
            var isValid = true
            let binding = Binding(get: { isValid }, set: { isValid = $0 })
            let view = sut(svgURI, isImageValid: binding)

            XCTAssertTrue(view.isDataURI)
            XCTAssertFalse(view.isURLBase64Image)
            XCTAssertTrue(view.isInLimitNonBase64ImageDataURI)
            XCTAssertThrowsError(try view.inspect().find(Base64Image.self))
            XCTAssertThrowsError(try view.inspect().find(ExternalAsyncImage.self))
            XCTAssertThrowsError(try view.inspect().find(BoundedRemoteAsyncImage.self))

            let invalidated = expectation(description: "isImageValid updated for \(svgURI)")
            DispatchQueue.main.async {
                invalidated.fulfill()
            }
            wait(for: [invalidated], timeout: 1.0)
            XCTAssertFalse(isValid)
        }
    }

    func test_oversizedOrInvalidNonBase64DataURIs_withImageLoader_areRejected() {
        let oversizedPayload = String(repeating: "a", count: Base64Image.maxBase64PayloadBytes + 1)
        let invalidNonBase64URIs = [
            "data:image/svg+xml," + oversizedPayload,
            "data:image/svg+xml,",
            "data:image/,<svg></svg>",
            "data:image/;utf8,<svg></svg>",
            "data:image/;\u{0301}utf8,<svg></svg>",
            "data:text/plain,hello"
        ]

        for uri in invalidNonBase64URIs {
            let loader = SpyImageLoader()
            let view = sut(uri, imageLoader: loader)

            XCTAssertTrue(view.isDataURI, "Expected isDataURI to be true for \(uri.prefix(40))")
            XCTAssertFalse(view.isURLBase64Image, "Expected isURLBase64Image to be false for \(uri.prefix(40))")
            XCTAssertFalse(view.isInLimitNonBase64ImageDataURI,
                           "Expected isInLimitNonBase64ImageDataURI to be false for \(uri.prefix(40))")
            XCTAssertThrowsError(try view.inspect().find(Base64Image.self))
            XCTAssertThrowsError(try view.inspect().find(ExternalAsyncImage.self))
            XCTAssertThrowsError(try view.inspect().find(BoundedRemoteAsyncImage.self))
            XCTAssertTrue(loader.requestedURLs.isEmpty)
        }
    }

    func test_dataURIWithPrependScalarBeforeDelimiter_doesNotTrapAndMatchesExpectedValidity() {
        let nonBase64View = sut("data:image/svg+xml\u{0600},<svg></svg>")
        XCTAssertTrue(nonBase64View.isDataURI)
        XCTAssertFalse(nonBase64View.isURLBase64Image)
        XCTAssertTrue(nonBase64View.isInLimitNonBase64ImageDataURI)

        let commaBeforeBase64View = sut("data:image/png\u{0600},foo;base64,iVBORw0KGgo=")
        XCTAssertTrue(commaBeforeBase64View.isDataURI)
        XCTAssertFalse(commaBeforeBase64View.isURLBase64Image)
        XCTAssertTrue(commaBeforeBase64View.isInLimitNonBase64ImageDataURI)

        let base64View = sut("data:image/png\u{0600};base64,iVBORw0KGgo=")
        XCTAssertTrue(base64View.isDataURI)
        XCTAssertTrue(base64View.isURLBase64Image)
        XCTAssertEqual(base64View.stringBase64, "iVBORw0KGgo=")
        XCTAssertFalse(base64View.isInLimitNonBase64ImageDataURI)
    }

    func test_oversizedSVGDataURI_withImageLoader_isRejectedAndDoesNotFallbackToImageLoader() {
        let oversizedPayload = String(repeating: "A", count: Base64Image.maxBase64PayloadBytes + 4)
        let loader = SpyImageLoader()
        let view = sut("data:image/svg+xml;base64," + oversizedPayload, imageLoader: loader)

        XCTAssertTrue(view.isURLBase64Image)
        XCTAssertNil(view.decodedBase64Image)
        XCTAssertThrowsError(try view.inspect().find(Base64Image.self))
        XCTAssertThrowsError(try view.inspect().find(ExternalAsyncImage.self))
        XCTAssertTrue(loader.requestedURLs.isEmpty)
    }

    func test_oversizedBase64Payload_isRejectedAndDoesNotFallbackToRemoteLoader() {
        let oversizedPayload = String(repeating: "A", count: Base64Image.maxBase64PayloadBytes + 4)
        let loader = SpyImageLoader()
        let view = sut("data:image/png;base64," + oversizedPayload)
        let viewWithLoader = sut("data:image/png;base64," + oversizedPayload, imageLoader: loader)

        XCTAssertTrue(view.isURLBase64Image)
        XCTAssertNil(view.decodedBase64Image)
        XCTAssertNil(Base64Image.decode(base64String: oversizedPayload))
        XCTAssertThrowsError(try view.inspect().find(Base64Image.self))
        XCTAssertThrowsError(try view.inspect().find(BoundedRemoteAsyncImage.self))
        XCTAssertThrowsError(try viewWithLoader.inspect().find(ExternalAsyncImage.self))
        XCTAssertTrue(loader.requestedURLs.isEmpty)
    }

    func test_oversizedDecodedData_isRejected() {
        let oversizedData = Data(count: Base64Image.maxBase64PayloadBytes + 1)

        XCTAssertNil(Base64Image.decode(data: oversizedData))
    }

    func test_declaredHugeDimensionsInSmallPNGPayload_isRejectedBeforeBitmapAllocation() {
        // 68-byte PNG whose IHDR chunk declares 30000x30000 pixels (~3.6 GB if rasterized as RGBA).
        let hugeHeaderPNG = "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAdTAAAHUwCAQAAADMLjAxAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII="
        let loader = SpyImageLoader()
        let view = sut(hugeHeaderPNG)
        let viewWithLoader = sut(hugeHeaderPNG, imageLoader: loader)

        XCTAssertTrue(view.isURLBase64Image)
        XCTAssertNil(view.decodedBase64Image)
        XCTAssertThrowsError(try view.inspect().find(Base64Image.self))
        XCTAssertThrowsError(try view.inspect().find(BoundedRemoteAsyncImage.self))
        XCTAssertThrowsError(try viewWithLoader.inspect().find(ExternalAsyncImage.self))
        XCTAssertTrue(loader.requestedURLs.isEmpty)
    }

    func test_imageExceedingMaxPixelDimension_isRejected() throws {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        let tooWideImage = UIGraphicsImageRenderer(
            size: CGSize(width: Base64Image.maxPixelDimension + 1, height: 1),
            format: format
        ).image { context in
            UIColor.red.setFill()
            context.fill(CGRect(x: 0, y: 0, width: Base64Image.maxPixelDimension + 1, height: 1))
        }
        let pngData = try XCTUnwrap(tooWideImage.pngData())
        let dataURI = "data:image/png;base64," + pngData.base64EncodedString()
        let view = sut(dataURI)

        XCTAssertTrue(view.isURLBase64Image)
        XCTAssertNil(view.decodedBase64Image)
        XCTAssertNil(Base64Image.decode(data: pngData))
    }

    func test_imageExceedingMaxTotalPixels_isRejected() throws {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        let side = 2_049 // 2049 <= maxPixelDimension (4096), but 2049 * 2049 = 4,198,401 > maxTotalPixels (4,194,304)
        let tooManyPixelsImage = UIGraphicsImageRenderer(
            size: CGSize(width: side, height: side),
            format: format
        ).image { context in
            UIColor.blue.setFill()
            context.fill(CGRect(x: 0, y: 0, width: side, height: side))
        }
        let pngData = try XCTUnwrap(tooManyPixelsImage.pngData())
        let dataURI = "data:image/png;base64," + pngData.base64EncodedString()
        let view = sut(dataURI)

        XCTAssertTrue(view.isURLBase64Image)
        XCTAssertNil(view.decodedBase64Image)
        XCTAssertNil(Base64Image.decode(data: pngData))
    }

    // MARK: - Bounded remote image fetching and decoding

    private final class StubURLProtocol: URLProtocol {
        static var handler: ((URLRequest) throws -> (HTTPURLResponse, [Data]))?

        override static func canInit(with request: URLRequest) -> Bool { true }
        override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }

        override func startLoading() {
            guard let handler = Self.handler else {
                client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
                return
            }
            do {
                let (response, chunks) = try handler(request)
                client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
                for chunk in chunks {
                    client?.urlProtocol(self, didLoad: chunk)
                }
                client?.urlProtocolDidFinishLoading(self)
            } catch {
                client?.urlProtocol(self, didFailWithError: error)
            }
        }

        override func stopLoading() {}
    }

    private func stubSessionConfiguration() -> URLSessionConfiguration {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubURLProtocol.self]
        return config
    }

    func test_remoteImageFetcher_validPNGWithinBounds_decodesSuccessfully() async throws {
        let pngBase64 = "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII="
        let pngData = try XCTUnwrap(Data(base64Encoded: pngBase64))
        let url = try XCTUnwrap(URL(string: "https://example.test/valid.png"))

        StubURLProtocol.handler = { _ in
            let response = HTTPURLResponse(
                url: url,
                statusCode: 200,
                httpVersion: nil,
                headerFields: ["Content-Length": "\(pngData.count)"]
            )!
            return (response, [pngData])
        }

        let image = try await BoundedRemoteImageFetcher.load(
            url: url,
            sessionConfiguration: stubSessionConfiguration()
        )
        XCTAssertEqual(image.size, CGSize(width: 1, height: 1))
    }

    func test_remoteImageFetcher_rejectsNotFound() async throws {
        let url = try XCTUnwrap(URL(string: "https://example.test/missing.png"))
        StubURLProtocol.handler = { _ in
            let response = HTTPURLResponse(url: url, statusCode: 404, httpVersion: nil, headerFields: nil)!
            return (response, [])
        }

        do {
            _ = try await BoundedRemoteImageFetcher.load(url: url, sessionConfiguration: stubSessionConfiguration())
            XCTFail("Expected badStatusCode error")
        } catch let error as RemoteImageFetchError {
            XCTAssertEqual(error, .badStatusCode)
        }
    }

    func test_remoteImageFetcher_exceedingExpectedContentLength_rejectsWithPayloadTooLarge() async throws {
        let url = try XCTUnwrap(URL(string: "https://example.test/large-header.png"))
        StubURLProtocol.handler = { _ in
            let response = HTTPURLResponse(
                url: url,
                statusCode: 200,
                httpVersion: nil,
                headerFields: ["Content-Length": "1024"]
            )!
            // Keep the body <= maxBytes (512) so only the expectedContentLength check triggers.
            return (response, [Data(count: 64)])
        }

        do {
            _ = try await BoundedRemoteImageFetcher.load(
                url: url,
                maxBytes: 512,
                sessionConfiguration: stubSessionConfiguration()
            )
            XCTFail("Expected payloadTooLarge error")
        } catch let error as RemoteImageFetchError {
            XCTAssertEqual(error, .payloadTooLarge)
        }
    }

    func test_remoteImageFetcher_streamedChunksExceedingLimit_rejectsWithPayloadTooLarge() async throws {
        let url = try XCTUnwrap(URL(string: "https://example.test/chunked.png"))
        StubURLProtocol.handler = { _ in
            let response = HTTPURLResponse(
                url: url,
                statusCode: 200,
                httpVersion: nil,
                headerFields: nil
            )!
            return (response, [Data(count: 300), Data(count: 300)])
        }

        do {
            _ = try await BoundedRemoteImageFetcher.load(
                url: url,
                maxBytes: 512,
                sessionConfiguration: stubSessionConfiguration()
            )
            XCTFail("Expected payloadTooLarge error")
        } catch let error as RemoteImageFetchError {
            XCTAssertEqual(error, .payloadTooLarge)
        }
    }

    func test_remoteImageFetcher_exceedingPixelArea_rejectsWithInvalidOrOversizedImage() async throws {
        let pngData = try makeRemoteTestPNG(width: 2, height: 2)
        let url = try XCTUnwrap(URL(string: "https://example.test/image.png"))

        StubURLProtocol.handler = { _ in
            let response = HTTPURLResponse(
                url: url,
                statusCode: 200,
                httpVersion: nil,
                headerFields: ["Content-Length": "\(pngData.count)"]
            )!
            return (response, [pngData])
        }

        do {
            _ = try await BoundedRemoteImageFetcher.load(
                url: url,
                maxTotalPixels: 3,
                sessionConfiguration: stubSessionConfiguration()
            )
            XCTFail("Expected invalidOrOversizedImage error")
        } catch let error as RemoteImageFetchError {
            XCTAssertEqual(error, .invalidOrOversizedImage)
        }
    }

    func test_remoteImageFetcher_acceptsWideCreativeWithinPixelArea() async throws {
        // This creative exceeds the inline dimension and area limits, but fits the remote area limit.
        let pngData = try makeRemoteTestPNG(width: 4_097, height: 1_025)
        let url = try XCTUnwrap(URL(string: "https://example.test/wide.png"))
        StubURLProtocol.handler = { _ in
            let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (response, [pngData])
        }

        let image = try await BoundedRemoteImageFetcher.load(url: url, sessionConfiguration: stubSessionConfiguration())
        XCTAssertEqual(image.cgImage?.width, 4_097)
        XCTAssertEqual(image.cgImage?.height, 1_025)
    }

    private func makeRemoteTestPNG(width: Int, height: Int) throws -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let bounds = CGRect(x: 0, y: 0, width: width, height: height)
        return try XCTUnwrap(UIGraphicsImageRenderer(size: bounds.size, format: format).image { context in
            UIColor.white.setFill()
            context.fill(bounds)
        }.pngData())
    }

    func test_remoteImageFetcher_rejectsNonHTTPSOrMissingHost() async {
        let urls = [
            URL(string: "http://example.test/image.png"),
            URL(fileURLWithPath: "/example.png"),
            URL(string: "https:/image.png")
        ]
        for url in urls {
            do {
                _ = try await BoundedRemoteImageFetcher.load(url: url, sessionConfiguration: stubSessionConfiguration())
                XCTFail("Expected invalidURL error")
            } catch let error as RemoteImageFetchError {
                XCTAssertEqual(error, .invalidURL)
            } catch {
                XCTFail("Unexpected error: \(error)")
            }
        }
    }

    private final class RedirectURLProtocol: URLProtocol {
        override static func canInit(with request: URLRequest) -> Bool { true }
        override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }

        override func startLoading() {
            guard let url = request.url else {
                client?.urlProtocol(self, didFailWithError: URLError(.badURL))
                return
            }
            if url.scheme == "http" || url.path == "/excess/6" {
                XCTFail("The rejected redirect destination must not receive a request")
                client?.urlProtocol(self, didFailWithError: URLError(.badURL))
                return
            }
            let pngBase64 = "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII="
            if url.path == "/6", let png = Data(base64Encoded: pngBase64) {
                let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!
                client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
                client?.urlProtocol(self, didLoad: png)
                client?.urlProtocolDidFinishLoading(self)
                return
            }

            let hop = Int(url.lastPathComponent)
            let destination = hop.map { url.deletingLastPathComponent().appendingPathComponent(String($0 + 1)) }
                ?? URL(string: "http://example.test/6")!
            let redirectRequest = URLRequest(url: destination)
            let response = HTTPURLResponse(url: url, statusCode: 302, httpVersion: nil,
                                           headerFields: ["Location": destination.absoluteString])!
            client?.urlProtocol(self, wasRedirectedTo: redirectRequest, redirectResponse: response)
        }

        override func stopLoading() {}
    }

    func test_remoteImageFetcher_followsHTTPSRedirectsWithinLimit() async throws {
        let url = try XCTUnwrap(URL(string: "https://example.test/1"))
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [RedirectURLProtocol.self]
        let image = try await BoundedRemoteImageFetcher.load(url: url, sessionConfiguration: config)
        XCTAssertEqual(image.size, CGSize(width: 1, height: 1))
    }

    func test_remoteImageFetcher_rejectsRedirectDowngradesAndExcessHops() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [RedirectURLProtocol.self]
        for path in ["downgrade", "excess/0"] {
            let url = try XCTUnwrap(URL(string: "https://example.test/\(path)"))
            do {
                _ = try await BoundedRemoteImageFetcher.load(url: url, sessionConfiguration: config)
                XCTFail("Expected invalidRedirect for \(path)")
            } catch let error as RemoteImageFetchError {
                XCTAssertEqual(error, .invalidRedirect)
            }
        }
    }

    func test_remoteImageFetcher_alreadyCancelledTask_throwsCancellationErrorImmediately() async throws {
        let url = try XCTUnwrap(URL(string: "https://example.test/cancelled.png"))
        StubURLProtocol.handler = { _ in
            XCTFail("Already-cancelled task should not start network request")
            throw URLError(.cancelled)
        }

        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await BoundedRemoteImageFetcher.load(
                url: url,
                sessionConfiguration: stubSessionConfiguration()
            )
        }

        do {
            _ = try await task.value
            XCTFail("Expected CancellationError")
        } catch is CancellationError {
            // Expected
        }
    }

    private final class InFlightCancellationURLProtocol: URLProtocol {
        private static let lock = NSLock()
        private static var cancelledURLs: Set<URL> = []
        private static var onStart: ((URL) -> Void)?
        private static var onStop: ((URL) -> Void)?
        private static var releaseSignal: DispatchSemaphore?
        private static var responseData = Data()
        private var completed = false

        static func configure(
            responseData: Data,
            releaseSignal: DispatchSemaphore,
            onStart: @escaping (URL) -> Void,
            onStop: @escaping (URL) -> Void
        ) {
            lock.lock()
            defer { lock.unlock() }
            cancelledURLs = []
            self.responseData = responseData
            self.releaseSignal = releaseSignal
            self.onStart = onStart
            self.onStop = onStop
        }

        static func reset() {
            lock.lock()
            defer { lock.unlock() }
            cancelledURLs = []
            onStart = nil
            onStop = nil
            releaseSignal = nil
            responseData = Data()
        }

        static func wasCancelled(_ url: URL) -> Bool {
            lock.lock()
            defer { lock.unlock() }
            return cancelledURLs.contains(url)
        }

        override static func canInit(with request: URLRequest) -> Bool { true }
        override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }

        override func startLoading() {
            guard let url = request.url else {
                client?.urlProtocol(self, didFailWithError: URLError(.badURL))
                return
            }
            Self.lock.lock()
            let startCallback = Self.onStart
            let signal = Self.releaseSignal
            let data = Self.responseData
            Self.lock.unlock()

            startCallback?(url)

            if url.path == "/keep-me.png" {
                DispatchQueue.global().async {
                    _ = signal?.wait(timeout: .now() + 5)
                    Self.lock.lock()
                    let isCompleted = self.completed
                    self.completed = true
                    Self.lock.unlock()
                    guard !isCompleted else { return }
                    let response = HTTPURLResponse(
                        url: url,
                        statusCode: 200,
                        httpVersion: nil,
                        headerFields: ["Content-Length": "\(data.count)"]
                    )!
                    self.client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
                    self.client?.urlProtocol(self, didLoad: data)
                    self.client?.urlProtocolDidFinishLoading(self)
                }
            }
        }

        override func stopLoading() {
            guard let url = request.url else { return }
            Self.lock.lock()
            let wasCompleted = completed
            completed = true
            if !wasCompleted {
                Self.cancelledURLs.insert(url)
            }
            let stopCallback = Self.onStop
            Self.lock.unlock()
            if !wasCompleted {
                stopCallback?(url)
            }
        }
    }

    func test_remoteImageSession_inFlightCancellation_doesNotCancelOtherTransferOrRetainTransfer() async throws {
        let cancelURL = try XCTUnwrap(URL(string: "https://example.test/cancel-me.png"))
        let keepURL = try XCTUnwrap(URL(string: "https://example.test/keep-me.png"))
        let pngBase64 = "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII="
        let expectedData = try XCTUnwrap(Data(base64Encoded: pngBase64))

        let cancelStarted = expectation(description: "Cancelled transfer started")
        let keepStarted = expectation(description: "Concurrent transfer started")
        let cancelStopped = expectation(description: "Cancelled transfer stopped")
        let releaseKeep = DispatchSemaphore(value: 0)

        InFlightCancellationURLProtocol.configure(
            responseData: expectedData,
            releaseSignal: releaseKeep,
            onStart: { url in
                if url == cancelURL { cancelStarted.fulfill() }
                if url == keepURL { keepStarted.fulfill() }
            },
            onStop: { url in
                if url == cancelURL { cancelStopped.fulfill() }
            }
        )

        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [InFlightCancellationURLProtocol.self]
        let session = RemoteImageSession(configuration: config)
        defer {
            releaseKeep.signal()
            session.invalidate()
            InFlightCancellationURLProtocol.reset()
        }

        let cancelFinished = expectation(description: "Cancelled transfer finished")
        let cancelledTask = Task<Result<Data, Error>, Never> {
            defer { cancelFinished.fulfill() }
            do {
                return .success(try await session.fetch(url: cancelURL, maxBytes: 1_024))
            } catch {
                return .failure(error)
            }
        }
        let concurrentTask = Task {
            try await session.fetch(url: keepURL, maxBytes: 1_024)
        }

        await fulfillment(of: [cancelStarted, keepStarted], timeout: 5)
        XCTAssertEqual(session.activeTransferCount(), 2)

        cancelledTask.cancel()
        let cancelResult = await XCTWaiter.fulfillment(of: [cancelFinished], timeout: 5)
        guard cancelResult == .completed else {
            XCTFail("Expected cancelled transfer to finish within timeout")
            return
        }
        switch await cancelledTask.value {
        case .success:
            XCTFail("Expected CancellationError")
        case .failure(let error):
            XCTAssertTrue(error is CancellationError, "Expected CancellationError, got \(error)")
        }

        await fulfillment(of: [cancelStopped], timeout: 5)
        XCTAssertTrue(InFlightCancellationURLProtocol.wasCancelled(cancelURL))
        XCTAssertFalse(InFlightCancellationURLProtocol.wasCancelled(keepURL))
        XCTAssertEqual(session.activeTransferCount(), 1)

        releaseKeep.signal()
        let concurrentData = try await concurrentTask.value
        XCTAssertEqual(concurrentData, expectedData)
        XCTAssertEqual(session.activeTransferCount(), 0)
    }

    private final class GatedURLProtocol: URLProtocol {
        private static let lock = NSLock()
        private static var startHandler: ((URL, URLProtocol) -> Void)?
        private static var requestCounts: [URL: Int] = [:]
        private static var stoppedURLs: Set<URL> = []
        private var finished = false

        static func configure(onStart: @escaping (URL, URLProtocol) -> Void) {
            lock.lock()
            defer { lock.unlock() }
            startHandler = onStart
            requestCounts = [:]
            stoppedURLs = []
        }

        static func reset() {
            lock.lock()
            defer { lock.unlock() }
            startHandler = nil
            requestCounts = [:]
            stoppedURLs = []
        }

        static func requestCount(for url: URL) -> Int {
            lock.lock()
            defer { lock.unlock() }
            return requestCounts[url, default: 0]
        }

        static func wasStopped(_ url: URL) -> Bool {
            lock.lock()
            defer { lock.unlock() }
            return stoppedURLs.contains(url)
        }

        override static func canInit(with request: URLRequest) -> Bool { true }
        override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }

        override func startLoading() {
            guard let url = request.url else {
                client?.urlProtocol(self, didFailWithError: URLError(.badURL))
                return
            }
            Self.lock.lock()
            Self.requestCounts[url, default: 0] += 1
            let handler = Self.startHandler
            Self.lock.unlock()
            handler?(url, self)
        }

        func send(statusCode: Int = 200, headers: [String: String]? = nil, chunks: [Data], finish: Bool) {
            guard let url = request.url else { return }
            Self.lock.lock()
            let alreadyFinished = finished
            if finish { finished = true }
            Self.lock.unlock()
            guard !alreadyFinished else { return }

            if let response = HTTPURLResponse(url: url, statusCode: statusCode, httpVersion: nil, headerFields: headers) {
                client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            }
            for chunk in chunks {
                client?.urlProtocol(self, didLoad: chunk)
            }
            if finish {
                client?.urlProtocolDidFinishLoading(self)
            }
        }

        func sendChunk(_ chunk: Data, finish: Bool) {
            Self.lock.lock()
            let alreadyFinished = finished
            if finish { finished = true }
            Self.lock.unlock()
            guard !alreadyFinished else { return }
            client?.urlProtocol(self, didLoad: chunk)
            if finish {
                client?.urlProtocolDidFinishLoading(self)
            }
        }

        func complete() {
            Self.lock.lock()
            let alreadyFinished = finished
            finished = true
            Self.lock.unlock()
            guard !alreadyFinished else { return }
            client?.urlProtocolDidFinishLoading(self)
        }

        func fail(_ error: Error) {
            Self.lock.lock()
            let alreadyFinished = finished
            finished = true
            Self.lock.unlock()
            guard !alreadyFinished else { return }
            client?.urlProtocol(self, didFailWithError: error)
        }

        override func stopLoading() {
            guard let url = request.url else { return }
            Self.lock.lock()
            let wasFinished = finished
            finished = true
            if !wasFinished {
                Self.stoppedURLs.insert(url)
            }
            Self.lock.unlock()
        }
    }

    func test_remoteImageSession_capsConcurrentTransfersQueuesExcessAndRejectsQueueOverflow() async throws {
        let urlA = try XCTUnwrap(URL(string: "https://example.test/a.png"))
        let urlB = try XCTUnwrap(URL(string: "https://example.test/b.png"))
        let urlC = try XCTUnwrap(URL(string: "https://example.test/c.png"))
        let urlD = try XCTUnwrap(URL(string: "https://example.test/d.png"))
        let payload = Data([1, 2, 3, 4])

        let twoStarted = expectation(description: "Two concurrent transfers started")
        twoStarted.expectedFulfillmentCount = 2
        let releaseGate = DispatchSemaphore(value: 0)

        GatedURLProtocol.configure { url, proto in
            if url == urlA || url == urlB {
                twoStarted.fulfill()
            }
            DispatchQueue.global().async {
                guard let gated = proto as? GatedURLProtocol else { return }
                guard releaseGate.wait(timeout: .now() + 10) == .success else {
                    gated.fail(URLError(.timedOut))
                    return
                }
                gated.send(chunks: [payload], finish: true)
            }
        }

        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [GatedURLProtocol.self]
        let session = RemoteImageSession(
            configuration: config,
            maxConcurrentTransfers: 2,
            maxPendingTransfers: 1,
            maxAggregateBytes: 1_024
        )
        defer {
            for _ in 0..<4 { releaseGate.signal() }
            session.invalidate()
            GatedURLProtocol.reset()
        }

        let taskA = Task { try await session.fetch(url: urlA, maxBytes: 256) }
        let taskB = Task { try await session.fetch(url: urlB, maxBytes: 256) }
        await fulfillment(of: [twoStarted], timeout: 5)
        XCTAssertEqual(session.activeTransferCount(), 2)

        let taskC = Task { try await session.fetch(url: urlC, maxBytes: 256) }
        let pendingDeadline = Date().addingTimeInterval(5)
        while session.pendingTransferCount() < 1 && Date() < pendingDeadline {
            try await Task.sleep(nanoseconds: 1_000_000)
        }
        XCTAssertEqual(session.activeTransferCount(), 2)
        XCTAssertEqual(session.pendingTransferCount(), 1)

        do {
            _ = try await session.fetch(url: urlD, maxBytes: 256)
            XCTFail("Expected queueFull when pending transfer queue is full")
        } catch let error as RemoteImageFetchError {
            XCTAssertEqual(error, .queueFull)
        }

        for _ in 0..<3 { releaseGate.signal() }
        let results = try await [taskA.value, taskB.value, taskC.value]
        XCTAssertEqual(results, [payload, payload, payload])
        XCTAssertEqual(session.activeTransferCount(), 0)
        XCTAssertEqual(session.pendingTransferCount(), 0)
    }

    func test_remoteImageSession_deduplicatesConcurrentFetchesAndSurvivesPartialCancellation() async throws {
        let sharedURL = try XCTUnwrap(URL(string: "https://example.test/shared.png"))
        let payload = Data([9, 8, 7, 6])

        let started = expectation(description: "Single shared transfer started")
        let releaseGate = DispatchSemaphore(value: 0)

        GatedURLProtocol.configure { _, proto in
            started.fulfill()
            DispatchQueue.global().async {
                guard let gated = proto as? GatedURLProtocol else { return }
                guard releaseGate.wait(timeout: .now() + 10) == .success else {
                    gated.fail(URLError(.timedOut))
                    return
                }
                gated.send(chunks: [payload], finish: true)
            }
        }

        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [GatedURLProtocol.self]
        let session = RemoteImageSession(configuration: config, maxConcurrentTransfers: 2, maxAggregateBytes: 1_024)
        defer {
            releaseGate.signal()
            session.invalidate()
            GatedURLProtocol.reset()
        }

        let firstCancelled = expectation(description: "First waiter cancelled")
        let firstTask = Task<Result<Data, Error>, Never> {
            defer { firstCancelled.fulfill() }
            do {
                return .success(try await session.fetch(url: sharedURL, maxBytes: 256))
            } catch {
                return .failure(error)
            }
        }
        await fulfillment(of: [started], timeout: 5)

        let secondTask = Task { try await session.fetch(url: sharedURL, maxBytes: 256) }
        let attachDeadline = Date().addingTimeInterval(5)
        while session.totalWaiterCount() < 2 && Date() < attachDeadline {
            try await Task.sleep(nanoseconds: 1_000_000)
        }
        XCTAssertEqual(session.totalWaiterCount(), 2)
        XCTAssertEqual(GatedURLProtocol.requestCount(for: sharedURL), 1)

        firstTask.cancel()
        await fulfillment(of: [firstCancelled], timeout: 5)
        switch await firstTask.value {
        case .success:
            XCTFail("Expected CancellationError for cancelled waiter")
        case .failure(let error):
            XCTAssertTrue(error is CancellationError)
        }

        XCTAssertFalse(GatedURLProtocol.wasStopped(sharedURL))
        XCTAssertEqual(session.activeTransferCount(), 1)

        releaseGate.signal()
        let secondData = try await secondTask.value
        XCTAssertEqual(secondData, payload)
        XCTAssertEqual(GatedURLProtocol.requestCount(for: sharedURL), 1)
        XCTAssertEqual(session.activeTransferCount(), 0)
    }

    func test_remoteImageSession_exceedingAggregateInFlightByteBudget_rejectsOverflowAndReleasesBytes() async throws {
        let firstURL = try XCTUnwrap(URL(string: "https://example.test/first-chunk.png"))
        let secondURL = try XCTUnwrap(URL(string: "https://example.test/second-chunk.png"))
        let firstChunk = Data(repeating: 1, count: 1_000)
        let secondPrefix = Data(repeating: 2, count: 600)
        let secondOverflow = Data(repeating: 2, count: 600)

        let firstBuffered = expectation(description: "First transfer delivered initial chunk")
        let secondPrefixSent = expectation(description: "Second transfer delivered initial prefix")
        let releaseFirst = DispatchSemaphore(value: 0)
        let releaseSecondOverflow = DispatchSemaphore(value: 0)

        GatedURLProtocol.configure { url, proto in
            guard let gated = proto as? GatedURLProtocol else { return }
            if url == firstURL {
                gated.send(headers: ["Content-Type": "image/png"], chunks: [firstChunk], finish: false)
                firstBuffered.fulfill()
                DispatchQueue.global().async {
                    guard releaseFirst.wait(timeout: .now() + 10) == .success else {
                        gated.fail(URLError(.timedOut))
                        return
                    }
                    gated.complete()
                }
            } else if url == secondURL {
                gated.send(headers: ["Content-Type": "image/png"], chunks: [secondPrefix], finish: false)
                secondPrefixSent.fulfill()
                DispatchQueue.global().async {
                    guard releaseSecondOverflow.wait(timeout: .now() + 10) == .success else {
                        gated.fail(URLError(.timedOut))
                        return
                    }
                    gated.sendChunk(secondOverflow, finish: true)
                }
            }
        }

        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [GatedURLProtocol.self]
        let session = RemoteImageSession(
            configuration: config,
            maxConcurrentTransfers: 2,
            maxAggregateBytes: 2_000
        )
        defer {
            releaseFirst.signal()
            releaseSecondOverflow.signal()
            session.invalidate()
            GatedURLProtocol.reset()
        }

        let firstTask = Task { try await session.fetch(url: firstURL, maxBytes: 2_000) }
        await fulfillment(of: [firstBuffered], timeout: 5)
        let firstBytesDeadline = Date().addingTimeInterval(5)
        while session.activeByteCount() < firstChunk.count && Date() < firstBytesDeadline {
            try await Task.sleep(nanoseconds: 1_000_000)
        }
        XCTAssertEqual(session.activeByteCount(), 1_000)

        let secondTask = Task<Result<Data, Error>, Never> {
            do {
                return .success(try await session.fetch(url: secondURL, maxBytes: 2_000))
            } catch {
                return .failure(error)
            }
        }
        await fulfillment(of: [secondPrefixSent], timeout: 5)
        let combinedBytesDeadline = Date().addingTimeInterval(5)
        while session.activeByteCount() < 1_600 && Date() < combinedBytesDeadline {
            try await Task.sleep(nanoseconds: 1_000_000)
        }
        XCTAssertEqual(session.activeByteCount(), 1_600)

        releaseSecondOverflow.signal()
        switch await secondTask.value {
        case .success:
            XCTFail("Expected budgetExceeded when aggregate in-flight bytes exceed cap")
        case .failure(let error):
            XCTAssertEqual(error as? RemoteImageFetchError, .budgetExceeded)
        }
        XCTAssertEqual(session.activeByteCount(), 1_000)

        releaseFirst.signal()
        let firstData = try await firstTask.value
        XCTAssertEqual(firstData, firstChunk)
        XCTAssertEqual(session.activeByteCount(), 0)
        XCTAssertEqual(session.activeTransferCount(), 0)
    }

    func test_remoteImageFetcher_reusesContentHashedCacheAndSkipsNoStoreResponses() async throws {
        let pngV1 = try makeRemoteTestPNG(width: 8, height: 8)
        let pngV2 = try makeRemoteTestPNG(width: 12, height: 12)
        let urlOne = try XCTUnwrap(URL(string: "https://example.test/cache-one.png"))
        let urlTwo = try XCTUnwrap(URL(string: "https://example.test/cache-two.png"))
        let noStoreURL = try XCTUnwrap(URL(string: "https://example.test/no-store.png"))

        let versionLock = NSLock()
        var urlOneBody = pngV1

        GatedURLProtocol.configure { url, proto in
            let body: Data
            var headers: [String: String] = [:]
            if url == urlOne {
                versionLock.lock()
                body = urlOneBody
                versionLock.unlock()
            } else if url == urlTwo {
                body = pngV1
            } else {
                body = pngV2
                headers["Cache-Control"] = "no-store"
            }
            headers["Content-Length"] = "\(body.count)"
            (proto as? GatedURLProtocol)?.send(headers: headers, chunks: [body], finish: true)
        }

        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [GatedURLProtocol.self]
        let session = RemoteImageSession(configuration: config)
        let cache = RemoteImageCache(countLimit: 8, totalCostLimit: 64 * 1024)
        defer {
            session.invalidate()
            GatedURLProtocol.reset()
        }

        let firstImage = try await BoundedRemoteImageFetcher.load(url: urlOne, session: session, cache: cache)
        let sharedImage = try await BoundedRemoteImageFetcher.load(url: urlTwo, session: session, cache: cache)
        XCTAssertTrue(firstImage === sharedImage)
        XCTAssertEqual(
            cache.currentCost,
            RemoteImageCache.decodedByteCost(of: firstImage, encodedByteCount: pngV1.count)
        )

        versionLock.lock()
        urlOneBody = pngV2
        versionLock.unlock()
        let updatedImage = try await BoundedRemoteImageFetcher.load(url: urlOne, session: session, cache: cache)
        XCTAssertEqual(updatedImage.size, CGSize(width: 12, height: 12))
        XCTAssertFalse(updatedImage === firstImage)

        let noStoreWhileCached = try await BoundedRemoteImageFetcher.load(
            url: noStoreURL,
            session: session,
            cache: cache
        )
        XCTAssertEqual(noStoreWhileCached.size, CGSize(width: 12, height: 12))
        XCTAssertFalse(noStoreWhileCached === updatedImage)

        cache.removeAll()
        let noStoreImage = try await BoundedRemoteImageFetcher.load(url: noStoreURL, session: session, cache: cache)
        XCTAssertEqual(noStoreImage.size, CGSize(width: 12, height: 12))
        XCTAssertEqual(cache.currentCount, 0)
    }

    func test_remoteImageCache_evictsLeastRecentlyUsedEntriesByCountAndByteLimits() throws {
        let smallA = try XCTUnwrap(Base64Image.decode(data: try makeRemoteTestPNG(width: 8, height: 8)))
        let smallB = try XCTUnwrap(Base64Image.decode(data: try makeRemoteTestPNG(width: 8, height: 8)))
        let smallC = try XCTUnwrap(Base64Image.decode(data: try makeRemoteTestPNG(width: 8, height: 8)))
        let smallCost = RemoteImageCache.decodedByteCost(of: smallA)

        let countBounded = RemoteImageCache(countLimit: 2, totalCostLimit: smallCost * 10)
        countBounded.store(smallA, forContentKey: "a")
        countBounded.store(smallB, forContentKey: "b")
        XCTAssertTrue(countBounded.image(forContentKey: "a") === smallA)
        countBounded.store(smallC, forContentKey: "c")
        XCTAssertEqual(countBounded.currentCount, 2)
        XCTAssertNotNil(countBounded.image(forContentKey: "a"))
        XCTAssertNil(countBounded.image(forContentKey: "b"))
        XCTAssertNotNil(countBounded.image(forContentKey: "c"))

        let byteBounded = RemoteImageCache(countLimit: 10, totalCostLimit: smallCost * 2)
        byteBounded.store(smallA, forContentKey: "a")
        byteBounded.store(smallB, forContentKey: "b")
        XCTAssertTrue(byteBounded.image(forContentKey: "a") === smallA)
        byteBounded.store(smallC, forContentKey: "c")
        XCTAssertEqual(byteBounded.currentCount, 2)
        XCTAssertLessThanOrEqual(byteBounded.currentCost, smallCost * 2)
        XCTAssertNotNil(byteBounded.image(forContentKey: "a"))
        XCTAssertNil(byteBounded.image(forContentKey: "b"))
        XCTAssertNotNil(byteBounded.image(forContentKey: "c"))

        let encodedBytes = 4_096
        let expectedEncodedCost = smallCost + encodedBytes
        let encodedBounded = RemoteImageCache(countLimit: 10, totalCostLimit: expectedEncodedCost)
        encodedBounded.store(smallA, forContentKey: "a", encodedByteCount: encodedBytes)
        XCTAssertEqual(encodedBounded.currentCost, expectedEncodedCost)
        encodedBounded.store(smallB, forContentKey: "b", encodedByteCount: encodedBytes)
        XCTAssertEqual(encodedBounded.currentCount, 1)
        XCTAssertNil(encodedBounded.image(forContentKey: "a"))
        XCTAssertNotNil(encodedBounded.image(forContentKey: "b"))
    }

    func test_remoteImageSession_stalledTransferTimesOutAndUnblocksQueuedOrigin() async throws {
        let stalledA = try XCTUnwrap(URL(string: "https://stalled.example.test/a.png"))
        let stalledB = try XCTUnwrap(URL(string: "https://stalled.example.test/b.png"))
        let fastURL = try XCTUnwrap(URL(string: "https://fast.example.test/c.png"))
        let fastPayload = Data([4, 3, 2, 1])

        let twoStalledStarted = expectation(description: "Two stalled transfers occupied both slots")
        twoStalledStarted.expectedFulfillmentCount = 2

        GatedURLProtocol.configure { url, proto in
            guard let gated = proto as? GatedURLProtocol else { return }
            if url == stalledA || url == stalledB {
                twoStalledStarted.fulfill()
            } else if url == fastURL {
                gated.send(chunks: [fastPayload], finish: true)
            }
        }

        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [GatedURLProtocol.self]
        let session = RemoteImageSession(
            configuration: config,
            maxConcurrentTransfers: 2,
            maxPendingTransfers: 4,
            maxAggregateBytes: 1_024,
            stallTimeout: 0.5
        )
        defer {
            session.invalidate()
            GatedURLProtocol.reset()
        }

        let taskA = Task<Result<Data, Error>, Never> {
            do {
                return .success(try await session.fetch(url: stalledA, maxBytes: 256))
            } catch {
                return .failure(error)
            }
        }
        let taskB = Task<Result<Data, Error>, Never> {
            do {
                return .success(try await session.fetch(url: stalledB, maxBytes: 256))
            } catch {
                return .failure(error)
            }
        }
        await fulfillment(of: [twoStalledStarted], timeout: 5)

        let fastTask = Task { try await session.fetch(url: fastURL, maxBytes: 256) }
        let queuedDeadline = Date().addingTimeInterval(2)
        while session.pendingTransferCount() < 1 && Date() < queuedDeadline {
            try await Task.sleep(nanoseconds: 1_000_000)
        }
        XCTAssertEqual(session.pendingTransferCount(), 1)

        let fastData = try await fastTask.value
        XCTAssertEqual(fastData, fastPayload)

        for result in await [taskA.value, taskB.value] {
            switch result {
            case .success:
                XCTFail("Expected stalled transfer to time out")
            case .failure(let error):
                XCTAssertEqual((error as? URLError)?.code, .timedOut)
            }
        }
        XCTAssertEqual(session.activeTransferCount(), 0)
        XCTAssertEqual(session.pendingTransferCount(), 0)
    }

    func test_remoteImageSession_slowDripTransferTimesOutAndUnblocksQueuedOrigin() async throws {
        XCTAssertGreaterThan(
            RemoteImageLimits.transferTotalTimeoutSeconds,
            RemoteImageLimits.transferStallTimeoutSeconds
        )

        let slowA = try XCTUnwrap(URL(string: "https://slowdrip.example.test/a.png"))
        let slowB = try XCTUnwrap(URL(string: "https://slowdrip.example.test/b.png"))
        let fastURL = try XCTUnwrap(URL(string: "https://fast.example.test/c.png"))
        let fastPayload = Data([9, 8, 7, 6])

        let twoSlowStarted = expectation(description: "Two slow-drip transfers occupied both slots")
        twoSlowStarted.expectedFulfillmentCount = 2

        final class DripState: @unchecked Sendable {
            private let lock = NSLock()
            private var isCancelled = false
            private var timers: [DispatchSourceTimer] = []
            private var counts: [URL: Int] = [:]

            func addTimer(_ timer: DispatchSourceTimer) {
                lock.lock()
                let cancelled = isCancelled
                if !cancelled {
                    timers.append(timer)
                }
                lock.unlock()
                if cancelled {
                    timer.cancel()
                }
            }

            func recordChunk(for url: URL) {
                lock.lock()
                counts[url, default: 0] += 1
                lock.unlock()
            }

            func chunkCount(for url: URL) -> Int {
                lock.lock()
                defer { lock.unlock() }
                return counts[url, default: 0]
            }

            func cancelAll() {
                lock.lock()
                isCancelled = true
                let activeTimers = timers
                timers.removeAll()
                lock.unlock()
                for timer in activeTimers {
                    timer.cancel()
                }
            }
        }

        let dripState = DripState()

        let initialChunk = Data(repeating: 0x01, count: 1_024)
        let dripChunk = Data(repeating: 0x02, count: 1_024)

        GatedURLProtocol.configure { url, proto in
            guard let gated = proto as? GatedURLProtocol else { return }
            if url == slowA || url == slowB {
                gated.send(headers: ["Content-Type": "image/png"], chunks: [initialChunk], finish: false)
                let timer = DispatchSource.makeTimerSource(queue: DispatchQueue.global())
                timer.schedule(deadline: .now() + 0.08, repeating: 0.08)
                timer.setEventHandler { [weak gated] in
                    guard let gated, !GatedURLProtocol.wasStopped(url) else {
                        timer.cancel()
                        return
                    }
                    dripState.recordChunk(for: url)
                    gated.sendChunk(dripChunk, finish: false)
                }
                dripState.addTimer(timer)
                timer.resume()
                twoSlowStarted.fulfill()
            } else if url == fastURL {
                gated.send(headers: ["Content-Type": "image/png"], chunks: [fastPayload], finish: true)
            }
        }

        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [GatedURLProtocol.self]
        let session = RemoteImageSession(
            configuration: config,
            maxConcurrentTransfers: 2,
            maxPendingTransfers: 4,
            maxAggregateBytes: 131_072,
            stallTimeout: 0.3,
            totalTimeout: 0.75
        )
        defer {
            dripState.cancelAll()
            session.invalidate()
            GatedURLProtocol.reset()
        }

        let startUptime = DispatchTime.now().uptimeNanoseconds
        let taskA = Task<Result<Data, Error>, Never> {
            do {
                return .success(try await session.fetch(url: slowA, maxBytes: 65_536))
            } catch {
                return .failure(error)
            }
        }
        let taskB = Task<Result<Data, Error>, Never> {
            do {
                return .success(try await session.fetch(url: slowB, maxBytes: 65_536))
            } catch {
                return .failure(error)
            }
        }
        await fulfillment(of: [twoSlowStarted], timeout: 5)

        let fastTask = Task { try await session.fetch(url: fastURL, maxBytes: 65_536) }
        let queuedDeadline = Date().addingTimeInterval(2)
        while session.pendingTransferCount() < 1 && Date() < queuedDeadline {
            try await Task.sleep(nanoseconds: 1_000_000)
        }
        XCTAssertEqual(session.pendingTransferCount(), 1)

        let fastData = try await fastTask.value
        XCTAssertEqual(fastData, fastPayload)

        for result in await [taskA.value, taskB.value] {
            switch result {
            case .success:
                XCTFail("Expected slow-drip transfer to time out")
            case .failure(let error):
                XCTAssertEqual((error as? URLError)?.code, .timedOut)
            }
        }

        let elapsedNanoseconds = DispatchTime.now().uptimeNanoseconds - startUptime
        XCTAssertGreaterThanOrEqual(
            elapsedNanoseconds,
            500_000_000,
            "Expected slow-drip transfers to outlast stallTimeout before hitting totalTimeout"
        )
        XCTAssertLessThan(
            elapsedNanoseconds,
            4_000_000_000,
            "Expected slow-drip transfers to end near totalTimeout"
        )

        XCTAssertGreaterThanOrEqual(
            dripState.chunkCount(for: slowA),
            2,
            "Expected slow-drip chunks to keep resetting stall timer on slowA"
        )
        XCTAssertGreaterThanOrEqual(
            dripState.chunkCount(for: slowB),
            2,
            "Expected slow-drip chunks to keep resetting stall timer on slowB"
        )
        XCTAssertEqual(session.activeTransferCount(), 0)
        XCTAssertEqual(session.pendingTransferCount(), 0)
        XCTAssertEqual(session.activeByteCount(), 0)
    }

    func test_remoteImageSession_totalTimeoutFiresWithStallTimerDisabled() async throws {
        let slowURL = try XCTUnwrap(URL(string: "https://totalonly.example.test/a.png"))
        let started = expectation(description: "Transfer started")
        let initialChunk = Data(repeating: 0x01, count: 1_024)

        GatedURLProtocol.configure { url, proto in
            guard url == slowURL, let gated = proto as? GatedURLProtocol else { return }
            gated.send(headers: ["Content-Type": "image/png"], chunks: [initialChunk], finish: false)
            started.fulfill()
        }

        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [GatedURLProtocol.self]
        let session = RemoteImageSession(
            configuration: config,
            maxConcurrentTransfers: 1,
            maxPendingTransfers: 0,
            maxAggregateBytes: 65_536,
            stallTimeout: 0,
            totalTimeout: 0.3
        )
        defer {
            session.invalidate()
            GatedURLProtocol.reset()
        }

        let finished = expectation(description: "Total timeout ended transfer")
        let startUptime = DispatchTime.now().uptimeNanoseconds
        let task = Task<Result<Data, Error>, Never> {
            defer { finished.fulfill() }
            do {
                return .success(try await session.fetch(url: slowURL, maxBytes: 65_536))
            } catch {
                return .failure(error)
            }
        }

        await fulfillment(of: [started], timeout: 5)
        await fulfillment(of: [finished], timeout: 3)

        switch await task.value {
        case .success:
            XCTFail("Expected transfer to fail with total timeout")
        case .failure(let error):
            XCTAssertEqual((error as? URLError)?.code, .timedOut)
        }

        let elapsedNanoseconds = DispatchTime.now().uptimeNanoseconds - startUptime
        XCTAssertGreaterThanOrEqual(elapsedNanoseconds, 200_000_000)
        XCTAssertLessThan(elapsedNanoseconds, 3_000_000_000)
        XCTAssertEqual(session.activeTransferCount(), 0)
        XCTAssertEqual(session.pendingTransferCount(), 0)
        XCTAssertEqual(session.activeByteCount(), 0)
    }

    @MainActor
    func test_boundedRemoteAsyncImage_recoversAfterQueueSaturationWithoutMarkingInvalid() async throws {
        let png = try makeRemoteTestPNG(width: 8, height: 8)
        let urlA = try XCTUnwrap(URL(string: "https://example.test/sat-a.png"))
        let urlB = try XCTUnwrap(URL(string: "https://example.test/sat-b.png"))
        let urlC = try XCTUnwrap(URL(string: "https://example.test/sat-c.png"))

        let firstStarted = expectation(description: "First transfer started")
        let releaseGate = DispatchSemaphore(value: 0)

        GatedURLProtocol.configure { url, proto in
            guard let gated = proto as? GatedURLProtocol else { return }
            if url == urlA {
                firstStarted.fulfill()
            }
            DispatchQueue.global().async {
                guard releaseGate.wait(timeout: .now() + 10) == .success else {
                    gated.fail(URLError(.timedOut))
                    return
                }
                gated.send(headers: ["Content-Length": "\(png.count)"], chunks: [png], finish: true)
            }
        }

        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [GatedURLProtocol.self]
        let session = RemoteImageSession(
            configuration: config,
            maxConcurrentTransfers: 1,
            maxPendingTransfers: 1,
            maxAggregateBytes: 64 * 1024
        )
        let cache = RemoteImageCache(countLimit: 0, totalCostLimit: 0)
        defer {
            for _ in 0..<4 { releaseGate.signal() }
            session.invalidate()
            GatedURLProtocol.reset()
        }

        let activeTask = Task { try await session.fetch(url: urlA, maxBytes: 64 * 1024) }
        await fulfillment(of: [firstStarted], timeout: 5)
        let queuedTask = Task { try await session.fetch(url: urlB, maxBytes: 64 * 1024) }
        let queueDeadline = Date().addingTimeInterval(5)
        while session.pendingTransferCount() < 1 && Date() < queueDeadline {
            try await Task.sleep(nanoseconds: 1_000_000)
        }
        XCTAssertEqual(session.activeTransferCount(), 1)
        XCTAssertEqual(session.pendingTransferCount(), 1)

        var invalidCount = 0
        var imagePresent = false
        let view = BoundedRemoteAsyncImage(
            urlString: urlC.absoluteString,
            scale: nil,
            session: session,
            cache: cache,
            retryDelayNanoseconds: 10_000_000,
            onImagePresenceChange: { imagePresent = $0 },
            onInvalid: { invalidCount += 1 }
        )
        let host = UIHostingController(rootView: view)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 100, height: 100))
        window.rootViewController = host
        window.isHidden = false
        defer {
            window.isHidden = true
            window.rootViewController = nil
        }
        host.view.layoutIfNeeded()

        let rejectionDeadline = Date().addingTimeInterval(5)
        while session.queueFullRejectionCount() < 1 && Date() < rejectionDeadline {
            host.view.layoutIfNeeded()
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertGreaterThanOrEqual(session.queueFullRejectionCount(), 1)
        XCTAssertEqual(invalidCount, 0)
        XCTAssertFalse(imagePresent)

        for _ in 0..<3 { releaseGate.signal() }
        _ = try await [activeTask.value, queuedTask.value]

        let loadDeadline = Date().addingTimeInterval(5)
        while !imagePresent && Date() < loadDeadline {
            host.view.layoutIfNeeded()
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertTrue(imagePresent)
        XCTAssertEqual(invalidCount, 0)
    }

    @MainActor
    func test_boundedRemoteAsyncImage_clearsLoadedStateOnDisappearAndResumesOnReappear() async throws {
        let png = try makeRemoteTestPNG(width: 8, height: 8)
        let url = try XCTUnwrap(URL(string: "https://example.test/disappear-reappear.png"))

        GatedURLProtocol.configure { _, proto in
            (proto as? GatedURLProtocol)?.send(
                headers: ["Content-Length": "\(png.count)"],
                chunks: [png],
                finish: true
            )
        }

        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [GatedURLProtocol.self]
        let session = RemoteImageSession(configuration: config)
        let cache = RemoteImageCache(countLimit: 0, totalCostLimit: 0)
        defer {
            session.invalidate()
            GatedURLProtocol.reset()
        }

        var presenceHistory: [Bool] = []
        var imagePresent = false
        var invalidCount = 0
        let view = BoundedRemoteAsyncImage(
            urlString: url.absoluteString,
            scale: nil,
            session: session,
            cache: cache,
            onImagePresenceChange: { present in
                imagePresent = present
                presenceHistory.append(present)
            },
            onInvalid: { invalidCount += 1 }
        )

        let parent = UIViewController()
        let host = UIHostingController(rootView: view)
        host.view.frame = CGRect(x: 0, y: 0, width: 100, height: 100)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 100, height: 100))
        window.rootViewController = parent
        window.isHidden = false
        defer {
            window.isHidden = true
            window.rootViewController = nil
        }

        parent.addChild(host)
        parent.view.addSubview(host.view)
        host.didMove(toParent: parent)
        parent.view.layoutIfNeeded()

        let firstLoadDeadline = Date().addingTimeInterval(5)
        while !imagePresent && Date() < firstLoadDeadline {
            host.view.layoutIfNeeded()
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertTrue(imagePresent)
        XCTAssertEqual(GatedURLProtocol.requestCount(for: url), 1)

        host.willMove(toParent: nil)
        host.view.removeFromSuperview()
        host.removeFromParent()

        let disappearDeadline = Date().addingTimeInterval(5)
        while imagePresent && Date() < disappearDeadline {
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertFalse(imagePresent)

        parent.addChild(host)
        parent.view.addSubview(host.view)
        host.didMove(toParent: parent)
        parent.view.layoutIfNeeded()

        let reloadDeadline = Date().addingTimeInterval(5)
        while (!imagePresent || GatedURLProtocol.requestCount(for: url) < 2) && Date() < reloadDeadline {
            host.view.layoutIfNeeded()
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertTrue(imagePresent)
        XCTAssertGreaterThanOrEqual(GatedURLProtocol.requestCount(for: url), 2)
        XCTAssertEqual(invalidCount, 0)
        XCTAssertTrue(presenceHistory.contains(true))
    }

    // MARK: - Pre-decoding and caching

    func test_repeatedBodyEvaluation_reusesPreDecodedBase64ImageWithoutReparsing() throws {
        Base64Image.clearDecodeCache()
        let oneByOnePNG = "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII="
        let view = sut(oneByOnePNG)

        let firstRenderedImage = try view.inspect().find(Base64Image.self).actualView().base64Image
        let secondRenderedImage = try view.inspect().find(Base64Image.self).actualView().base64Image
        let propertyImage = try XCTUnwrap(view.decodedBase64Image)

        XCTAssertTrue(firstRenderedImage === secondRenderedImage)
        XCTAssertTrue(firstRenderedImage === propertyImage)
    }

    func test_newAsyncImageViewWithSameBase64Payload_reusesCachedImage() throws {
        Base64Image.clearDecodeCache()
        let oneByOnePNG = "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII="
        let firstView = sut(oneByOnePNG)
        let secondView = sut(oneByOnePNG)

        let firstImage = try firstView.inspect().find(Base64Image.self).actualView().base64Image
        let secondImage = try secondView.inspect().find(Base64Image.self).actualView().base64Image

        XCTAssertTrue(firstImage === secondImage)
    }

    func test_distinctLightAndDarkBase64Payloads_decodeIndependently() throws {
        Base64Image.clearDecodeCache()
        // Minimal 2x2 white and 3x3 black PNGs without an embedded ICC profile so they stay under
        // the synchronous decode byte threshold.
        let lightPNG = "iVBORw0KGgoAAAANSUhEUgAAAAIAAAACCAAAAABX3VL4AAAADklEQVR42mP4/5/h/38AC/oD/f1NxGYAAAAASUVORK5CYII="
        let darkPNG = "iVBORw0KGgoAAAANSUhEUgAAAAMAAAADCAAAAABzQ+pjAAAAC0lEQVR42mNgQAAAAAwAAe/oMyUAAAAASUVORK5CYII="

        let view = AsyncImageView(
            imageUrl: ThemeUrl(light: "data:image/png;base64,\(lightPNG)",
                               dark: "data:image/png;base64,\(darkPNG)"),
            scale: nil,
            alt: nil,
            imageLoader: nil,
            isImageValid: .constant(true)
        )

        XCTAssertNil(Base64Image.cachedDecodeResult(base64Payload: lightPNG[...]))
        XCTAssertNil(Base64Image.cachedDecodeResult(base64Payload: darkPNG[...]))

        let rendered = try view.inspect().find(Base64Image.self).actualView().base64Image
        XCTAssertEqual(rendered.size, CGSize(width: 2, height: 2))
        XCTAssertNotNil(Base64Image.cachedDecodeResult(base64Payload: lightPNG[...]))
        XCTAssertNil(Base64Image.cachedDecodeResult(base64Payload: darkPNG[...]))

        let darkRendered = try view.environment(\.colorScheme, .dark)
            .inspect()
            .find(Base64Image.self)
            .actualView()
            .base64Image
        XCTAssertEqual(darkRendered.size, CGSize(width: 3, height: 3))
        XCTAssertNotNil(Base64Image.cachedDecodeResult(base64Payload: darkPNG[...]))
    }

    func test_largeBase64PayloadOrPixelArea_defersSyncDecodeWithoutPopulatingCache() throws {
        Base64Image.clearDecodeCache()
        // Exceeds maxSyncDecodeTotalPixels (64x64 = 4,096) even though compressed PNG is small.
        let largePixelPNG = try makeRemoteTestPNG(width: 100, height: 100).base64EncodedString()
        if case .needsAsyncDecode = Base64Image.syncDecodeResultIfSmall(base64Payload: largePixelPNG[...]) {
            // Expected: large pixel area defers off the main thread.
        } else {
            XCTFail("Expected large pixel-area PNG to defer off main thread")
        }
        XCTAssertNil(Base64Image.cachedDecodeResult(base64Payload: largePixelPNG[...]))

        // Exceeds maxSyncDecodePayloadBytes (4,096) in encoded size.
        let oversizedForSync = String(repeating: "A", count: Base64Image.maxSyncDecodePayloadBytes + 4)
        if case .needsAsyncDecode = Base64Image.syncDecodeResultIfSmall(base64Payload: oversizedForSync[...]) {
            // Expected: large base64 payload defers off the main thread.
        } else {
            XCTFail("Expected large base64 payload to defer off main thread")
        }
        XCTAssertNil(Base64Image.cachedDecodeResult(base64Payload: oversizedForSync[...]))
    }

    private final class TickHarness: ObservableObject {
        @Published var tick = 0
    }

    private struct TickHostView: View {
        @ObservedObject var harness: TickHarness
        let imageURL: String
        let onSizeChange: (CGSize) -> Void

        var body: some View {
            // Pass tick into alt so SwiftUI re-evaluates AsyncImageView.body on every tick.
            AsyncImageView(
                imageUrl: ThemeUrl(light: imageURL, dark: imageURL),
                scale: nil,
                alt: "tick-\(harness.tick)",
                imageLoader: nil,
                isImageValid: .constant(true)
            )
            .background(
                GeometryReader { proxy in
                    Color.clear
                        .onAppear { onSizeChange(proxy.size) }
                        .onChange(of: proxy.size) { onSizeChange($0) }
                }
            )
        }
    }

    private final class ThreadObservationBox: @unchecked Sendable {
        private let lock = NSLock()
        private var values: [Bool] = []

        func record(_ isMainThread: Bool) {
            lock.lock()
            values.append(isMainThread)
            lock.unlock()
        }

        var snapshot: [Bool] {
            lock.lock()
            defer { lock.unlock() }
            return values
        }
    }

    @MainActor
    func test_largeUncachedBase64Image_decodesOffMainThreadAndRetainsStateAcrossCacheThrash() async throws {
        Base64Image.clearDecodeCache()
        Base64Image.clearResidentDecodedImages()
        let threadObservations = ThreadObservationBox()
        Base64Image.setDecodeThreadObserver { isMain in
            threadObservations.record(isMain)
        }
        defer {
            Base64Image.setDecodeThreadObserver(nil)
            Base64Image.clearResidentDecodedImages()
        }

        let pngBase64 = try makeRemoteTestPNG(width: 100, height: 100).base64EncodedString()
        let dataURI = "data:image/png;base64,\(pngBase64)"

        // Synchronous body evaluation on a cache miss must not decode large images on the main thread.
        let unhosted = sut(dataURI)
        XCTAssertThrowsError(try unhosted.inspect().find(Base64Image.self))
        XCTAssertNil(Base64Image.cachedDecodeResult(base64Payload: pngBase64[...]))
        XCTAssertTrue(threadObservations.snapshot.isEmpty)

        let harness = TickHarness()
        var latestSize = CGSize.zero
        let host = UIHostingController(
            rootView: TickHostView(harness: harness, imageURL: dataURI) { latestSize = $0 }
        )
        host.view.frame = CGRect(x: 0, y: 0, width: 120, height: 120)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 120, height: 120))
        window.rootViewController = host
        window.isHidden = false
        defer {
            window.isHidden = true
            window.rootViewController = nil
        }
        host.view.layoutIfNeeded()

        let decodeDeadline = Date().addingTimeInterval(5)
        while (latestSize.width < 50 || Base64Image.cachedDecodeResult(base64Payload: pngBase64[...]) == nil)
            && Date() < decodeDeadline {
            host.view.layoutIfNeeded()
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertGreaterThanOrEqual(latestSize.width, 50)
        XCTAssertNotNil(Base64Image.cachedDecodeResult(base64Payload: pngBase64[...]))
        XCTAssertEqual(threadObservations.snapshot, [false])

        // Evict the shared cache and force multiple parent body re-evaluations (as in a fade carousel).
        Base64Image.clearDecodeCache()
        XCTAssertNil(Base64Image.cachedDecodeResult(base64Payload: pngBase64[...]))

        for step in 1...3 {
            harness.tick = step
            host.view.layoutIfNeeded()
            try await Task.sleep(nanoseconds: 20_000_000)
        }

        // Retained @State keeps the image rendered without re-decoding into the evicted cache.
        XCTAssertGreaterThanOrEqual(latestSize.width, 50)
        XCTAssertNil(Base64Image.cachedDecodeResult(base64Payload: pngBase64[...]))
        XCTAssertEqual(threadObservations.snapshot, [false])
    }

    private func makeLargeBase64PNGPayload(width: Int, height: Int) throws -> String {
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        var state: UInt32 = 0x1234_5678
        for idx in stride(from: 0, to: bytes.count, by: 4) {
            state = state &* 1_664_525 &+ 1_013_904_223
            bytes[idx] = UInt8((state >> 24) & 0xff)
            bytes[idx + 1] = UInt8((state >> 16) & 0xff)
            bytes[idx + 2] = UInt8((state >> 8) & 0xff)
            bytes[idx + 3] = 255
        }
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue
        let cgImage: CGImage = try bytes.withUnsafeMutableBytes { rawBuffer in
            let context = try XCTUnwrap(
                CGContext(
                    data: rawBuffer.baseAddress,
                    width: width,
                    height: height,
                    bitsPerComponent: 8,
                    bytesPerRow: width * 4,
                    space: colorSpace,
                    bitmapInfo: bitmapInfo
                )
            )
            return try XCTUnwrap(context.makeImage())
        }
        return try XCTUnwrap(UIImage(cgImage: cgImage).pngData()).base64EncodedString()
    }

    @MainActor
    func test_largeCachedBase64Payload_rendersSynchronouslyOnFirstFrame() async throws {
        Base64Image.clearDecodeCache()
        let largePayload = try makeLargeBase64PNGPayload(width: 64, height: 64)
        XCTAssertGreaterThan(largePayload.utf8.count, Base64Image.maxSyncDecodePayloadBytes)
        let dataURI = "data:image/png;base64,\(largePayload)"

        guard case .needsAsyncDecode = Base64Image.syncDecodeResultIfSmall(base64Payload: largePayload[...]) else {
            XCTFail("Expected uncached large base64 payload to defer off main thread")
            return
        }
        XCTAssertThrowsError(try sut(dataURI).inspect().find(Base64Image.self))

        let asyncResult = await Base64Image.decodeResultAsync(base64String: largePayload)
        guard case .decoded(let decodedImage) = asyncResult else {
            XCTFail("Expected async decode to succeed for large PNG payload")
            return
        }
        XCTAssertEqual(decodedImage.size, CGSize(width: 64, height: 64))

        guard case .resolved(.decoded(let syncImage)) = Base64Image.syncDecodeResultIfSmall(
            base64Payload: largePayload[...]
        ) else {
            XCTFail("Expected cached large base64 payload to resolve synchronously")
            return
        }
        XCTAssertEqual(syncImage.size, CGSize(width: 64, height: 64))

        let remountedImage = try sut(dataURI).inspect().find(Base64Image.self).actualView().base64Image
        XCTAssertEqual(remountedImage.size, CGSize(width: 64, height: 64))
    }

    func test_residentDecodedBitmapBudget_boundsTotalRetainedBytes() throws {
        Base64Image.clearDecodeCache()
        Base64Image.clearResidentDecodedImages()
        let firstPayload = try makeRemoteTestPNG(width: 100, height: 100).base64EncodedString()
        let firstResult = Base64Image.decodeResult(base64String: firstPayload)
        let perImageBytes = Base64Image.bitmapByteCost(of: firstResult)
        XCTAssertGreaterThan(perImageBytes, 0)

        let byteLimit = perImageBytes * 2
        Base64Image.setResidentDecodedByteLimitForTesting(byteLimit)
        defer {
            Base64Image.clearResidentDecodedImages()
            Base64Image.setResidentDecodedByteLimitForTesting(Base64Image.maxResidentDecodedBytes)
        }

        var handles: [Base64Image.RetainedDecodeHandle] = []
        for step in 0..<8 {
            let payload = try makeRemoteTestPNG(width: 100, height: 100).base64EncodedString()
            let decoded = Base64Image.decodeResult(base64String: payload)
            handles.append(Base64Image.retainDecodedResult(decoded))
            XCTAssertLessThanOrEqual(
                Base64Image.residentDecodedBytes,
                byteLimit,
                "Resident decoded bytes exceeded limit at step \(step)"
            )
        }

        XCTAssertNil(handles[0].result)
        XCTAssertNil(handles[5].result)
        XCTAssertNotNil(handles[6].result)
        XCTAssertNotNil(handles[7].result)

        for handle in handles {
            handle.release()
        }
        XCTAssertEqual(Base64Image.residentDecodedBytes, 0)
    }

    func test_cancelledPendingAsyncDecode_removedImmediatelyBehindOccupiedWorkers() async throws {
        Base64Image.clearDecodeCache()
        let payload1 = try makeLargeBase64PNGPayload(width: 64, height: 64)
        let payload2 = try makeLargeBase64PNGPayload(width: 65, height: 64)
        let payload3 = try makeLargeBase64PNGPayload(width: 66, height: 64)

        let entered = DispatchSemaphore(value: 0)
        let releaseWorkers = DispatchSemaphore(value: 0)
        Base64Image.setDecodeThreadObserver { _ in
            entered.signal()
            releaseWorkers.wait()
        }
        defer {
            releaseWorkers.signal()
            releaseWorkers.signal()
            releaseWorkers.signal()
            Base64Image.setDecodeThreadObserver(nil)
        }

        let worker1 = Task { await Base64Image.decodeResultAsync(base64String: payload1) }
        let worker2 = Task { await Base64Image.decodeResultAsync(base64String: payload2) }

        XCTAssertEqual(entered.wait(timeout: .now() + 5), .success)
        XCTAssertEqual(entered.wait(timeout: .now() + 5), .success)

        let pendingTask = Task { await Base64Image.decodeResultAsync(base64String: payload3) }
        let queueDeadline = Date().addingTimeInterval(5)
        while Base64Image.pendingAsyncDecodeCount < 1 && Date() < queueDeadline {
            try await Task.sleep(nanoseconds: 5_000_000)
        }
        XCTAssertEqual(Base64Image.pendingAsyncDecodeCount, 1)

        pendingTask.cancel()
        let cancelCompleted = DispatchSemaphore(value: 0)
        let awaiter = Task<Base64Image.DecodeResult, Never> {
            let result = await pendingTask.value
            cancelCompleted.signal()
            return result
        }
        let waitResult = cancelCompleted.wait(timeout: .now() + 2)
        if waitResult != .success {
            releaseWorkers.signal()
            releaseWorkers.signal()
            _ = await awaiter.value
            XCTFail("Cancelled pending async decode did not resume immediately while workers were blocked")
            return
        }
        let cancelledResult = await awaiter.value
        if case .rejected = cancelledResult {
            // Expected: cancelled pending work resumes immediately with .rejected while workers remain blocked.
        } else {
            XCTFail("Expected cancelled pending async decode to return .rejected")
        }
        XCTAssertEqual(Base64Image.pendingAsyncDecodeCount, 0)

        releaseWorkers.signal()
        releaseWorkers.signal()
        let result1 = await worker1.value
        let result2 = await worker2.value
        if case .decoded = result1, case .decoded = result2 {
            // Expected: active workers complete cleanly after being released.
        } else {
            XCTFail("Expected active workers to complete with decoded images")
        }
    }

    func test_residentDecodedBitmapBudget_neverEvictsNonEvictableHandles() throws {
        Base64Image.clearDecodeCache()
        Base64Image.clearResidentDecodedImages()
        let payload = try makeRemoteTestPNG(width: 100, height: 100).base64EncodedString()
        let decoded = Base64Image.decodeResult(base64String: payload)
        let perImageBytes = Base64Image.bitmapByteCost(of: decoded)
        XCTAssertGreaterThan(perImageBytes, 0)

        let byteLimit = perImageBytes * 2
        Base64Image.setResidentDecodedByteLimitForTesting(byteLimit)
        defer {
            Base64Image.clearResidentDecodedImages()
            Base64Image.setResidentDecodedByteLimitForTesting(Base64Image.maxResidentDecodedBytes)
        }

        let evictableHandle = Base64Image.retainDecodedResult(decoded, evictable: true)
        let pinned1 = Base64Image.retainDecodedResult(decoded, evictable: false)
        let pinned2 = Base64Image.retainDecodedResult(decoded, evictable: false)
        let pinned3 = Base64Image.retainDecodedResult(decoded, evictable: false)
        let rejectedEvictable = Base64Image.retainDecodedResult(decoded, evictable: true)

        XCTAssertNil(evictableHandle.result)
        XCTAssertNil(rejectedEvictable.result)
        XCTAssertNotNil(pinned1.result)
        XCTAssertNotNil(pinned2.result)
        XCTAssertNotNil(pinned3.result)
        XCTAssertEqual(Base64Image.residentDecodedBytes, perImageBytes * 3)

        evictableHandle.release()
        rejectedEvictable.release()
        pinned1.release()
        pinned2.release()
        pinned3.release()
        XCTAssertEqual(Base64Image.residentDecodedBytes, 0)
    }

    private struct MultiImageTickHostView: View {
        @ObservedObject var harness: TickHarness
        let imageURLs: [String]
        let onSizeChange: (Int, CGSize) -> Void

        var body: some View {
            HStack(spacing: 0) {
                ForEach(Array(imageURLs.enumerated()), id: \.offset) { index, imageURL in
                    AsyncImageView(
                        imageUrl: ThemeUrl(light: imageURL, dark: imageURL),
                        scale: .fit,
                        alt: "tick-\(harness.tick)-\(index)",
                        imageLoader: nil,
                        isImageValid: .constant(true)
                    )
                    .background(
                        GeometryReader { proxy in
                            Color.clear
                                .onAppear { onSizeChange(index, proxy.size) }
                                .onChange(of: proxy.size) { onSizeChange(index, $0) }
                        }
                    )
                }
            }
        }
    }

    @MainActor
    func test_onScreenBase64ImagesExceedingResidentBudget_stayRenderedWithoutReDecoding() async throws {
        Base64Image.clearDecodeCache()
        Base64Image.clearResidentDecodedImages()

        let payloads = try [
            makeLargeBase64PNGPayload(width: 80, height: 80),
            makeLargeBase64PNGPayload(width: 82, height: 80),
            makeLargeBase64PNGPayload(width: 84, height: 80)
        ]
        let sampleResult = Base64Image.decodeResult(base64String: payloads[0])
        let perImageBytes = Base64Image.bitmapByteCost(of: sampleResult)
        Base64Image.clearDecodeCache()

        let threadObservations = ThreadObservationBox()
        Base64Image.setDecodeThreadObserver { isMain in
            threadObservations.record(isMain)
        }
        Base64Image.setResidentDecodedByteLimitForTesting(perImageBytes * 2)
        defer {
            Base64Image.setDecodeThreadObserver(nil)
            Base64Image.clearResidentDecodedImages()
            Base64Image.setResidentDecodedByteLimitForTesting(Base64Image.maxResidentDecodedBytes)
        }

        let dataURIs = payloads.map { "data:image/png;base64,\($0)" }
        let harness = TickHarness()
        var latestSizes: [Int: CGSize] = [:]
        let host = UIHostingController(
            rootView: MultiImageTickHostView(harness: harness, imageURLs: dataURIs) { index, size in
                latestSizes[index] = size
            }
        )
        host.view.frame = CGRect(x: 0, y: 0, width: 300, height: 200)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 300, height: 200))
        window.rootViewController = host
        window.isHidden = false
        defer {
            window.isHidden = true
            window.rootViewController = nil
        }
        host.view.layoutIfNeeded()

        let decodeDeadline = Date().addingTimeInterval(5)
        while (payloads.contains { Base64Image.cachedDecodeResult(base64Payload: $0[...]) == nil }
               || latestSizes.count < 3
               || latestSizes.values.contains { $0.width < 50 })
            && Date() < decodeDeadline {
            host.view.layoutIfNeeded()
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertEqual(threadObservations.snapshot, [false, false, false])

        Base64Image.clearDecodeCache()
        for step in 1...3 {
            harness.tick = step
            host.view.layoutIfNeeded()
            try await Task.sleep(nanoseconds: 20_000_000)
        }

        for index in 0..<3 {
            XCTAssertGreaterThanOrEqual(latestSizes[index]?.width ?? 0, 50)
        }
        XCTAssertEqual(threadObservations.snapshot, [false, false, false])
    }

    func test_headerPixelSize_readsLargePayloadWithoutPopulatingDecodeCache() throws {
        Base64Image.clearDecodeCache()
        let threadObservations = ThreadObservationBox()
        Base64Image.setDecodeThreadObserver { isMain in
            threadObservations.record(isMain)
        }
        defer {
            Base64Image.setDecodeThreadObserver(nil)
        }

        let tallPayload = try makeLargeBase64PNGPayload(width: 80, height: 160)
        XCTAssertGreaterThan(tallPayload.utf8.count, Base64Image.maxSyncDecodePayloadBytes)

        let headerSize = Base64Image.headerPixelSize(base64Payload: tallPayload[...])
        XCTAssertEqual(headerSize, CGSize(width: 80, height: 160))
        XCTAssertNil(Base64Image.cachedDecodeResult(base64Payload: tallPayload[...]))
        XCTAssertTrue(threadObservations.snapshot.isEmpty)

        XCTAssertNil(Base64Image.headerPixelSize(base64Payload: "not-valid-base64%%%"[...]))
        let oversized = String(repeating: "A", count: Base64Image.maxBase64PayloadBytes + 4)
        XCTAssertNil(Base64Image.headerPixelSize(base64Payload: oversized[...]))
    }

    func test_headerPixelSize_handlesPercentEncodedUnicodeWhitespaceLikeFullDecode() throws {
        Base64Image.clearDecodeCache()
        let rawPayload = try makeLargeBase64PNGPayload(width: 80, height: 160)
        let split1 = rawPayload.index(rawPayload.startIndex, offsetBy: 8)
        let split2 = rawPayload.index(rawPayload.startIndex, offsetBy: 16)
        let payloadWithPercentWhitespace =
            String(rawPayload[..<split1])
            + "%C2%A0"
            + String(rawPayload[split1..<split2])
            + "%E2%80%83"
            + String(rawPayload[split2...])

        let probedSize = Base64Image.headerPixelSize(base64Payload: payloadWithPercentWhitespace[...])
        XCTAssertEqual(probedSize, CGSize(width: 80, height: 160))

        if case .decoded(let image) = Base64Image.decodeResult(base64String: payloadWithPercentWhitespace) {
            XCTAssertEqual(image.size, CGSize(width: 80, height: 160))
        } else {
            XCTFail("Expected full decode to succeed with percent-encoded Unicode whitespace")
        }

        let payloadWithNonWhitespaceUTF8 = String(rawPayload[..<split1]) + "%C3%A9" + String(rawPayload[split1...])
        XCTAssertNil(Base64Image.headerPixelSize(base64Payload: payloadWithNonWhitespaceUTF8[...]))
        let payloadWithInvalidUTF8 = String(rawPayload[..<split1]) + "%C2%20" + String(rawPayload[split1...])
        XCTAssertNil(Base64Image.headerPixelSize(base64Payload: payloadWithInvalidUTF8[...]))
    }

    func test_headerPixelSize_doesNotCollideForEqualLengthLateHeaderImagesWithMatchingPrefix() throws {
        Base64Image.clearDecodeCache()
        defer {
            Base64Image.clearDecodeCache()
        }

        let jpegA = try makeSolidJPEGData(width: 100, height: 180)
        let jpegB = try makeSolidJPEGData(width: 220, height: 90)
        let maxJPEGCount = max(jpegA.count, jpegB.count)
        let payloadA = makePaddedLateSOFBase64JPEG(from: jpegA, targetJPEGCount: maxJPEGCount)
        let payloadB = makePaddedLateSOFBase64JPEG(from: jpegB, targetJPEGCount: maxJPEGCount)

        XCTAssertEqual(payloadA.utf8.count, payloadB.utf8.count)
        XCTAssertGreaterThan(payloadA.utf8.count, 65_536)
        XCTAssertEqual(payloadA.prefix(65_536), payloadB.prefix(65_536))
        XCTAssertNotEqual(payloadA, payloadB)

        XCTAssertNil(Base64Image.headerPixelSize(base64Payload: payloadA[...]))
        XCTAssertNil(Base64Image.headerPixelSize(base64Payload: payloadB[...]))

        if case .decoded(let imageA) = Base64Image.decodeResult(base64String: payloadA) {
            XCTAssertEqual(imageA.size, CGSize(width: 100, height: 180))
        } else {
            XCTFail("Expected late-header JPEG A to decode")
        }

        XCTAssertEqual(Base64Image.headerPixelSize(base64Payload: payloadA[...]), CGSize(width: 100, height: 180))
        XCTAssertEqual(Base64Image.estimatedBitmapByteCost(base64Payload: payloadA[...]), 100 * 180 * 4)
        XCTAssertNil(Base64Image.headerPixelSize(base64Payload: payloadB[...]))
        XCTAssertEqual(Base64Image.estimatedBitmapByteCost(base64Payload: payloadB[...]), 0)

        if case .decoded(let imageB) = Base64Image.decodeResult(base64String: payloadB) {
            XCTAssertEqual(imageB.size, CGSize(width: 220, height: 90))
        } else {
            XCTFail("Expected late-header JPEG B to decode")
        }

        XCTAssertEqual(Base64Image.headerPixelSize(base64Payload: payloadA[...]), CGSize(width: 100, height: 180))
        XCTAssertEqual(Base64Image.estimatedBitmapByteCost(base64Payload: payloadA[...]), 100 * 180 * 4)
        XCTAssertEqual(Base64Image.headerPixelSize(base64Payload: payloadB[...]), CGSize(width: 220, height: 90))
        XCTAssertEqual(Base64Image.estimatedBitmapByteCost(base64Payload: payloadB[...]), 220 * 90 * 4)
    }

    private func makeSolidJPEGData(width: Int, height: Int) throws -> Data {
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        for idx in stride(from: 0, to: bytes.count, by: 4) {
            bytes[idx] = 0x5A
            bytes[idx + 1] = 0x3C
            bytes[idx + 2] = 0x96
            bytes[idx + 3] = 0xFF
        }
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue
        let cgImage: CGImage = try bytes.withUnsafeMutableBytes { rawBuffer in
            let context = try XCTUnwrap(
                CGContext(
                    data: rawBuffer.baseAddress,
                    width: width,
                    height: height,
                    bitsPerComponent: 8,
                    bytesPerRow: width * 4,
                    space: colorSpace,
                    bitmapInfo: bitmapInfo
                )
            )
            return try XCTUnwrap(context.makeImage())
        }
        let data = try XCTUnwrap(UIImage(cgImage: cgImage).jpegData(compressionQuality: 0.9))
        XCTAssertGreaterThan(data.count, 2)
        XCTAssertEqual(data[0], 0xFF)
        XCTAssertEqual(data[1], 0xD8)
        return data
    }

    private func makePaddedLateSOFBase64JPEG(from jpegData: Data, targetJPEGCount: Int) -> String {
        let paddingBodyCount = targetJPEGCount - jpegData.count
        let secondSegmentLength = UInt16(paddingBodyCount + 2)
        var padded = Data([0xFF, 0xD8, 0xFF, 0xFE, 0xD0, 0x00])
        padded.append(Data(repeating: 0x41, count: 0xD000 - 2))
        padded.append(contentsOf: [0xFF, 0xFE, UInt8(secondSegmentLength >> 8), UInt8(secondSegmentLength & 0xFF)])
        padded.append(Data(repeating: 0x42, count: paddingBodyCount))
        padded.append(jpegData.dropFirst(2))
        return padded.base64EncodedString()
    }

    // MARK: - ExternalAsyncImage & ImageDownloader retention and caching

    private final class ControlledImageLoader: RoktUXImageLoader {
        private let lock = NSLock()
        private var _requestedURLs: [String] = []
        private var completions: [(url: String, completion: (Result<UIImage?, Error>) -> Void)] = []

        var requestedURLs: [String] {
            lock.lock()
            defer { lock.unlock() }
            return _requestedURLs
        }

        func loadImage(urlString: String,
                       completion: @escaping (Result<UIImage?, Error>) -> Void) {
            lock.lock()
            _requestedURLs.append(urlString)
            completions.append((urlString, completion))
            lock.unlock()
        }

        func complete(at index: Int,
                      with result: Result<UIImage?, Error>,
                      file: StaticString = #filePath,
                      line: UInt = #line) {
            lock.lock()
            let handler: ((Result<UIImage?, Error>) -> Void)? = index < completions.count
                ? completions[index].completion
                : nil
            lock.unlock()
            guard let handler else {
                XCTFail("No completion recorded at index \(index)", file: file, line: line)
                return
            }
            handler(result)
        }
    }

    private final class ReevaluationDriver: ObservableObject {
        @Published var tick = 0
    }

    private struct ReevaluatingAsyncImageHost: View {
        @ObservedObject var driver: ReevaluationDriver
        let urlString: String
        let loader: RoktUXImageLoader
        let onEvaluate: (Int) -> Void

        var body: some View {
            let tick = driver.tick
            onEvaluate(tick)
            return AsyncImageView(
                imageUrl: ThemeUrl(light: urlString, dark: urlString),
                scale: .fit,
                alt: "tick-\(tick)",
                imageLoader: loader,
                isImageValid: .constant(true)
            )
            .opacity(tick.isMultiple(of: 2) ? 1.0 : 0.5)
        }
    }

    private final class URLSwitchDriver: ObservableObject {
        @Published var urlString: String

        init(_ urlString: String) {
            self.urlString = urlString
        }
    }

    private struct URLSwitchingExternalImageHost: View {
        @ObservedObject var driver: URLSwitchDriver
        let loader: RoktUXImageLoader
        var retryBaseDelay: TimeInterval = ImageDownloader.defaultRetryBaseDelaySeconds
        let onImageChange: (UIImage?) -> Void
        var onInvalid: (() -> Void)?

        var body: some View {
            ExternalAsyncImage(
                urlString: driver.urlString,
                scale: .fit,
                altString: "",
                loader: loader,
                retryBaseDelay: retryBaseDelay,
                onImageChange: onImageChange,
                onInvalid: onInvalid
            )
        }
    }

    private func makeSolidImage(size: CGSize = CGSize(width: 2, height: 2),
                                color: UIColor = .blue) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            color.setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
        }
    }

    @MainActor
    func test_externalAsyncImage_retainsDownloaderAcrossParentReevaluations() async throws {
        let url = "https://example.test/carousel-slide.png"
        let loader = ControlledImageLoader()
        let driver = ReevaluationDriver()
        var evaluatedTicks: [Int] = []
        let view = ReevaluatingAsyncImageHost(
            driver: driver,
            urlString: url,
            loader: loader,
            onEvaluate: { evaluatedTicks.append($0) }
        )
        let host = UIHostingController(rootView: view)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 100, height: 100))
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer {
            window.isHidden = true
            window.rootViewController = nil
        }

        host.view.setNeedsLayout()
        host.view.layoutIfNeeded()
        XCTAssertEqual(loader.requestedURLs, [url])

        // Fail the first request so the cache remains empty; parent ticks must still not recreate the downloader.
        loader.complete(at: 0, with: .failure(NSError(domain: "test", code: 503)))
        RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        try await Task.sleep(nanoseconds: 10_000_000)

        for tick in 1...5 {
            driver.tick = tick
            host.view.setNeedsLayout()
            host.view.layoutIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
            try await Task.sleep(nanoseconds: 10_000_000)
        }

        XCTAssertTrue(evaluatedTicks.contains(5))
        XCTAssertEqual(loader.requestedURLs, [url])
    }

    @MainActor
    func test_externalAsyncImage_retriesAfterTransientFailureAndRecovers() async throws {
        let url = "https://example.test/transient-error.png"
        let loader = ControlledImageLoader()
        let recoveredImage = makeSolidImage(color: .magenta)
        var displayedImage: UIImage?
        let view = ExternalAsyncImage(
            urlString: url,
            scale: .fit,
            altString: "",
            loader: loader,
            retryBaseDelay: 0.02,
            onImageChange: { displayedImage = $0 }
        )
        let host = UIHostingController(rootView: view)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 100, height: 100))
        window.rootViewController = host
        window.isHidden = false
        defer {
            window.isHidden = true
            window.rootViewController = nil
        }

        host.view.layoutIfNeeded()
        XCTAssertEqual(loader.requestedURLs, [url])
        loader.complete(at: 0, with: .failure(NSError(domain: "test", code: 500)))

        let retryDeadline = Date().addingTimeInterval(2)
        while loader.requestedURLs.count < 2 && Date() < retryDeadline {
            host.view.layoutIfNeeded()
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertEqual(loader.requestedURLs, [url, url])

        loader.complete(at: 1, with: .success(recoveredImage))
        let displayDeadline = Date().addingTimeInterval(2)
        while displayedImage !== recoveredImage && Date() < displayDeadline {
            host.view.layoutIfNeeded()
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertTrue(displayedImage === recoveredImage)
    }

    @MainActor
    func test_externalAsyncImage_loadsNewURLOnChangeAndReusesCacheOnReturn() async throws {
        let urlA = "https://example.test/theme-light.png"
        let urlB = "https://example.test/theme-dark.png"
        let loader = ControlledImageLoader()
        let imageA = makeSolidImage(color: .white)
        let imageB = makeSolidImage(color: .black)
        var displayedImage: UIImage?
        let driver = URLSwitchDriver(urlA)
        let view = URLSwitchingExternalImageHost(
            driver: driver,
            loader: loader,
            onImageChange: { displayedImage = $0 }
        )
        let host = UIHostingController(rootView: view)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 100, height: 100))
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer {
            window.isHidden = true
            window.rootViewController = nil
        }

        host.view.setNeedsLayout()
        host.view.layoutIfNeeded()
        XCTAssertEqual(loader.requestedURLs, [urlA])
        loader.complete(at: 0, with: .success(imageA))
        let imageADeadline = Date().addingTimeInterval(2)
        while displayedImage !== imageA && Date() < imageADeadline {
            host.view.setNeedsLayout()
            host.view.layoutIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertTrue(displayedImage === imageA)

        driver.urlString = urlB
        let urlBDeadline = Date().addingTimeInterval(2)
        while loader.requestedURLs.count < 2 && Date() < urlBDeadline {
            host.view.setNeedsLayout()
            host.view.layoutIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertEqual(loader.requestedURLs, [urlA, urlB])
        loader.complete(at: 1, with: .success(imageB))
        let imageBDeadline = Date().addingTimeInterval(2)
        while displayedImage !== imageB && Date() < imageBDeadline {
            host.view.setNeedsLayout()
            host.view.layoutIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertTrue(displayedImage === imageB)

        driver.urlString = urlA
        let returnDeadline = Date().addingTimeInterval(2)
        while displayedImage !== imageA && Date() < returnDeadline {
            host.view.setNeedsLayout()
            host.view.layoutIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertEqual(loader.requestedURLs, [urlA, urlB])
        XCTAssertTrue(displayedImage === imageA)
    }

    @MainActor
    func test_imageDownloader_expiresAbandonedInFlightRequestSoLaterMountCanRetry() {
        let url = "https://example.test/abandoned.png"
        let loader = ControlledImageLoader()
        let recoveredImage = makeSolidImage(color: .brown)
        var currentTime: TimeInterval = 100

        let first = ImageDownloader(
            urlString: url,
            loader: loader,
            inFlightTimeout: 10,
            clock: { currentTime }
        )
        XCTAssertEqual(loader.requestedURLs, [url])

        // Before expiry, a second downloader deduplicates against the active request.
        currentTime = 105
        let second = ImageDownloader(
            urlString: url,
            loader: loader,
            inFlightTimeout: 10,
            clock: { currentTime }
        )
        XCTAssertEqual(loader.requestedURLs, [url])

        // After expiry with no callback from the host loader, a new request replaces the abandoned entry.
        currentTime = 111
        let third = ImageDownloader(
            urlString: url,
            loader: loader,
            inFlightTimeout: 10,
            clock: { currentTime }
        )
        XCTAssertEqual(loader.requestedURLs, [url, url])

        loader.complete(at: 1, with: .success(recoveredImage))
        XCTAssertTrue(first.image === recoveredImage)
        XCTAssertTrue(second.image === recoveredImage)
        XCTAssertTrue(third.image === recoveredImage)
    }

    @MainActor
    func test_externalAsyncImage_recoversFromAbandonedRequestWithoutSecondCaller() async throws {
        let url = "https://example.test/abandoned-watchdog.png"
        let loader = ControlledImageLoader()
        let recoveredImage = makeSolidImage(color: .systemTeal)
        var displayedImage: UIImage?
        let view = ExternalAsyncImage(
            urlString: url,
            scale: .fit,
            altString: "",
            loader: loader,
            inFlightTimeout: 0.05,
            retryBaseDelay: 0.02,
            onImageChange: { displayedImage = $0 }
        )
        let host = UIHostingController(rootView: view)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 100, height: 100))
        window.rootViewController = host
        window.isHidden = false
        defer {
            window.isHidden = true
            window.rootViewController = nil
        }

        host.view.layoutIfNeeded()
        XCTAssertEqual(loader.requestedURLs, [url])

        // Never complete request 0; the watchdog expires it and ExternalAsyncImage retries automatically.
        let retryDeadline = Date().addingTimeInterval(2)
        while loader.requestedURLs.count < 2 && Date() < retryDeadline {
            host.view.layoutIfNeeded()
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertEqual(loader.requestedURLs, [url, url])

        loader.complete(at: 1, with: .success(recoveredImage))
        let displayDeadline = Date().addingTimeInterval(2)
        while displayedImage !== recoveredImage && Date() < displayDeadline {
            host.view.layoutIfNeeded()
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertTrue(displayedImage === recoveredImage)
    }

    @MainActor
    func test_externalAsyncImage_stopsAutomaticRetriesAtCap() async throws {
        let url = "https://example.test/permanent-error.png"
        let loader = ControlledImageLoader()
        var invalidCount = 0
        let view = ExternalAsyncImage(
            urlString: url,
            scale: .fit,
            altString: "",
            loader: loader,
            retryBaseDelay: 0.01,
            onInvalid: { invalidCount += 1 }
        )
        let host = UIHostingController(rootView: view)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 100, height: 100))
        window.rootViewController = host
        window.isHidden = false
        defer {
            window.isHidden = true
            window.rootViewController = nil
        }

        host.view.layoutIfNeeded()
        let expectedTotalAttempts = 1 + ImageDownloader.maxAutomaticRetries
        var completed = 0
        let deadline = Date().addingTimeInterval(2)
        while completed < expectedTotalAttempts && Date() < deadline {
            if loader.requestedURLs.count > completed {
                XCTAssertEqual(invalidCount, 0)
                let result: Result<UIImage?, Error> = completed == expectedTotalAttempts - 1
                    ? .success(nil)
                    : .failure(NSError(domain: "test", code: 500))
                loader.complete(at: completed, with: result)
                completed += 1
            }
            host.view.layoutIfNeeded()
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertEqual(loader.requestedURLs.count, expectedTotalAttempts)

        let invalidDeadline = Date().addingTimeInterval(2)
        while invalidCount == 0 && Date() < invalidDeadline {
            host.view.setNeedsLayout()
            host.view.layoutIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertEqual(invalidCount, 1)

        // Wait past another backoff window to verify automatic retries stop at the cap.
        try await Task.sleep(nanoseconds: 150_000_000)
        XCTAssertEqual(loader.requestedURLs.count, expectedTotalAttempts)
        XCTAssertEqual(invalidCount, 1)
    }

    @MainActor
    func test_externalAsyncImage_urlSwitchAfterTerminalFailureDoesNotInvalidateNewURL() async throws {
        let failingURL = "https://example.test/terminal-fail.png"
        let nextURL = "https://example.test/recovered-next.png"
        let loader = ControlledImageLoader()
        let nextImage = makeSolidImage(color: .systemPink)
        let driver = URLSwitchDriver(failingURL)
        var displayedImage: UIImage?
        var invalidURLs: [String] = []
        let view = URLSwitchingExternalImageHost(
            driver: driver,
            loader: loader,
            retryBaseDelay: 0.01,
            onImageChange: { displayedImage = $0 },
            onInvalid: { invalidURLs.append(driver.urlString) }
        )
        let host = UIHostingController(rootView: view)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 100, height: 100))
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer {
            window.isHidden = true
            window.rootViewController = nil
        }

        host.view.layoutIfNeeded()
        let expectedTotalAttempts = 1 + ImageDownloader.maxAutomaticRetries
        var completed = 0
        let failDeadline = Date().addingTimeInterval(2)
        while completed < expectedTotalAttempts && Date() < failDeadline {
            if loader.requestedURLs.count > completed {
                loader.complete(at: completed, with: .failure(NSError(domain: "test", code: 500)))
                completed += 1
            }
            host.view.layoutIfNeeded()
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        let invalidDeadline = Date().addingTimeInterval(2)
        while invalidURLs.isEmpty && Date() < invalidDeadline {
            host.view.setNeedsLayout()
            host.view.layoutIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertEqual(invalidURLs, [failingURL])

        driver.urlString = nextURL
        let nextReqDeadline = Date().addingTimeInterval(2)
        while loader.requestedURLs.count <= expectedTotalAttempts && Date() < nextReqDeadline {
            host.view.setNeedsLayout()
            host.view.layoutIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertEqual(loader.requestedURLs.last, nextURL)
        XCTAssertEqual(invalidURLs, [failingURL])

        loader.complete(at: expectedTotalAttempts, with: .success(nextImage))
        let displayDeadline = Date().addingTimeInterval(2)
        while displayedImage !== nextImage && Date() < displayDeadline {
            host.view.setNeedsLayout()
            host.view.layoutIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertTrue(displayedImage === nextImage)
        XCTAssertEqual(invalidURLs, [failingURL])
    }

    @MainActor
    func test_externalAsyncImage_watchdogExpiryAtRetryCapRemainsRecoverableForLateSuccess() async throws {
        let url = "https://example.test/slow-watchdog-cap.png"
        let loader = ControlledImageLoader()
        let lateImage = makeSolidImage(color: .magenta)
        var displayedImage: UIImage?
        var invalidCount = 0
        let view = ExternalAsyncImage(
            urlString: url,
            scale: .fit,
            altString: "",
            loader: loader,
            inFlightTimeout: 0.02,
            retryBaseDelay: 0.01,
            onImageChange: { displayedImage = $0 },
            onInvalid: { invalidCount += 1 }
        )
        let host = UIHostingController(rootView: view)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 100, height: 100))
        window.rootViewController = host
        window.isHidden = false
        defer {
            window.isHidden = true
            window.rootViewController = nil
        }

        host.view.layoutIfNeeded()
        let expectedTotalAttempts = 1 + ImageDownloader.maxAutomaticRetries
        let attemptsDeadline = Date().addingTimeInterval(2)
        while loader.requestedURLs.count < expectedTotalAttempts && Date() < attemptsDeadline {
            host.view.layoutIfNeeded()
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertEqual(loader.requestedURLs.count, expectedTotalAttempts)

        // Let the final watchdog expire too; it must not invalidate the view so a late success still renders.
        try await Task.sleep(nanoseconds: 120_000_000)
        host.view.setNeedsLayout()
        host.view.layoutIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        XCTAssertEqual(invalidCount, 0)

        loader.complete(at: expectedTotalAttempts - 1, with: .success(lateImage))
        let displayDeadline = Date().addingTimeInterval(2)
        while displayedImage !== lateImage && Date() < displayDeadline {
            host.view.setNeedsLayout()
            host.view.layoutIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertTrue(displayedImage === lateImage)
        XCTAssertEqual(invalidCount, 0)
    }

    @MainActor
    func test_asyncImageView_withImageLoader_wiresOnInvalidToIsImageValidAcrossAllBranches() throws {
        let urls = [
            "https://example.test/remote-invalid.png",
            "data:image/svg+xml;base64,PHN2Zz48L3N2Zz4=",
            "data:image/svg+xml;utf8,<svg xmlns=\"http://www.w3.org/2000/svg\"></svg>"
        ]
        for url in urls {
            var isValid = true
            let binding = Binding(get: { isValid }, set: { isValid = $0 })
            let view = sut(url, imageLoader: SpyImageLoader(), isImageValid: binding)
            let externalImage = try view.inspect().find(ExternalAsyncImage.self).actualView()
            XCTAssertNotNil(externalImage.onInvalid, "Expected onInvalid callback for \(url)")
            externalImage.onInvalid?()
            XCTAssertFalse(isValid, "Expected isImageValid to become false for \(url)")
        }
    }

    @MainActor
    func test_imageDownloader_acceptsLateSuccessAfterInFlightTimeout() async throws {
        let url = "https://example.test/slow-host-loader.png"
        let loader = ControlledImageLoader()
        let lateImage = makeSolidImage(color: .systemIndigo)

        let downloader = ImageDownloader(
            urlString: url,
            loader: loader,
            inFlightTimeout: 0.03
        )
        XCTAssertEqual(loader.requestedURLs, [url])

        // Wait past the watchdog expiry before the slow host loader calls back.
        let expiryDeadline = Date().addingTimeInterval(2)
        while downloader.failedAttempts < 1 && Date() < expiryDeadline {
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertEqual(downloader.failedAttempts, 1)

        // Late host success must still populate the downloader and cache.
        loader.complete(at: 0, with: .success(lateImage))
        XCTAssertTrue(downloader.image === lateImage)
        XCTAssertEqual(downloader.failedAttempts, 0)

        let cachedDownloader = ImageDownloader(urlString: url, loader: loader)
        XCTAssertEqual(loader.requestedURLs, [url])
        XCTAssertTrue(cachedDownloader.image === lateImage)
    }

    @MainActor
    func test_imageDownloader_deduplicatesInFlightRequestsAndCachesPerLoader() {
        let url = "https://example.test/shared.png"
        let loaderA = ControlledImageLoader()
        let loaderB = ControlledImageLoader()
        let imageA = makeSolidImage(color: .red)
        let imageB = makeSolidImage(color: .green)

        let first = ImageDownloader(urlString: url, loader: loaderA)
        let second = ImageDownloader(urlString: url, loader: loaderA)
        XCTAssertEqual(loaderA.requestedURLs, [url])
        XCTAssertNil(first.image)
        XCTAssertNil(second.image)

        loaderA.complete(at: 0, with: .success(imageA))
        XCTAssertTrue(first.image === imageA)
        XCTAssertTrue(second.image === imageA)

        let third = ImageDownloader(urlString: url, loader: loaderA)
        XCTAssertEqual(loaderA.requestedURLs, [url])
        XCTAssertTrue(third.image === imageA)

        let otherLoaderDownloader = ImageDownloader(urlString: url, loader: loaderB)
        XCTAssertEqual(loaderB.requestedURLs, [url])
        loaderB.complete(at: 0, with: .success(imageB))
        XCTAssertTrue(otherLoaderDownloader.image === imageB)
    }

    @MainActor
    func test_imageDownloader_doesNotCacheFailuresAndIgnoresStaleCompletion() {
        let urlA = "https://example.test/flaky-a.png"
        let urlB = "https://example.test/stable-b.png"
        let loader = ControlledImageLoader()
        let imageA = makeSolidImage(color: .orange)
        let imageB = makeSolidImage(color: .purple)

        let failingDownloader = ImageDownloader(urlString: urlA, loader: loader)
        loader.complete(at: 0, with: .failure(NSError(domain: "test", code: 1)))
        XCTAssertNil(failingDownloader.image)

        // Calling load again with the same key on the same instance does not loop.
        failingDownloader.load(urlString: urlA, loader: loader)
        XCTAssertEqual(loader.requestedURLs, [urlA])

        // A new downloader for urlA can retry because failures are not cached.
        let switchingDownloader = ImageDownloader(urlString: urlA, loader: loader)
        XCTAssertEqual(loader.requestedURLs, [urlA, urlA])

        // Switch to urlB before urlA finishes; stale urlA completion must not win.
        switchingDownloader.load(urlString: urlB, loader: loader)
        XCTAssertEqual(loader.requestedURLs, [urlA, urlA, urlB])
        loader.complete(at: 2, with: .success(imageB))
        XCTAssertTrue(switchingDownloader.image === imageB)

        loader.complete(at: 1, with: .success(imageA))
        XCTAssertTrue(switchingDownloader.image === imageB)
    }

    @MainActor
    func test_imageDownloader_ignoresDuplicateLoaderCompletions() {
        let url = "https://example.test/double-callback.png"
        let loader = ControlledImageLoader()
        let firstImage = makeSolidImage(color: .cyan)
        let secondImage = makeSolidImage(color: .yellow)

        let downloader = ImageDownloader(urlString: url, loader: loader)
        loader.complete(at: 0, with: .success(firstImage))
        loader.complete(at: 0, with: .success(secondImage))

        XCTAssertTrue(downloader.image === firstImage)

        let cachedDownloader = ImageDownloader(urlString: url, loader: loader)
        XCTAssertEqual(loader.requestedURLs, [url])
        XCTAssertTrue(cachedDownloader.image === firstImage)
    }

    @MainActor
    func test_imageDownloader_ignoresLateExpiredSuccessAfterNewerRetryWins() async throws {
        let url = "https://example.test/same-url-ordering.png"
        let loader = ControlledImageLoader()
        let staleImageA = makeSolidImage(color: .red)
        let newerImageB = makeSolidImage(color: .green)

        let downloader = ImageDownloader(
            urlString: url,
            loader: loader,
            inFlightTimeout: 0.03,
            retryBaseDelay: 0
        )
        XCTAssertEqual(loader.requestedURLs, [url])

        // Wait for request A to time out via the watchdog.
        let expiryDeadline = Date().addingTimeInterval(2)
        while downloader.failedAttempts < 1 && Date() < expiryDeadline {
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertEqual(downloader.failedAttempts, 1)

        // Start retry B for the same URL and complete it successfully.
        downloader.load(
            urlString: url,
            loader: loader,
            allowRetry: true,
            bypassRetryCooldown: true
        )
        XCTAssertEqual(loader.requestedURLs, [url, url])
        loader.complete(at: 1, with: .success(newerImageB))
        XCTAssertTrue(downloader.image === newerImageB)

        // Late completion of expired request A must not overwrite screen or cache.
        loader.complete(at: 0, with: .success(staleImageA))
        XCTAssertTrue(downloader.image === newerImageB)

        let cachedDownloader = ImageDownloader(urlString: url, loader: loader)
        XCTAssertEqual(loader.requestedURLs, [url, url])
        XCTAssertTrue(cachedDownloader.image === newerImageB)
    }

    @MainActor
    func test_imageDownloader_ignoresLateExpiredSuccessAfterSequenceEvictionAndRemount() async throws {
        let url = "https://example.test/same-url-ordering-after-churn.png"
        let loader = ControlledImageLoader()
        let staleImageA = makeSolidImage(color: .red)
        let newerImageB = makeSolidImage(color: .green)
        let churnImage = makeSolidImage(color: .blue)
        let refreshedImageC = makeSolidImage(color: .orange)

        let downloader = ImageDownloader(
            urlString: url,
            loader: loader,
            inFlightTimeout: 0.03,
            retryBaseDelay: 0
        )
        XCTAssertEqual(loader.requestedURLs, [url])

        // Wait for request A to time out via the watchdog.
        let expiryDeadline = Date().addingTimeInterval(2)
        while downloader.failedAttempts < 1 && Date() < expiryDeadline {
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertEqual(downloader.failedAttempts, 1)

        // Start retry B for the same URL and complete it successfully.
        downloader.load(
            urlString: url,
            loader: loader,
            allowRetry: true,
            bypassRetryCooldown: true
        )
        XCTAssertEqual(loader.requestedURLs, [url, url])
        loader.complete(at: 1, with: .success(newerImageB))
        XCTAssertTrue(downloader.image === newerImageB)

        // Evict B's ordering entry (and cached image) by completing 512 other distinct URLs on the same loader.
        let churnCount = ExternalImageLoaderStore.maxTrackedSequenceEntries
        for index in 0..<churnCount {
            let churnURL = "https://example.test/sequence-churn-\(index).png"
            let churnDownloader = ImageDownloader(urlString: churnURL, loader: loader, inFlightTimeout: 0)
            loader.complete(at: 2 + index, with: .success(churnImage))
            XCTAssertTrue(churnDownloader.image === churnImage)
        }

        // Late completion of expired request A must be rejected by the eviction watermark and must not enter cache.
        loader.complete(at: 0, with: .success(staleImageA))
        XCTAssertTrue(downloader.image === newerImageB)

        // A remounted downloader must not receive staleImageA from cache; it must start a fresh load.
        let remountedDownloader = ImageDownloader(urlString: url, loader: loader)
        XCTAssertNil(remountedDownloader.image)
        XCTAssertEqual(loader.requestedURLs.count, 2 + churnCount + 1)
        XCTAssertEqual(loader.requestedURLs.last, url)

        loader.complete(at: 2 + churnCount, with: .success(refreshedImageC))
        XCTAssertTrue(remountedDownloader.image === refreshedImageC)
    }

    @MainActor
    func test_externalImageLoaderStore_deallocatesAbandonedRequestAndWaiterOnExpiryAndReplacement() async throws {
        final class DeallocSentinel {}
        final class LockedFlag {
            private let lock = NSLock()
            private var _value = false

            var value: Bool {
                lock.lock()
                defer { lock.unlock() }
                return _value
            }

            func set() {
                lock.lock()
                _value = true
                lock.unlock()
            }
        }
        final class SelectiveDropImageLoader: RoktUXImageLoader {
            private let lock = NSLock()
            private var dropRemaining: Int
            private var pendingCompletions: [(Result<UIImage?, Error>) -> Void] = []

            init(dropFirst count: Int) {
                self.dropRemaining = count
            }

            func loadImage(urlString: String,
                           completion: @escaping (Result<UIImage?, Error>) -> Void) {
                lock.lock()
                if dropRemaining > 0 {
                    dropRemaining -= 1
                    lock.unlock()
                    return
                }
                pendingCompletions.append(completion)
                lock.unlock()
            }

            func completeFirst(with result: Result<UIImage?, Error>) {
                lock.lock()
                let handler = pendingCompletions.isEmpty ? nil : pendingCompletions.removeFirst()
                lock.unlock()
                handler?(result)
            }
        }

        let store = ExternalImageLoaderStore()

        // 1. Expiry path: abandoned host request must release request and waiter closure after watchdog fires.
        let expiryURL = "https://example.test/abandoned-expiry.png"
        let expiryKeyHash = ImageDownloader.cacheKey(for: expiryURL)
        let expiryLoader = SelectiveDropImageLoader(dropFirst: 1)
        let timedOut = LockedFlag()
        weak var weakExpirySentinel: DeallocSentinel?
        do {
            let sentinel = DeallocSentinel()
            weakExpirySentinel = sentinel
            store.loadImage(
                urlString: expiryURL,
                keyHash: expiryKeyHash,
                loader: expiryLoader,
                waiterID: UUID(),
                now: 0,
                inFlightTimeout: 0.03
            ) { outcome in
                _ = sentinel
                if case .timedOut = outcome {
                    timedOut.set()
                }
            }
        }

        let expiryDeadline = Date().addingTimeInterval(2)
        while (!timedOut.value || weakExpirySentinel != nil) && Date() < expiryDeadline {
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertTrue(timedOut.value)
        XCTAssertNil(weakExpirySentinel)

        // 2. Replacement path: replacing an expired request must release the old request and its watchdog immediately.
        let replaceURL = "https://example.test/abandoned-replace.png"
        let replaceKeyHash = ImageDownloader.cacheKey(for: replaceURL)
        let replaceLoader = SelectiveDropImageLoader(dropFirst: 1)
        let recoveredImage = makeSolidImage(color: .systemGreen)
        let receivedRecovered = LockedFlag()
        weak var weakReplacedSentinel: DeallocSentinel?
        do {
            let sentinel = DeallocSentinel()
            weakReplacedSentinel = sentinel
            store.loadImage(
                urlString: replaceURL,
                keyHash: replaceKeyHash,
                loader: replaceLoader,
                waiterID: UUID(),
                now: 100,
                inFlightTimeout: 30
            ) { outcome in
                _ = sentinel
                if case .success(let image, _, _) = outcome, image === recoveredImage {
                    receivedRecovered.set()
                }
            }
        }

        store.loadImage(
            urlString: replaceURL,
            keyHash: replaceKeyHash,
            loader: replaceLoader,
            waiterID: UUID(),
            now: 131,
            inFlightTimeout: 30
        ) { _ in }
        replaceLoader.completeFirst(with: .success(recoveredImage))

        XCTAssertTrue(receivedRecovered.value)
        XCTAssertNil(weakReplacedSentinel)
    }
}
