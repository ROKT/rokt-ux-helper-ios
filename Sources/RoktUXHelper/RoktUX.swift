import UIKit
import SwiftUI
import Combine
import DcuiSchema

/// An object that is responsible for handling UX events and loading user experience layouts provided by Rokt.
public class RoktUX: UXEventsDelegate {
    /**
     * Get the Rokt SDK configuration. Data to be included in the Rokt API request.
     */
    public static var integrationInfo: RoktIntegrationInfo { RoktIntegrationInfo.shared }

    /// Sets the log level for RoktUXHelper console output.
    /// - Parameter logLevel: The minimum log level to display. Default is `.none`.
    public static func setLogLevel(_ logLevel: RoktUXLogLevel) {
        RoktUXLogger.shared.logLevel = logLevel
    }

    internal var onRoktEvent: ((RoktUXEvent) -> Void)?
    private var eventServices: [String: EventService] = [:]
    /// Session identifier for the current `loadLayout` on this instance.
    /// Scoped here (not on the shared logger) so concurrent `RoktUX` instances
    /// do not overwrite each other's correlation id.
    var sessionId: String?

    public init() {}

    /**
     Loads and displays the layout based on the given experience response and configuration.
     
     - Parameters:
       - experienceResponse: The response string containing the experience data.
       - layoutLoaders: A dictionary mapping layout element selectors to their loaders.
       - config: Configuration for the RoktUX.
       - onRoktUXEvent: Closure to handle RoktUX events.
       - onRoktPlatformEvent: Closure to handle platform events. Platform events are an essential part of integration and it has to be sent to Rokt via your backend.
        For ease of use, platformEvent is defined as [String: Any]
       - onEmbeddedSizeChange: Closure to handle changes in embedded layout size.
     */
    public func loadLayout(
        experienceResponse: String,
        layoutLoaders: [String: LayoutLoader?]? = nil,
        config: RoktUXConfig? = nil,
        onRoktUXEvent: @escaping (RoktUXEvent) -> Void,
        onRoktPlatformEvent: @escaping ([String: Any]) -> Void,
        onEmbeddedSizeChange: @escaping (String, CGFloat) -> Void
    ) {
        if let configLogLevel = config?.logLevel, configLogLevel != .none {
            RoktUXLogger.shared.logLevel = configLogLevel
        }
        sessionId = nil
        RoktUXLogger.shared.verbose("loadLayout called with S2S integration type", sessionId: sessionId)
        let integrationType: HelperIntegrationType = .s2s
        let processor = EventProcessor(integrationType: integrationType, onRoktPlatformEvent: onRoktPlatformEvent)
        do {
            let layoutPage = try initiatePageModel(integrationType: integrationType,
                                                   startDate: Date(),
                                                   experienceResponse: experienceResponse,
                                                   processor: processor)

            if let layoutPlugins = layoutPage.layoutPlugins, !layoutPlugins.isEmpty {
                let boundedPlugins = cappedLayoutPlugins(layoutPlugins)
                RoktUXLogger.shared.info(
                    "Processing \(boundedPlugins.count) layout plugin(s)",
                    sessionId: sessionId
                )
                let textBudget = makeResponseTextBudget()
                for layoutPlugin in boundedPlugins {
                    let layoutLoader = layoutLoaders?.first { $0.key == layoutPlugin.targetElementSelector }?
                        .value
                    displayLayout(
                        page: layoutPage,
                        layoutPlugin: layoutPlugin,
                        startDate: Date(),
                        responseReceivedDate: layoutPage.responseReceivedDate,
                        layoutLoader: layoutLoader,
                        config: config,
                        textBudget: textBudget,
                        onLoad: {},
                        onUnload: {},
                        onEmbeddedSizeChange: onEmbeddedSizeChange,
                        onRoktUXEvent: onRoktUXEvent,
                        processor: processor
                    )
                }
            } else {
                handleNoOffers(sessionId: layoutPage.sessionId,
                               processor: processor,
                               onRoktUXEvent: onRoktUXEvent)
            }
        } catch RoktUXError.loadLayoutEmpty(let sessionId) {
            handleNoOffers(sessionId: sessionId,
                           processor: processor,
                           onRoktUXEvent: onRoktUXEvent)
        } catch {
            handleInvalidResponse(error: error,
                                  processor: processor,
                                  onRoktUXEvent: onRoktUXEvent)
        }
    }

