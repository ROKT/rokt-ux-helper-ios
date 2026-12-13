import SwiftUI
import DcuiSchema

@available(iOS 15, *)
extension View {
    /// Reports this view's own size without contributing a preference, so nested readers
    /// stay independent -- a scrollable container inside another one measures only itself.
    func readFrameSize(onChange: @escaping (CGSize) -> Void) -> some View {
        background(
            GeometryReader { geometryProxy in
                Color.clear
                    .onAppear { onChange(geometryProxy.size.precised()) }
                    .onChange(of: geometryProxy.size.precised()) { onChange($0) }
            }
        )
    }

    func readGlobalFrame(onChange: @escaping (CGRect) -> Void) -> some View {
        background(
            GeometryReader { geometryProxy in
                let frame = geometryProxy.frame(in: .global)
                Color.clear
                    .onAppear { onChange(frame) }
                    .onChange(of: frame) { onChange($0) }
            }
        )
    }

    func readSize(spacing: SpacingStylingProperties? = nil, onChange: ((CGSize) -> Void)?) -> some View {
        background(
            GeometryReader { geometryProxy in
                Color.clear
                    .preference(key: SizePreferenceKey.self, value: geometryProxy.size.precised())
            }
        )
        .onPreferenceChange(SizePreferenceKey.self) { value in
            var newSize = CGSize(width: value.width, height: value.height)

            if let padding = spacing?.padding {
                let paddingFrame = FrameAlignmentProperty.getFrameAlignment(padding)
                newSize.width = newSize.width - paddingFrame.left - paddingFrame.right
                newSize.height = newSize.height - paddingFrame.top - paddingFrame.bottom
            }

            if let margin = spacing?.margin {
                let marginFrame = FrameAlignmentProperty.getFrameAlignment(margin)
                newSize.width = newSize.width - marginFrame.left - marginFrame.right
                newSize.height = newSize.height - marginFrame.top - marginFrame.bottom
            }

            DispatchQueue.main.async {
                onChange?(newSize)
            }
        }
    }

    func readSize(
        weightProperties: WeightModifier.Properties? = nil,
        onChange: ((CGSizeWithMax, Alignment) -> Void)?
    ) -> some View {
        background(
            GeometryReader { geometryProxy in
                Color.clear
                    .preference(key: SizePreferenceKey.self, value: geometryProxy.size.precised())
            }
        )
        .onPreferenceChange(SizePreferenceKey.self) { value in
            var newSizeWithMax = CGSizeWithMax(size: CGSize(width: value.width, height: value.height))
            var alignment = Alignment.center // SwiftUI default frame alignment

            if let weightProperties {
                let weight = WeightModifier(props: weightProperties)
                newSizeWithMax.maxWidth = weight.frameMaxWidth
                newSizeWithMax.maxHeight = weight.frameMaxHeight
                alignment = weight.alignment
            }

            DispatchQueue.main.async {
                onChange?(newSizeWithMax, alignment)
            }
        }
    }

    // Ensure continuous visibility above threshold for the full time window,
    // cancel when dropping below threshold, and trigger once per offer.
    func onBecomingViewed(
        currentOffer: Int? = nil,
        visibilityFrameReportDepth: Int = 1,
        execute: ((_ visibilityInfo: ComponentVisibilityInfo) -> Void)?
    ) -> some View {
        modifier(
            BecomingViewedModifier(
                currentOffer: currentOffer,
                visibilityFrameReportDepth: visibilityFrameReportDepth,
                execute: execute
            )
        )
    }

    func reportRenderedVisibilityFrameIfNeeded(_ shouldReport: Bool) -> some View {
        background {
            if shouldReport {
                GeometryReader { proxy in
                    Color.clear.preference(
                        key: RenderedVisibilityFrameKey.self,
                        value: proxy.frame(in: .global)
                    )
                }
            }
        }
    }

    @ViewBuilder func `ifLet`<Content: View, T>(
        _ optional: T?,
        transform: (Self, T) -> Content
    ) -> some View {
        if let optional {
            transform(self, optional)
        } else {
            self
        }
    }

    @ViewBuilder func clipToBounds(_ shouldClip: Bool, borderRadius: Float?) -> some View {
        if shouldClip {
            clipShape(RoundedRectangle(cornerRadius: CGFloat(borderRadius ?? 0)))
        } else {
            self
        }
    }
}

private struct SizePreferenceKey: PreferenceKey {
    static var defaultValue: CGSize = .zero
    static func reduce(value: inout CGSize, nextValue: () -> CGSize) {}
}

@available(iOS 15, *)
struct CGSizeWithMax {
    let size: CGSize
    var maxWidth: CGFloat?
    var maxHeight: CGFloat?
}

class ComponentVisibilityInfo {
    let isVisible: Bool
    let isObscured: Bool
    let incorrectlySized: Bool

    init(isVisible: Bool = false, isObscured: Bool = false, incorrectlySized: Bool = false) {
        self.isVisible = isVisible
        self.isObscured = isObscured
        self.incorrectlySized = incorrectlySized
    }

