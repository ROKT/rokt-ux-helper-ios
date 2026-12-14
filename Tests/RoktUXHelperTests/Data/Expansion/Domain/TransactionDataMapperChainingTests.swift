import XCTest
@testable import RoktUXHelper

final class TransactionDataMapperChainingTests: XCTestCase {

    // Regression: when a prior mapper (catalog/creative) resolves a placeholder to "",
    // the chained transaction mapper must treat that as a real prior mapping result —
    // not as "no mapping yet" — so the empty resolution is preserved instead of
    // reintroducing raw placeholders for the orphan-finalize pass to zero the line.

    func test_basicText_currentTemplateText_returnsRawValueBeforeAnyMapperRuns() {
        let raw = "%^DATA.catalogItem.title^%"
        let model = BasicTextViewModel(
            value: raw,
            defaultStyle: nil,
            pressedStyle: nil,
            hoveredStyle: nil,
            disabledStyle: nil,
            layoutState: nil,
            diagnosticService: nil
        )

        XCTAssertEqual(model.currentTemplateText, raw)
    }

    func test_basicText_currentTemplateText_preservesEmptyMapperResolution() {
        let model = BasicTextViewModel(
            value: "%^DATA.catalogItem.title^%",
            defaultStyle: nil,
            pressedStyle: nil,
            hoveredStyle: nil,
            disabledStyle: nil,
            layoutState: nil,
            diagnosticService: nil
        )

        // Simulate a prior mapper resolving the placeholder to an empty string
        // (e.g. catalog data legitimately has an empty title field).
        model.updateDataBinding(dataBinding: .value(""))

        XCTAssertEqual(model.currentTemplateText, "",
                       "Empty post-mapper output must be preserved, not reverted to the raw template")
    }

    func test_richText_currentTemplateText_returnsRawValueBeforeAnyMapperRuns() {
        let raw = "%^DATA.catalogItem.title^%"
        let model = RichTextViewModel(
            value: raw,
            defaultStyle: nil,
            linkStyle: nil,
            openLinks: nil,
            layoutState: nil,
            eventService: nil
        )

        XCTAssertEqual(model.currentTemplateText, raw)
    }

    func test_richText_currentTemplateText_preservesEmptyMapperResolution() {
        let model = RichTextViewModel(
            value: "%^DATA.catalogItem.title^%",
            defaultStyle: nil,
            linkStyle: nil,
            openLinks: nil,
            layoutState: nil,
            eventService: nil
        )

        model.updateDataBinding(dataBinding: .value(""))

        XCTAssertEqual(model.currentTemplateText, "",
                       "Empty post-mapper output must be preserved, not reverted to the raw template")
    }

    func test_basicText_singlePassResolution_doesNotReexpandResolvedPlaceholder() {
        let txData = TransactionData(
            shippingAddress: nil,
            billingAddress: nil,
            paymentType: nil,
            supportedPaymentMethods: nil,
            isPartnerManagedPurchase: false,
            partnerPaymentReference: nil,
            confirmationRef: nil,
            metadata: ["first": "%^DATA.transactionData.metadata.second^%", "second": "EXPANDED"]
        )
        let mapper = TransactionDataMapper(extractor: StubTransactionExtractor { chain in
            chain.contains("first") ? "%^DATA.transactionData.metadata.second^%" : "EXPANDED"
        })
        let model = BasicTextViewModel(
            value: "%^DATA.transactionData.metadata.first^% %^DATA.transactionData.metadata.second^%",
            defaultStyle: nil,
            pressedStyle: nil,
            hoveredStyle: nil,
            disabledStyle: nil,
            layoutState: nil,
            diagnosticService: nil
        )

        mapper.map(consumer: .basicText(model), context: txData)
        XCTAssertEqual(model.currentTemplateText, "%^DATA.transactionData.metadata.second^% EXPANDED")
    }