    /**
     Loads and displays the layout based on the given experience response and configuration with additional parameters.
     
     - Parameters:
       - startDate: The start date for the process. Default is current date.
       - experienceResponse: The response string containing the experience data.
       - layoutPluginViewStates: Plugin view states ([RoktPluginViewState]) to be restored.
       - defaultLayoutLoader: Default loader for the layout.
       - layoutLoaders: A dictionary mapping layout element selectors to their loaders.
       - config: Configuration for the RoktUX.
       - onLoad: Closure to handle the loading process.
       - onUnload: Closure to handle the unloading process.
       - onEmbeddedSizeChange: Closure to handle changes in embedded layout size.
       - onRoktUXEvent: Closure to handle RoktUX events.
       - onRoktPlatformEvent: Closure to handle platform events. Platform events are an essential part of integration and it has to be sent to Rokt via your backend.
            For ease of use, platformEvent is defined as [String: Any]
       - onPluginViewStateChange: Closure to handle changes to the RoktPluginViewState.
     */
    public func loadLayout(
        startDate: Date = Date(),
        experienceResponse: String,
        layoutPluginViewStates: [RoktPluginViewState]? = nil,
        defaultLayoutLoader: LayoutLoader? = nil,
        layoutLoaders: [String: LayoutLoader?]? = nil,
        config: RoktUXConfig? = nil,
        onLoad: @escaping (() -> Void),
        onUnload: @escaping (() -> Void),
        onEmbeddedSizeChange: @escaping (String, CGFloat) -> Void,
        onRoktUXEvent: @escaping (RoktUXEvent) -> Void,
        onRoktPlatformEvent: @escaping ([String: Any]) -> Void,
        onPluginViewStateChange: @escaping (RoktPluginViewState) -> Void
    ) {
        if let configLogLevel = config?.logLevel, configLogLevel != .none {
            RoktUXLogger.shared.logLevel = configLogLevel
        }
        sessionId = nil
        RoktUXLogger.shared.verbose("loadLayout called with SDK integration type", sessionId: sessionId)
        let integrationType: HelperIntegrationType = .sdk
        let processor = EventProcessor(integrationType: integrationType,
                                       onRoktPlatformEvent: onRoktPlatformEvent)
        do {
            let layoutPage = try initiatePageModel(integrationType: integrationType,
                                                   startDate: startDate,
                                                   experienceResponse: experienceResponse,
                                                   processor: processor)

            displayLayoutPlugins(
                page: layoutPage,
                startDate: startDate,
                layoutPluginViewStates: layoutPluginViewStates,
                defaultLayoutLoader: defaultLayoutLoader,
                layoutLoaders: layoutLoaders,
                config: config,
                onLoad: onLoad,
                onUnload: onUnload,
                onEmbeddedSizeChange: onEmbeddedSizeChange,
                onRoktUXEvent: onRoktUXEvent,
                onPluginViewStateChange: onPluginViewStateChange,
                processor: processor
            )
        } catch RoktUXError.loadLayoutEmpty(let sessionId) {
            handleNoOffers(sessionId: sessionId,
                           processor: processor,
                           onRoktUXEvent: onRoktUXEvent)
        } catch {
            handleInvalidResponse(error: error,
                                  processor: processor,
                                  onRoktUXEvent: onRoktUXEvent)
        }
    }

    /**
     Parses (and times) an SDK experience response exactly once.

     Use together with ``loadLayout(startDate:pageModel:layoutPluginViewStates:defaultLayoutLoader:layoutLoaders:config:onEmbeddedSizeChange:onRoktUXEvent:onRoktPlatformEvent:onPluginViewStateChange:)``
     to avoid decoding the experience response a second time when rendering.

     > Important: Intended for use by the Rokt mobile SDK. It is `public` only so the SDK
     > can call it across the module boundary; it is not a supported public integration
     > entry point and may change without notice.

     - Parameter experienceResponse: The raw experience response JSON string.
     - Returns: A ``RoktUXParseResult`` containing the session/page identifiers, the decoded
       page model (`nil` when the response has no renderable layouts) and the parse
       start/end timestamps, or `nil` if the response cannot be decoded.
     */
    public static func parseExperience(_ experienceResponse: String) -> RoktUXParseResult? {
        let parseStart = Date()
        guard let response = try? RoktDecoder()
            .decode(SelectResponse.self, experienceResponse)
        else {
            return nil
        }
        // SDK integration semantics: diagnostic events enabled.
        let pageModel = response.getPageModel(useDiagnosticEvents: true)
        let parseEnd = Date()
        return RoktUXParseResult(
            sessionId: response.sessionId,
            pageId: pageModel?.pageId ?? response.pageContext?.pageId,
            response: response,
            pageModel: pageModel,
            parseStart: parseStart,
            parseEnd: parseEnd
        )
    }

    /**
     Loads and displays the layout from a pre-parsed page model, skipping the decode step.

     Use together with ``parseExperience(_:)`` so the experience response is parsed exactly once.
     Page initial events are sent from here so event semantics match the
     `loadLayout(experienceResponse:)` overloads.

     > Important: Intended for use by the Rokt mobile SDK. It is `public` only so the SDK
     > can call it across the module boundary; it is not a supported public integration
     > entry point and may change without notice. Placement load/unload is observed via the
     > `RoktUXEvent` stream (`LayoutInteractive` / `LayoutClosed` / `LayoutCompleted` /
     > `LayoutFailure`), which is why this overload takes no `onLoad`/`onUnload` closures.

     - Parameters:
       - startDate: The start date for the process. Default is current date.
       - pageModel: A page model previously produced by ``parseExperience(_:)``.
       - layoutPluginViewStates: Plugin view states ([RoktPluginViewState]) to be restored.
       - defaultLayoutLoader: Default loader for the layout.
       - layoutLoaders: A dictionary mapping layout element selectors to their loaders.
       - config: Configuration for the RoktUX.
       - onEmbeddedSizeChange: Closure to handle changes in embedded layout size.
       - onRoktUXEvent: Closure to handle RoktUX events.
       - onRoktPlatformEvent: Closure to handle platform events. Platform events are an essential part of integration and it has to be sent to Rokt via your backend.
            For ease of use, platformEvent is defined as [String: Any]
       - onPluginViewStateChange: Closure to handle changes to the RoktPluginViewState.
     */
    public func loadLayout(
        startDate: Date = Date(),
        pageModel: RoktUXPageModel,
        layoutPluginViewStates: [RoktPluginViewState]? = nil,
        defaultLayoutLoader: LayoutLoader? = nil,
        layoutLoaders: [String: LayoutLoader?]? = nil,
        config: RoktUXConfig? = nil,
        onEmbeddedSizeChange: @escaping (String, CGFloat) -> Void,
        onRoktUXEvent: @escaping (RoktUXEvent) -> Void,
        onRoktPlatformEvent: @escaping ([String: Any]) -> Void,
        onPluginViewStateChange: @escaping (RoktPluginViewState) -> Void
    ) {
        if let configLogLevel = config?.logLevel, configLogLevel != .none {
            RoktUXLogger.shared.logLevel = configLogLevel
        }
        sessionId = pageModel.sessionId
        RoktUXLogger.shared.verbose("loadLayout called with pre-parsed page model", sessionId: sessionId)
        let processor = EventProcessor(integrationType: .sdk,
                                       onRoktPlatformEvent: onRoktPlatformEvent)

        reportRejectedPlacements(pageModel.rejectedPlacements,
                                 sessionId: pageModel.sessionId,
                                 processor: processor)

        sendPageIntialEvents(
            pageModel: pageModel,
            startDate: startDate,
            responseReceivedDate: pageModel.responseReceivedDate,
            processor: processor
        )

        // This pre-parsed (SDK-only) overload takes no onLoad/onUnload closures.
        // Placement load/unload is observed by the consumer through the RoktUXEvent
        // stream (LayoutInteractive / LayoutClosed / LayoutCompleted / LayoutFailure),
        // which fire independently of these view-lifecycle hooks. No-ops are passed so
        // the shared rendering path (still used by the string-based overloads) is unchanged.
        displayLayoutPlugins(
            page: pageModel,
            startDate: startDate,
            layoutPluginViewStates: layoutPluginViewStates,
            defaultLayoutLoader: defaultLayoutLoader,
            layoutLoaders: layoutLoaders,
            config: config,
            onLoad: {},
            onUnload: {},
            onEmbeddedSizeChange: onEmbeddedSizeChange,
            onRoktUXEvent: onRoktUXEvent,
            onPluginViewStateChange: onPluginViewStateChange,
            processor: processor
        )
    }

