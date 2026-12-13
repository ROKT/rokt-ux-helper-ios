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

        let rendered = try view.inspect().find(Base64Image.self).actualView().base64Image
        XCTAssertEqual(rendered.size, CGSize(width: 2, height: 2))

        let darkRendered = try view.environment(\.colorScheme, .dark)
            .inspect()
            .find(Base64Image.self)
            .actualView()
            .base64Image
        XCTAssertEqual(darkRendered.size, CGSize(width: 3, height: 3))
    }
}