    func test_basicText_exceedingPlaceholderCountCap_keepsResolvedPrefix() {
        let txData = TransactionData(
            shippingAddress: nil,
            billingAddress: nil,
            paymentType: nil,
            supportedPaymentMethods: nil,
            isPartnerManagedPurchase: false,
            partnerPaymentReference: nil,
            confirmationRef: nil,
            metadata: ["k": "v"]
        )
        let mapper = TransactionDataMapper(extractor: StubTransactionExtractor { _ in "v" })
        let template = Array(
            repeating: "%^DATA.transactionData.metadata.k^%",
            count: BNFExpansionLimits.maxPlaceholderCount + 1
        ).joined(separator: " ")
        let model = BasicTextViewModel(
            value: template,
            defaultStyle: nil,
            pressedStyle: nil,
            hoveredStyle: nil,
            disabledStyle: nil,
            layoutState: nil,
            diagnosticService: nil
        )

        mapper.map(consumer: .basicText(model), context: txData)
        XCTAssertEqual(
            model.currentTemplateText,
            Array(repeating: "v", count: BNFExpansionLimits.maxPlaceholderCount).joined(separator: " ") + " "
        )
    }

    func test_basicText_exceedingExpandedLengthCap_truncatesToCap() {
        let txData = TransactionData(
            shippingAddress: nil,
            billingAddress: nil,
            paymentType: nil,
            supportedPaymentMethods: nil,
            isPartnerManagedPurchase: false,
            partnerPaymentReference: nil,
            confirmationRef: nil,
            metadata: ["k": "v"]
        )
        let largeValue = String(repeating: "a", count: BNFExpansionLimits.maxExpandedLength + 1)
        let mapper = TransactionDataMapper(extractor: StubTransactionExtractor { _ in largeValue })
        let model = BasicTextViewModel(
            value: "%^DATA.transactionData.metadata.k^%",
            defaultStyle: nil,
            pressedStyle: nil,
            hoveredStyle: nil,
            disabledStyle: nil,
            layoutState: nil,
            diagnosticService: nil
        )

        mapper.map(consumer: .basicText(model), context: txData)
        XCTAssertEqual(model.currentTemplateText, String(repeating: "a", count: BNFExpansionLimits.maxExpandedLength))
    }

    func test_basicText_forwardsPlacementBudgetMaxLengthToExtractor() {
        let txData = TransactionData(
            shippingAddress: nil,
            billingAddress: nil,
            paymentType: nil,
            supportedPaymentMethods: nil,
            isPartnerManagedPurchase: false,
            partnerPaymentReference: nil,
            confirmationRef: nil,
            metadata: ["k": "v"]
        )
        var recordedMaxLength: Int?
        let extractor = RecordingMaxLengthTransactionExtractor { maxLength in
            recordedMaxLength = maxLength
            return "v"
        }
        let template = "%^DATA.transactionData.metadata.k^%"
        let mapper = TransactionDataMapper(extractor: extractor)
        let model = BasicTextViewModel(
            value: template,
            defaultStyle: nil,
            pressedStyle: nil,
            hoveredStyle: nil,
            disabledStyle: nil,
            layoutState: nil,
            diagnosticService: nil,
            textBudget: BNFPlacementTextBudget(limit: 10)
        )

        mapper.map(consumer: .basicText(model), context: txData)
        XCTAssertEqual(recordedMaxLength, template.utf16.count + 10)
    }

    func test_transactionDataExtractor_collectionFields_doNotStringifyCollections() throws {
        let txData = TransactionData(
            shippingAddress: nil,
            billingAddress: nil,
            paymentType: "card",
            supportedPaymentMethods: [PaymentMethod(type: .card), PaymentMethod(type: .applePay)],
            isPartnerManagedPurchase: true,
            partnerPaymentReference: nil,
            confirmationRef: nil,
            metadata: ["a": "alpha", "b": "beta"]
        )
        let extractor = TransactionDataExtractor()

        XCTAssertEqual(
            try extractor.extractDataRepresentedBy(
                String.self,
                propertyChain: "DATA.transactionData.metadata",
                responseKey: nil,
                from: txData
            ),
            .value("")
        )
        XCTAssertEqual(
            try extractor.extractDataRepresentedBy(
                String.self,
                propertyChain: "DATA.transactionData.metadata | fallback",
                responseKey: nil,
                from: txData
            ),
            .value("fallback")
        )
        XCTAssertEqual(
            try extractor.extractDataRepresentedBy(
                String.self,
                propertyChain: "DATA.transactionData.supportedPaymentMethods",
                responseKey: nil,
                from: txData
            ),
            .value("")
        )
        XCTAssertEqual(
            try extractor.extractDataRepresentedBy(
                String.self,
                propertyChain: "DATA.transactionData.supportedPaymentMethods | fallback",
                responseKey: nil,
                from: txData
            ),
            .value("fallback")
        )
        XCTAssertEqual(
            try extractor.extractDataRepresentedBy(
                String.self,
                propertyChain: "DATA.transactionData.metadata | DATA.transactionData.confirmationRef",
                responseKey: nil,
                from: txData
            ),
            .value("")
        )
        XCTAssertEqual(
            try extractor.extractDataRepresentedBy(
                String.self,
                propertyChain: "DATA.transactionData.metadata:sliceText[Chars,4]",
                responseKey: nil,
                from: txData
            ),
            .value("")
        )
        XCTAssertEqual(
            try extractor.extractDataRepresentedBy(
                String.self,
                propertyChain: "DATA.transactionData.metadata:sliceText[Chars,4] | fallback",
                responseKey: nil,
                from: txData
            ),
            .value("fallback")
        )
        XCTAssertEqual(
            try extractor.extractDataRepresentedBy(
                String.self,
                propertyChain: "DATA.transactionData.isPartnerManagedPurchase",
                responseKey: nil,
                from: txData
            ),
            .value("true")
        )
    }