    /**
     Call when instant purchase has succeeded or failed.

     - Parameters:
       - layoutId: layout Id for the relevant displayed catalog item.
       - catalogItemId: Id of the catalog item that was selected.
       - success: whether the purchase succeeded or failed.
     */
    public func instantPurchaseFinalized(layoutId: String, catalogItemId: String, success: Bool) {
        if success {
            eventServices[layoutId]?.cartItemInstantPurchaseSuccess(itemId: catalogItemId)
        } else {
            eventServices[layoutId]?.cartItemInstantPurchaseFailure(itemId: catalogItemId)
        }
    }

    /**
     Call when device pay has succeeded or failed.

     - Parameters:
       - layoutId: layout Id for the relevant displayed catalog item.
       - catalogItemId: Id of the catalog item that was selected.
       - success: whether the purchase succeeded or failed.
     */
    public func devicePayFinalized(layoutId: String, catalogItemId: String, success: Bool) {
        if success {
            eventServices[layoutId]?.cartItemDevicePaySuccess(itemId: catalogItemId)
        } else {
            eventServices[layoutId]?.cartItemDevicePayFailure(itemId: catalogItemId)
        }
    }

    /**
     Call when the user cancels device pay (e.g. dismisses the Stripe payment sheet)
     without completing the purchase. Returns the layout to the product detail state
     without emitting a purchase-failure signal.
     */
    public func devicePayRetry(layoutId: String, catalogItemId: String) {
        eventServices[layoutId]?.cartItemDevicePayRetry(itemId: catalogItemId)
    }

    /**
     Call after `/v1/cart/initialize-purchase` returns to display the confirmation screen
     for a device-pay flow (e.g. PayPal). The catalog-runtime dictionary is published into the
     layout's reactive state and resolved against `%^DATA.catalogRuntime.<key>^%` placeholders.

     - Parameters:
       - layoutId: layout Id for the relevant displayed catalog item.
       - catalogItemId: Id of the catalog item that was selected.
       - catalogRuntimeData: dictionary of pre-formatted runtime values keyed to match
         `%^DATA.catalogRuntime.<key>^%` placeholders in the layout — typically the order
         breakdown (e.g. `["subtotal": "$24.00", "tax": "$1.94", "shipping": "$0.00", "total": "$26.72"]`).
     */
    public func devicePayShowConfirmation(
        layoutId: String,
        catalogItemId: String,
        catalogRuntimeData: [String: String]
    ) {
        eventServices[layoutId]?.cartItemDevicePayPendingConfirmation(
            itemId: catalogItemId,
            catalogRuntimeData: catalogRuntimeData
        )
    }

    /**
     Call when a forward-payment flow has succeeded or failed.

     Must be called on the main queue.

     - Parameters:
       - layoutId: layout Id for the relevant displayed catalog item.
       - catalogItemId: Id of the catalog item that was selected.
       - success: whether the payment succeeded or failed.
       - failureReason: optional; when provided alongside `success: false`, it is emitted on the failure signal. Ignored when `success` is `true`.
     */
    public func forwardPaymentFinalized(
        layoutId: String,
        catalogItemId: String,
        success: Bool,
        failureReason: String? = nil
    ) {
        guard let eventService = eventServices[layoutId] else {
            RoktUXLogger.shared.warning(
                "forwardPaymentFinalized called for unknown layoutId \(layoutId); ignoring",
                sessionId: sessionId
            )
            return
        }
        if success {
            eventService.cartItemForwardPaymentSuccess(itemId: catalogItemId)
        } else {
            eventService.cartItemForwardPaymentFailure(
                itemId: catalogItemId,
                failureReason: failureReason
            )
        }
    }

    private func initiatePageModel(integrationType: HelperIntegrationType = .s2s,
                                   startDate: Date,
                                   experienceResponse: String,
                                   processor: EventProcessing) throws -> RoktUXPageModel {
        // Both integrations decode the one canonical SelectResponse. The historical
        // SDK-vs-S2S event-processing difference is preserved: the v2 response carries
        // no `options`, so diagnostic events are enabled for the SDK path only (matching
        // the previous SDK experience-response behaviour); S2S leaves them off.
        let response = try RoktDecoder()
            .decode(SelectResponse.self, experienceResponse)
        sessionId = response.sessionId
        reportRejectedPlacements(response, processor: processor)
        guard let layoutPage = response.getPageModel(useDiagnosticEvents: integrationType == .sdk) else {
            throw RoktUXError.loadLayoutEmpty(sessionId: response.sessionId)
        }

        sendPageIntialEvents(
            pageModel: layoutPage,
            startDate: startDate,
            responseReceivedDate: Date(),
            processor: processor
        )
        return layoutPage
    }

