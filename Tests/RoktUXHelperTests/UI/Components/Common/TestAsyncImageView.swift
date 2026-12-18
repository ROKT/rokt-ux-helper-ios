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

    func test_undecodableBase64PayloadWithinSizeLimit_withImageLoader_fallsBackToExternalAsyncImage() throws {
        let uri = "data:image/png;base64,not*valid*base64"
        let loader = SpyImageLoader()
        let view = sut(uri, imageLoader: loader)

        XCTAssertTrue(view.isURLBase64Image)
        XCTAssertNil(view.decodedBase64Image)
        XCTAssertNoThrow(try view.inspect().find(ExternalAsyncImage.self))
        XCTAssertFalse(loader.requestedURLs.isEmpty)
        XCTAssertEqual(Set(loader.requestedURLs), [uri])
    }

    func test_undecodableBase64PayloadWithinSizeLimit_withoutImageLoader_isRejected() {
        let view = sut("data:image/png;base64,not*valid*base64")

        XCTAssertTrue(view.isURLBase64Image)
        XCTAssertNil(view.decodedBase64Image)
        XCTAssertThrowsError(try view.inspect().find(Base64Image.self))
        XCTAssertThrowsError(try view.inspect().find(ExternalAsyncImage.self))
        XCTAssertThrowsError(try view.inspect().find(BoundedRemoteAsyncImage.self))
    }

    func test_svgDataURIWithinSizeLimit_withImageLoader_fallsBackToExternalAsyncImage() throws {
        let svgURI = "data:image/svg+xml;base64,PHN2Zz48L3N2Zz4="
        let loader = SpyImageLoader()
        let view = sut(svgURI, imageLoader: loader)

        XCTAssertTrue(view.isURLBase64Image)
        XCTAssertNil(view.decodedBase64Image)
        XCTAssertNoThrow(try view.inspect().find(ExternalAsyncImage.self))
        XCTAssertFalse(loader.requestedURLs.isEmpty)
        XCTAssertEqual(Set(loader.requestedURLs), [svgURI])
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
            XCTAssertFalse(loader.requestedURLs.isEmpty)
            XCTAssertEqual(Set(loader.requestedURLs), [svgURI])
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
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        let lightPNG = try XCTUnwrap(
            UIGraphicsImageRenderer(size: CGSize(width: 2, height: 2), format: format).image { ctx in
                UIColor.white.setFill()
                ctx.fill(CGRect(x: 0, y: 0, width: 2, height: 2))
            }.pngData()
        ).base64EncodedString()
        let darkPNG = try XCTUnwrap(
            UIGraphicsImageRenderer(size: CGSize(width: 3, height: 3), format: format).image { ctx in
                UIColor.black.setFill()
                ctx.fill(CGRect(x: 0, y: 0, width: 3, height: 3))
            }.pngData()
        ).base64EncodedString()

        let view = AsyncImageView(
            imageUrl: ThemeUrl(light: "data:image/png;base64,\(lightPNG)",
                               dark: "data:image/png;base64,\(darkPNG)"),
            scale: nil,
            alt: nil,
            imageLoader: nil,
            isImageValid: .constant(true)
        )

        XCTAssertFalse(view.hasDecodedLightBase64)
        XCTAssertFalse(view.hasDecodedDarkBase64)

        let rendered = try view.inspect().find(Base64Image.self).actualView().base64Image
        XCTAssertEqual(rendered.size, CGSize(width: 2, height: 2))
        XCTAssertTrue(view.hasDecodedLightBase64)
        XCTAssertFalse(view.hasDecodedDarkBase64)

        let darkRendered = try view.environment(\.colorScheme, .dark)
            .inspect()
            .find(Base64Image.self)
            .actualView()
            .base64Image
        XCTAssertEqual(darkRendered.size, CGSize(width: 3, height: 3))
        XCTAssertTrue(view.hasDecodedDarkBase64)
    }
}