    func test_scalarCoercion_neverCallsDescriptionOnCustomStringConvertibleNonScalars() {
        struct FailingDescription: CustomStringConvertible {
            var description: String {
                XCTFail("PlaceholderScalarCoercion must not invoke CustomStringConvertible.description")
                return "unexpected"
            }
        }

        XCTAssertNil(PlaceholderScalarCoercion.stringValue(from: FailingDescription()))
        XCTAssertNil(PlaceholderScalarCoercion.stringValue(from: [FailingDescription()]))
        XCTAssertNil(PlaceholderScalarCoercion.stringValue(from: ["k": FailingDescription()]))
        XCTAssertNil(PlaceholderScalarCoercion.stringValue(from: ["k": "v"]))
        XCTAssertNil(PlaceholderScalarCoercion.stringValue(from: ["a", "b"]))
        XCTAssertNil(PlaceholderScalarCoercion.stringValue(from: Set(["a", "b"])))
        XCTAssertEqual(PlaceholderScalarCoercion.stringValue(from: "scalar"), "scalar")
        XCTAssertEqual(PlaceholderScalarCoercion.stringValue(from: true), "true")
        XCTAssertEqual(PlaceholderScalarCoercion.stringValue(from: 42), "42")
    }

    func test_basicText_slicedCollectionBesideScalar_preservesScalarSubstitution() {
        let txData = TransactionData(
            shippingAddress: nil,
            billingAddress: nil,
            paymentType: "card",
            supportedPaymentMethods: [PaymentMethod(type: .card)],
            isPartnerManagedPurchase: false,
            partnerPaymentReference: nil,
            confirmationRef: nil,
            metadata: ["k1": "value-one", "k2": "value-two"]
        )
        let mapper = TransactionDataMapper()
        let model = BasicTextViewModel(
            value: "%^DATA.transactionData.metadata:sliceText[Chars,4]^%-%^DATA.transactionData.paymentType^%",
            defaultStyle: nil,
            pressedStyle: nil,
            hoveredStyle: nil,
            disabledStyle: nil,
            layoutState: nil,
            diagnosticService: nil
        )

        mapper.map(consumer: .basicText(model), context: txData)
        XCTAssertEqual(model.currentTemplateText, "-card")
    }
}

private struct RecordingMaxLengthTransactionExtractor: DataExtracting {
    typealias MappingSource = TransactionData
    let resolver: (Int) -> String

    func extractDataRepresentedBy<T>(
        _ type: T.Type,
        propertyChain: String,
        responseKey: String?,
        from data: TransactionData?
    ) throws -> DataBinding<T> {
        .value(resolver(BNFExpansionLimits.maxExpandedLength) as! T)
    }

    func extractDataRepresentedBy<T>(
        _ type: T.Type,
        propertyChain: String,
        responseKey: String?,
        from data: TransactionData?,
        maxExpandedLength: Int
    ) throws -> DataBinding<T> {
        .value(resolver(maxExpandedLength) as! T)
    }
}

private struct StubTransactionExtractor: DataExtracting {
    typealias MappingSource = TransactionData
    let resolver: (String) -> String

    func extractDataRepresentedBy<T>(
        _ type: T.Type,
        propertyChain: String,
        responseKey: String?,
        from data: TransactionData?
    ) throws -> DataBinding<T> {
        .value(resolver(propertyChain) as! T)
    }
}