    /// Displays up to `SelectDecodeLimits.maxPlacementCount` layout plugins on the given page
    /// (SDK integration shape). Shared by `loadLayout(experienceResponse:)` and
    /// `loadLayout(pageModel:)` so the pre-parsed path renders identically without re-decoding.
    private func displayLayoutPlugins(
        page: RoktUXPageModel,
        startDate: Date,
        layoutPluginViewStates: [RoktPluginViewState]?,
        defaultLayoutLoader: LayoutLoader?,
        layoutLoaders: [String: LayoutLoader?]?,
        config: RoktUXConfig?,
        onLoad: @escaping (() -> Void),
        onUnload: @escaping (() -> Void),
        onEmbeddedSizeChange: @escaping (String, CGFloat) -> Void,
        onRoktUXEvent: @escaping (RoktUXEvent) -> Void,
        onPluginViewStateChange: @escaping (RoktPluginViewState) -> Void,
        processor: EventProcessing
    ) {
        if let layoutPlugins = page.layoutPlugins, !layoutPlugins.isEmpty {
            let boundedPlugins = cappedLayoutPlugins(layoutPlugins)
            RoktUXLogger.shared.info(
                "Processing \(boundedPlugins.count) layout plugin(s)",
                sessionId: sessionId
            )
            let textBudget = makeResponseTextBudget()
            for layoutPlugin in boundedPlugins {
                let layoutLoader = defaultLayoutLoader ?? layoutLoaders?
                    .first { $0.key == layoutPlugin.targetElementSelector }?
                    .value
                let layoutPluginViewState = layoutPluginViewStates?
                    .first { viewState in viewState.pluginId == layoutPlugin.pluginId }
                displayLayout(
                    page: page,
                    layoutPlugin: layoutPlugin,
                    layoutPluginViewState: layoutPluginViewState,
                    startDate: startDate,
                    responseReceivedDate: page.responseReceivedDate,
                    layoutLoader: layoutLoader,
                    config: config,
                    textBudget: textBudget,
                    onLoad: onLoad,
                    onUnload: onUnload,
                    onEmbeddedSizeChange: onEmbeddedSizeChange,
                    onRoktUXEvent: onRoktUXEvent,
                    onPluginViewStateChange: onPluginViewStateChange,
                    processor: processor
                )
            }
        } else {
            handleNoOffers(sessionId: page.sessionId,
                           processor: processor,
                           onRoktUXEvent: onRoktUXEvent)
        }
    }

    /// Aggregate generated-text budget shared across all placements in one response.
    /// Internal seam so unit tests can lower the limit deterministically.
    var responseTextBudgetLimit: Int = BNFExpansionLimits.maxResponseExpandedLength

    private func makeResponseTextBudget() -> BNFPlacementTextBudget {
        BNFPlacementTextBudget(limit: max(0, min(responseTextBudgetLimit, BNFExpansionLimits.maxResponseExpandedLength)))
    }

    private func cappedLayoutPlugins(_ layoutPlugins: [LayoutPlugin]) -> ArraySlice<LayoutPlugin> {
        let limit = SelectDecodeLimits.maxPlacementCount
        if layoutPlugins.count > limit {
            RoktUXLogger.shared.warning(
                "Capped layout plugins from \(layoutPlugins.count) to \(limit).",
                sessionId: sessionId
            )
        }
        return layoutPlugins.prefix(limit)
    }