    var isInViewAndCorrectSize: Bool {
        return isVisible && !isObscured && !incorrectlySized
    }
}

private struct EmbeddedSlotClipBoundsKey: EnvironmentKey {
    static let defaultValue: CGRect? = nil
}

private struct VisibilityFrameReportDepthKey: EnvironmentKey {
    static let defaultValue: Int = 0
}

private struct RenderedVisibilityFrameKey: PreferenceKey {
    static var defaultValue: CGRect?
    static func reduce(value: inout CGRect?, nextValue: () -> CGRect?) {
        if value == nil {
            value = nextValue()
        }
    }
}

extension EnvironmentValues {
    var embeddedSlotClipBounds: CGRect? {
        get { self[EmbeddedSlotClipBoundsKey.self] }
        set { self[EmbeddedSlotClipBoundsKey.self] = newValue }
    }

    var visibilityFrameReportDepth: Int {
        get { self[VisibilityFrameReportDepthKey.self] }
        set { self[VisibilityFrameReportDepthKey.self] = newValue }
    }
}

// MARK: - Internal visibility tracking

private struct VisibilityMetrics: Equatable {
    let intersectPercent: CGFloat
    let screenIntersectPercent: CGFloat
}

@available(iOS 15, *)
private struct BecomingViewedModifier: ViewModifier {
    let currentOffer: Int?
    let visibilityFrameReportDepth: Int
    let execute: ((_ visibilityInfo: ComponentVisibilityInfo) -> Void)?

    @SwiftUI.Environment(\.embeddedSlotClipBounds) private var embeddedSlotClipBounds
    @State private var renderedVisibilityFrame: CGRect?
    @State private var visibilityTimer: Timer?
    @State private var lastTriggeredOffer: Int?
    @State private var latestIntersectPercent: CGFloat = 0
    @State private var latestScreenIntersectPercent: CGFloat = 0
    @State private var latestProxySize: CGSize = .zero

    func body(content: Content) -> some View {
        let isEmbedded = embeddedSlotClipBounds != nil
        content
            .environment(\.visibilityFrameReportDepth, isEmbedded ? visibilityFrameReportDepth : 0)
            .onPreferenceChange(RenderedVisibilityFrameKey.self) { frame in
                renderedVisibilityFrame = frame
            }
            .background(
                GeometryReader { proxy in
                    let wrapperFrame = proxy.frame(in: .global)
                    let screenBounds = UIScreen.main.bounds
                    let visibleBounds = screenBounds
                        .clippedVisibilityBounds(slotBounds: embeddedSlotClipBounds)
                    let targetFrame = isEmbedded
                        ? (renderedVisibilityFrame ?? wrapperFrame)
                        : wrapperFrame
                    let intersectPercent = visibleBounds.intersectPercent(of: targetFrame)
                    let screenIntersectPercent = screenBounds.intersectPercent(of: wrapperFrame)
                    let metrics = VisibilityMetrics(
                        intersectPercent: intersectPercent,
                        screenIntersectPercent: screenIntersectPercent
                    )
                    let proxySize = targetFrame.size
                    Color.clear
                        .onAppear {
                            handleVisibilityChange(metrics: metrics, proxySize: proxySize)
                        }
                        .onChange(of: metrics) { newValue in
                            handleVisibilityChange(metrics: newValue, proxySize: proxySize)
                        }
                        .onChange(of: currentOffer) { _ in
                            // Reset once per offer gate and cancel any pending timer when the offer changes
                            cancelTimer()
                            lastTriggeredOffer = nil
                            handleVisibilityChange(metrics: metrics, proxySize: proxySize)
                        }
                        .onDisappear { cancelTimer() }
                }
            )
    }

    private func handleVisibilityChange(metrics: VisibilityMetrics, proxySize: CGSize) {
        latestIntersectPercent = metrics.intersectPercent
        latestScreenIntersectPercent = metrics.screenIntersectPercent
        latestProxySize = proxySize
        let aboveThreshold = metrics.intersectPercent > 0.5

        if aboveThreshold {
            guard shouldTriggerForCurrentOffer() else { return }

            if visibilityTimer == nil {
                visibilityTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: false) { _ in
                    let currentIntersect = latestIntersectPercent
                    let currentScreenIntersect = latestScreenIntersectPercent
                    if currentIntersect > 0.5 {
                        let info = ComponentVisibilityInfo(
                            isVisible: true,
                            isObscured: currentScreenIntersect < 1.0,
                            incorrectlySized: latestProxySize.width <= 0 || latestProxySize.height <= 0
                        )
                        execute?(info)
                        if info.isInViewAndCorrectSize {
                            lastTriggeredOffer = currentOffer
                        }
                    }
                    cancelTimer()
                }
            }
        } else {
            cancelTimer()
        }
    }

    private func cancelTimer() {
        visibilityTimer?.invalidate()
        visibilityTimer = nil
    }

    // To skip multiple executions for the same offer in OneByOne distribution
    private func shouldTriggerForCurrentOffer() -> Bool {
        guard let offer = currentOffer else { return true }
        return lastTriggeredOffer != offer
    }
}