    private func displayLayout(
        page: RoktUXPageModel,
        layoutPlugin: LayoutPlugin,
        layoutPluginViewState: RoktPluginViewState? = nil,
        startDate: Date,
        responseReceivedDate: Date,
        layoutLoader: LayoutLoader?,
        config: RoktUXConfig? = nil,
        textBudget: BNFPlacementTextBudget = BNFPlacementTextBudget(),
        onLoad: @escaping (() -> Void),
        onUnload: @escaping (() -> Void),
        onEmbeddedSizeChange: @escaping (String, CGFloat) -> Void,
        onRoktUXEvent: @escaping (RoktUXEvent) -> Void,
        onPluginViewStateChange: ((RoktPluginViewState) -> Void)? = nil,
        processor: EventProcessing
    ) {
        onRoktEvent = onRoktUXEvent

        if let isPluginDismissed = layoutPluginViewState?.isPluginDismissed,
           isPluginDismissed {
            onPlacementCompleted(layoutPlugin.pluginId)
            onUnload()
            return
        }

        let actionCollection = ActionCollection()

        let catalogItems = layoutPlugin.slots
            .compactMap(\.offer)
            .map(\.catalogItems)
            .compactMap { $0 }
            .flatMap { $0 }
        let layoutState = LayoutState(actionCollection: actionCollection,
                                      config: config,
                                      pluginId: layoutPlugin.pluginId,
                                      initialPluginViewState: layoutPluginViewState,
                                      onPluginViewStateChange: onPluginViewStateChange)

        let eventService = EventService(
            pageId: page.pageId,
            pageInstanceGuid: page.pageInstanceGuid,
            sessionId: page.sessionId,
            pluginInstanceGuid: layoutPlugin.pluginInstanceGuid,
            pluginId: layoutPlugin.pluginId,
            pluginName: layoutPlugin.pluginName,
            startDate: startDate,
            catalogItems: catalogItems,
            uxEventDelegate: self,
            processor: processor,
            responseReceivedDate: responseReceivedDate,
            pluginConfigJWTToken: layoutPlugin.pluginConfigJWTToken,
            useDiagnosticEvents: page.options?.useDiagnosticEvents == true
        )
        eventServices[layoutPlugin.pluginId] = eventService
        layoutState.items[LayoutState.breakPointsSharedKey] = layoutPlugin.breakpoints
        layoutState.items[LayoutState.layoutSettingsKey] = layoutPlugin.settings

        eventService.sendSignalLoadStartEvent()
        layoutState.setLayoutType(.unknown)

        let layoutTransformer = LayoutTransformer(layoutPlugin: layoutPlugin,
                                                  layoutState: layoutState,
                                                  eventService: eventService,
                                                  textBudget: textBudget)
        do {
            if let layoutUIModel = try layoutTransformer.transform() {
                switch layoutUIModel {
                case .overlay(let model):
                    layoutState.setLayoutType(.overlayLayout)

                    showOverlay(placementType: .Overlay,
                                layoutState: layoutState,
                                eventService: eventService,
                                onLoad: onLoad,
                                onUnload: onUnload) {_ in
                        OverlayComponent(model: model)
                            .customColorMode(colorMode: config?.colorMode)
                    }
                case .bottomSheet(let model):
                    layoutState.setLayoutType(.bottomSheetLayout)

                    let bottomSheetHeightDimension = model.defaultStyle?.first?.dimension?.height

                    if bottomSheetHeightDimension == nil || bottomSheetHeightDimension == .fit(.wrapContent),
                       #available(iOS 16.0, *) {
                        showOverlay(placementType: .BottomSheet(.dynamic),
                                    bottomSheetUIModel: model,
                                    layoutState: layoutState,
                                    eventService: eventService,
                                    onLoad: onLoad,
                                    onUnload: onUnload) { onSizeChange in
                            ResizableBottomSheetComponent(model: model,
                                                          onSizeChange: onSizeChange)
                            .customColorMode(colorMode: config?.colorMode)
                        }
                    } else {
                        showOverlay(placementType: .BottomSheet(.fixed),
                                    bottomSheetUIModel: model,
                                    layoutState: layoutState,
                                    eventService: eventService,
                                    onLoad: onLoad,
                                    onUnload: onUnload) { _ in
                            BottomSheetComponent(model: model)
                                .customColorMode(colorMode: config?.colorMode)
                        }
                    }
                default:
                    layoutState.setLayoutType(.embeddedLayout)

                    showEmbedded(
                        layoutLoader: layoutLoader,
                        layoutState: layoutState,
                        layoutPlugin: layoutPlugin,
                        layoutUIModel: layoutUIModel,
                        config: config,
                        eventService: eventService,
                        onLoad: onLoad,
                        onUnload: onUnload,
                        onEmbeddedSizeChange: onEmbeddedSizeChange
                    )

                }
            }
            eventService.sendEventsOnTransformerSuccess()
        } catch LayoutTransformerError.InvalidColor(color: let color) {
            // invalid color error
            eventService.sendDiagnostics(message: kValidationErrorCode,
                                         callStack: kColorInvalid + color)
            RoktUXLogger.shared.error(
                "Layout rendering failed: invalid color in schema (\(color)). "
                    + "This is a layout configuration issue, not a missing offer.",
                sessionId: page.sessionId
            )
            onRoktUXEvent(RoktUXEvent.LayoutFailure(layoutId: layoutPlugin.pluginId,
                                                    sessionId: page.sessionId,
                                                    reason: .invalidSchema))
        } catch {
            // generic validation error
            eventService.sendDiagnostics(message: kValidationErrorCode,
                                         callStack: kLayoutInvalid)
            RoktUXLogger.shared.error(
                "Layout rendering failed: invalid layout schema. "
                    + "This is a layout configuration issue, not a missing offer.",
                sessionId: page.sessionId
            )
            onRoktUXEvent(RoktUXEvent.LayoutFailure(layoutId: layoutPlugin.pluginId,
                                                    sessionId: page.sessionId,
                                                    reason: .invalidSchema))
        }
    }

    private func showEmbedded(
        layoutLoader: LayoutLoader?,
        layoutState: LayoutState,
        layoutPlugin: LayoutPlugin,
        layoutUIModel: LayoutSchemaViewModel,
        config: RoktUXConfig?,
        eventService: EventDiagnosticServicing?,
        onLoad: @escaping (() -> Void),
        onUnload: @escaping (() -> Void),
        onEmbeddedSizeChange: @escaping (String, CGFloat) -> Void
    ) {
        DispatchQueue.main.async { [weak layoutLoader] in
            if let targetElement = layoutPlugin.targetElementSelector {
                if let layoutLoader {

                    let onSizeChange = { [weak layoutLoader] (size: CGFloat) in
                        // A non-finite height raises an exception in UIKit, which stops the app.
                        guard size.isFinite else { return }
                        // Round once here so the height applied to the embedded view's own
                        // constraint and the height published to the host are always identical.
                        // A host that constrains the view to the published height would otherwise
                        // conflict with our constraint by a sub-point amount.
                        let height = ceil(size)
                        layoutLoader?.updateEmbeddedSize(height)
                        onEmbeddedSizeChange(targetElement, height)
                    }

                    layoutLoader.load(onSizeChanged: onSizeChange,
                                      injectedView: {
                        EmbeddedComponent(
                            layout: layoutUIModel,
                            layoutState: layoutState,
                            eventService: eventService,
                            onLoad: onLoad,
                            onSizeChange: onSizeChange
                        )
                        .customColorMode(colorMode: config?.colorMode)
                    })
                    layoutState.actionCollection[.close] = { [weak layoutLoader, weak layoutState] _ in
                        layoutLoader?.closeEmbedded()
                        onUnload()
                        layoutState?.capturePluginViewState(offerIndex: nil, dismiss: true)
                    }
                } else {
                    eventService?.sendDiagnostics(message: kAPIExecuteErrorCode,
                                                  callStack: kEmbeddedLayoutDoesntExistMessage
                                                    + targetElement + kLocationDoesNotExist)
                    RoktUXLogger.shared.error(
                        "Layout rendering failed: no LayoutLoader for embedded target '\(targetElement)'. "
                            + "Check that the host app registers a placeholder for this selector.",
                        sessionId: (eventService as? EventService)?.sessionId ?? self.sessionId
                    )
                    onUnload()
                    self.onRoktEvent?(RoktUXEvent.LayoutFailure(
                        layoutId: layoutPlugin.pluginId,
                        sessionId: (eventService as? EventService)?.sessionId ?? self.sessionId,
                        reason: .missingEmbeddedTarget
                    ))
                }
            }
        }
    }

    // MARK: - Overlay presentation

    /// Bounds how long overlay and bottom sheet presentation waits for the host UI to become ready.
    var overlayMaxPresenterRetries = 12
    var overlayPresenterRetryDelay: TimeInterval = 0.25
    var overlayPresenterRetryTimeout: TimeInterval = 3

    /// Seams that keep presenter resolution and retry timing deterministic in unit tests.
    var topViewControllerProvider: (() -> UIViewController?)?
    var scheduleOverlayRetry: ((TimeInterval, @escaping () -> Void) -> Void)?
    var overlayPresentationTimeProvider: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
    enum OverlayPresentationDeferral {
        case notNeeded
        case registered
        case rejected
    }
    var deferOverlayPresentation: ((UIViewController, @escaping () -> Void) -> OverlayPresentationDeferral)?

    private func showOverlay<Content: View>(placementType: PlacementType?,
                                            bottomSheetUIModel: BottomSheetViewModel? = nil,
                                            layoutState: LayoutState,
                                            eventService: EventService?,
                                            onLoad: @escaping (() -> Void),
                                            onUnload: @escaping (() -> Void),
                                            @ViewBuilder builder: @escaping (((CGFloat) -> Void)?) -> Content) {
        let presentationDeadline = overlayPresentationTimeProvider() + overlayPresenterRetryTimeout
        DispatchQueue.main.async {
            self.attemptOverlayPresentation(eventService: eventService,
                                            onUnload: onUnload,
                                            presentationDeadline: presentationDeadline,
                                            present: { viewController in
                viewController.present(placementType: placementType,
                                       bottomSheetUIModel: bottomSheetUIModel,
                                       layoutState: layoutState,
                                       eventService: eventService,
                                       onLoad: onLoad,
                                       onUnLoad: onUnload,
                                       builder: builder)
            })
        }
    }

    /// Resolves the presenter while independently bounding transition and presenter retries.
    func attemptOverlayPresentation(eventService: EventService?,
                                    onUnload: @escaping () -> Void,
                                    transitionAttempt: Int = 0,
                                    presenterRetryCount: Int = 0,
                                    presentationDeadline: TimeInterval? = nil,
                                    present: @escaping (UIViewController) -> Void) {
        let presentationDeadline = presentationDeadline
            ?? overlayPresentationTimeProvider() + overlayPresenterRetryTimeout

        guard overlayPresentationTimeProvider() < presentationDeadline else {
            failOverlayPresentation(eventService: eventService,
                                    onUnload: onUnload,
                                    presenterRetryCount: presenterRetryCount)
            return
        }

        let sessionId = eventService?.sessionId ?? self.sessionId
        let resolveTopVC = topViewControllerProvider ?? { [weak self] in
            self?.getTopViewController(logFailures: false)
        }
        let schedule = scheduleOverlayRetry ?? { delay, work in
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
        }
        let deferPresentation = deferOverlayPresentation ?? { viewController, completion in
            guard let transitionCoordinator = viewController.transitionCoordinator else { return .notNeeded }
            let didRegister = transitionCoordinator.animate(alongsideTransition: nil) { _ in completion() }
            return didRegister ? .registered : .rejected
        }

        if let viewController = resolveTopVC() {
            if transitionAttempt < 3 {
                var didContinuePresentation = false
                let continuePresentation = {
                    guard !didContinuePresentation else { return }
                    didContinuePresentation = true
                    self.attemptOverlayPresentation(eventService: eventService,
                                                    onUnload: onUnload,
                                                    transitionAttempt: transitionAttempt + 1,
                                                    presenterRetryCount: presenterRetryCount,
                                                    presentationDeadline: presentationDeadline,
                                                    present: present)
                }
                switch deferPresentation(viewController, continuePresentation) {
                case .notNeeded:
                    break
                case .registered:
                    return
                case .rejected:
                    continuePresentation()
                    return
                }
            }
            present(viewController)
        } else if presenterRetryCount < overlayMaxPresenterRetries {
            RoktUXLogger.shared.debug(
                "Overlay presenter not ready "
                    + "(retry \(presenterRetryCount + 1)/\(overlayMaxPresenterRetries)); retrying.",
                sessionId: sessionId
            )
            schedule(overlayPresenterRetryDelay) {
                self.attemptOverlayPresentation(eventService: eventService,
                                                onUnload: onUnload,
                                                transitionAttempt: transitionAttempt,
                                                presenterRetryCount: presenterRetryCount + 1,
                                                presentationDeadline: presentationDeadline,
                                                present: present)
            }
        } else {
            failOverlayPresentation(eventService: eventService,
                                    onUnload: onUnload,
                                    presenterRetryCount: presenterRetryCount)
        }
    }

    private func failOverlayPresentation(eventService: EventService?,
                                         onUnload: @escaping () -> Void,
                                         presenterRetryCount: Int) {
        let sessionId = eventService?.sessionId ?? self.sessionId
        RoktUXLogger.shared.error(
            "Layout rendering failed: overlay was not presented because no suitable top view "
                + "controller became available within the retry window.",
            sessionId: sessionId
        )
        eventService?.sendDiagnostics(
            message: kAPIExecuteErrorCode,
            callStack: kOverlayNotPresentedMessage + " after \(presenterRetryCount) retries",
            severity: .error
        )
        onUnload()
        onRoktEvent?(
            RoktUXEvent.LayoutFailure(
                layoutId: eventService?.pluginId,
                sessionId: sessionId,
                reason: .presentationFailed
            )
        )
    }

    private func getTopViewController(logFailures: Bool = true) -> UIViewController? {
        let keyWindow = RoktUXPresentationResolver.keyWindow()

        return RoktUXPresentationResolver.stableTopViewController(
            startingAt: keyWindow?.rootViewController,
            logFailures: logFailures
        )
    }

    private func sendPageIntialEvents(
        pageModel: RoktUXPageModel,
        startDate: Date,
        responseReceivedDate: Date,
        processor: EventProcessing
    ) {
        processor.handle(
            event: RoktEventRequest(
                sessionId: pageModel.sessionId,
                eventType: RoktUXEventType.SignalInitialize,
                parentGuid: pageModel.pageInstanceGuid,
                eventTime: startDate,
                jwtToken: pageModel.token
            )
        )
        processor.handle(
            event: RoktEventRequest(
                sessionId: pageModel.sessionId,
                eventType: RoktUXEventType.SignalLoadStart,
                parentGuid: pageModel.pageInstanceGuid,
                eventTime: startDate,
                jwtToken: pageModel.token
            )
        )
        processor.handle(
            event: RoktEventRequest(
                sessionId: pageModel.sessionId,
                eventType: RoktUXEventType.SignalLoadComplete,
                parentGuid: pageModel.pageInstanceGuid,
                eventTime: responseReceivedDate,
                jwtToken: pageModel.token
            )
        )
    }

    /// Reports any placements skipped during ``parseExperience(_:)`` for exceeding a size limit.
    ///
    /// ``loadLayout(startDate:pageModel:layoutPluginViewStates:defaultLayoutLoader:layoutLoaders:config:onEmbeddedSizeChange:onRoktUXEvent:onRoktPlatformEvent:onPluginViewStateChange:)``
    /// reports these automatically when rendering a non-nil ``RoktUXParseResult/pageModel``.
    /// Call this method when `pageModel` is `nil` and rejected-placement warnings should still
    /// be forwarded to platform events.
    public func reportRejectedPlacements(
        from parseResult: RoktUXParseResult,
        onRoktPlatformEvent: @escaping ([String: Any]) -> Void
    ) {
        guard !parseResult.response.rejectedPlacements.isEmpty else { return }
        let processor = EventProcessor(integrationType: .sdk,
                                       onRoktPlatformEvent: onRoktPlatformEvent)
        reportRejectedPlacements(parseResult.response, processor: processor)
    }

    static let maxReportedRejectedPlacements = 5

    /// Reports placements the decoder skipped for exceeding a size limit, bounded per response
    /// so a response with many oversized placements cannot flood diagnostics.
    func reportRejectedPlacements(_ response: SelectResponse, processor: EventProcessing) {
        reportRejectedPlacements(response.rejectedPlacements, sessionId: response.sessionId, processor: processor)
    }

    func reportRejectedPlacements(
        _ rejections: [SelectDecodeLimits.Exceeded],
        sessionId: String,
        processor: EventProcessing
    ) {
        guard !rejections.isEmpty else { return }
        let limit = Self.maxReportedRejectedPlacements
        let individualCount = rejections.count > limit ? max(limit - 1, 0) : rejections.count
        for rejection in rejections.prefix(individualCount) {
            sendDiagnostics(sessionId: sessionId,
                            code: kValidationErrorCode,
                            callStack: "Skipped oversized placement: \(rejection)",
                            severity: .warning,
                            processor: processor)
        }
        let remaining = rejections.dropFirst(individualCount)
        guard !remaining.isEmpty else { return }

        let unknownTailLimit = remaining.compactMap { rejection -> Int? in
            if case .placements(let maxPlacements, nil) = rejection {
                return maxPlacements
            }
            return nil
        }.first
        let knownRemaining = remaining.compactMap(\.skippedPlacementCount).reduce(0, +)
        let callStack: String
        if let unknownTailLimit {
            if knownRemaining > 0 {
                let noun = knownRemaining == 1 ? "placement" : "placements"
                callStack = "Skipped \(knownRemaining) additional oversized \(noun) "
                    + "plus trailing placements past the \(unknownTailLimit)-placement limit"
            } else {
                callStack = "Skipped additional trailing placements past the \(unknownTailLimit)-placement limit"
            }
        } else if rejections.contains(where: { $0.skippedPlacementCount == nil }) {
            let noun = knownRemaining == 1 ? "placement" : "placements"
            callStack = "Skipped \(knownRemaining) additional oversized \(noun)"
        } else {
            let totalSkipped = rejections.compactMap(\.skippedPlacementCount).reduce(0, +)
            let noun = knownRemaining == 1 ? "placement" : "placements"
            callStack = "Skipped \(knownRemaining) additional oversized \(noun) (\(totalSkipped) total)"
        }
        sendDiagnostics(
            sessionId: sessionId,
            code: kValidationErrorCode,
            callStack: callStack,
            severity: .warning,
            processor: processor
        )
    }

    private func sendDiagnostics(sessionId: String? = nil,
                                 code: String?,
                                 callStack: String?,
                                 severity: Severity = .error,
                                 processor: EventProcessing) {
        processor.handle(
            event: RoktEventRequest(
                sessionId: sessionId ?? "",
                eventType: .SignalSdkDiagnostic,
                parentGuid: "",
                eventData: [
                    kErrorCode: code ?? "",
                    kErrorStackTrace: callStack ?? "",
                    kErrorSeverity: severity.rawValue
                ],
                jwtToken: ""
            )
        )
    }

    func onOfferEngagement(_ pluginId: String) {
        onRoktEvent?(RoktUXEvent.OfferEngagement(layoutId: pluginId))
    }

    func onFirstPositiveEngagement(
        sessionId: String,
        pluginInstanceGuid: String,
        jwtToken: String,
        layoutId: String
    ) {
        onRoktEvent?(
            .FirstPositiveEngagement(
                sessionId: sessionId,
                pageInstanceGuid: pluginInstanceGuid,
                jwtToken: jwtToken,
                layoutId: layoutId
            )
        )
    }

    func onPositiveEngagement(_ layoutId: String) {
        onRoktEvent?(RoktUXEvent.PositiveEngagement(layoutId: layoutId))
    }

    func onPlacementInteractive(_ layoutId: String) {
        onRoktEvent?(RoktUXEvent.LayoutInteractive(layoutId: layoutId))
    }

    func onPlacementReady(_ layoutId: String) {
        onRoktEvent?(RoktUXEvent.LayoutReady(layoutId: layoutId))
    }

    func onPlacementClosed(_ layoutId: String) {
        onRoktEvent?(RoktUXEvent.LayoutClosed(layoutId: layoutId))
    }

    func onPlacementCompleted(_ layoutId: String) {
        onRoktEvent?(RoktUXEvent.LayoutCompleted(layoutId: layoutId))
    }

    func onPlacementFailure(_ layoutId: String) {
        onRoktEvent?(
            RoktUXEvent.LayoutFailure(
                layoutId: layoutId,
                sessionId: eventServices[layoutId]?.sessionId ?? sessionId,
                reason: .invalidSchema
            )
        )
    }

    private func handleNoOffers(
        sessionId: String,
        processor: EventProcessing,
        onRoktUXEvent: (RoktUXEvent) -> Void
    ) {
        self.sessionId = sessionId
        sendDiagnostics(sessionId: sessionId,
                        code: kAPIExecuteErrorCode,
                        callStack: kEmptyResponse,
                        severity: .info,
                        processor: processor)
        RoktUXLogger.shared.verbose(
            "The offers request succeeded but no offer was returned. "
                + "Please let your account manager know your session ID.",
            sessionId: sessionId
        )
        onRoktUXEvent(
            RoktUXEvent.LayoutFailure(
                layoutId: nil,
                sessionId: sessionId,
                reason: .noOffers
            )
        )
    }

    private func handleInvalidResponse(
        error: Error,
        processor: EventProcessing,
        onRoktUXEvent: (RoktUXEvent) -> Void
    ) {
        sendDiagnostics(sessionId: sessionId,
                        code: kValidationErrorCode,
                        callStack: error.localizedDescription,
                        processor: processor)
        RoktUXLogger.shared.error(
            "Failed to parse experience response. The response could not be decoded or mapped.",
            error: error,
            sessionId: sessionId
        )
        onRoktUXEvent(
            RoktUXEvent.LayoutFailure(
                layoutId: nil,
                sessionId: sessionId,
                reason: .invalidResponse
            )
        )
    }

    func openURL(url: String,
                 id: String,
                 layoutId: String,
                 type: RoktUXOpenURLType,
                 onClose: @escaping (String) -> Void,
                 onError: @escaping (String, Error?) -> Void) {
        onRoktEvent?(RoktUXEvent.OpenUrl(url: url, id: id, layoutId: layoutId, type: type, onClose: onClose, onError: onError))
    }

    func onCartItemInstantPurchase(_ layoutId: String, catalogItem: CatalogItem) {
        onRoktEvent?(RoktUXEvent.CartItemInstantPurchase(
            layoutId: layoutId,
            name: catalogItem.title,
            cartItemId: catalogItem.cartItemId,
            catalogItemId: catalogItem.catalogItemId,
            currency: catalogItem.currency,
            description: catalogItem.description,
            linkedProductId: catalogItem.linkedProductId,
            providerData: catalogItem.providerData,
            quantity: 1,
            totalPrice: catalogItem.price,
            unitPrice: catalogItem.price
        ))
    }

    func onCartItemDevicePay(
        _ layoutId: String,
        catalogItem: CatalogItem,
        paymentProvider: PaymentProvider,
        transactionData: TransactionData?
    ) {
        onRoktEvent?(RoktUXEvent.CartItemDevicePay(
            layoutId: layoutId,
            name: catalogItem.title,
            cartItemId: catalogItem.cartItemId,
            catalogItemId: catalogItem.catalogItemId,
            currency: catalogItem.currency,
            description: catalogItem.description,
            linkedProductId: catalogItem.linkedProductId,
            providerData: catalogItem.providerData,
            quantity: 1,
            totalPrice: catalogItem.price,
            unitPrice: catalogItem.price,
            paymentProvider: paymentProvider,
            transactionData: transactionData
        ))
    }

    func onCartItemForwardPayment(
        _ layoutId: String,
        catalogItem: CatalogItem,
        transactionData: TransactionData?
    ) {
        onRoktEvent?(RoktUXEvent.CartItemForwardPayment(
            layoutId: layoutId,
            name: catalogItem.title,
            cartItemId: catalogItem.cartItemId,
            catalogItemId: catalogItem.catalogItemId,
            currency: catalogItem.currency,
            description: catalogItem.description,
            linkedProductId: catalogItem.linkedProductId,
            providerData: catalogItem.providerData,
            quantity: 1,
            totalPrice: catalogItem.price,
            unitPrice: catalogItem.price,
            transactionData: transactionData
        ))
    }
}
