import Foundation
import DcuiSchema
import SwiftUI

@available(iOS 15, *)
class DataImageCarouselViewModel: Hashable, Identifiable, ObservableObject, ScreenSizeAdaptive {
    enum Transition {
        case slideInOut(Double)
        case fadeInOut(Double)
    }

    private static let minimumAutoAdvanceDurationMs: Int32 = 500

    let id: UUID = UUID()
    let key: String
    let images: [CreativeImage]
    let duration: Int32
    let stylingProperties: [BasicStateStylingBlock<DataImageCarouselStyles>]?
    let transition: Transition

    weak var layoutState: (any LayoutStateRepresenting)?

    @Published var currentProgress: Int = 1
    @Published var pageIndex: Int = 0

    private(set) var timer: Timer?

    let indicatorViewModel: ImageCarouselIndicatorViewModel?

    var imageLoader: RoktUXImageLoader? {
        layoutState?.imageLoader
    }

    var defaultStyle: [DataImageCarouselStyles]? {
        stylingProperties?.map(\.default)
    }

    init(key: String,
         images: [CreativeImage],
         duration: Int32,
         ownStyle: [BasicStateStylingBlock<DataImageCarouselStyles>]?,
         indicatorViewModel: ImageCarouselIndicatorViewModel?,
         layoutState: (any LayoutStateRepresenting)?,
         transition: Transition) {
        self.key = key
        self.images = images
        self.duration = Self.normalizedDuration(duration)
        stylingProperties = ownStyle
        self.indicatorViewModel = indicatorViewModel
        self.layoutState = layoutState
        self.transition = transition
    }

    deinit {
        timer?.invalidate()
        layoutState?.releaseAutoAdvanceSlot(for: id)
    }

    // Counts appearances, so a delayed stop can tell the carousel has come back since it left.
    private var appearances = 0
    private var isAppeared = false
    private var isOfferCurrentlyVisible = true
    private var hasPublishedInitialSlide = false
    private var isWaitingForAutoAdvanceSlot = false
    private(set) var suppressSlideAnimation = false

    static func normalizedDuration(_ duration: Int32) -> Int32 {
        duration > 0 ? max(duration, minimumAutoAdvanceDurationMs) : 0
    }

    func onAppear(isVisible: Bool = true) {
        appearances += 1
        isAppeared = true
        isOfferCurrentlyVisible = isVisible
        hasPublishedInitialSlide = false
        isWaitingForAutoAdvanceSlot = false
        guard images.count > 1 && duration > 0 else { return }
        if !isVisible {
            timer?.invalidate()
            timer = nil
            layoutState?.releaseAutoAdvanceSlot(for: id)
            return
        }
        _ = startAutoAdvanceIfPermitted(expectedAppearances: appearances)
    }

    func setOfferVisibility(_ isVisible: Bool) {
        guard isAppeared, isVisible != isOfferCurrentlyVisible else { return }
        isOfferCurrentlyVisible = isVisible
        appearances += 1
        isWaitingForAutoAdvanceSlot = false
        guard images.count > 1 && duration > 0 else { return }
        if isVisible {
            _ = startAutoAdvanceIfPermitted(expectedAppearances: appearances)
        } else {
            timer?.invalidate()
            timer = nil
            layoutState?.releaseAutoAdvanceSlot(for: id)
        }
    }

    @discardableResult
    private func startAutoAdvanceIfPermitted(expectedAppearances: Int) -> Bool {
        guard isAppeared,
              isOfferCurrentlyVisible,
              appearances == expectedAppearances,
              images.count > 1 && duration > 0
        else {
            return false
        }
        let acquired = layoutState?.acquireAutoAdvanceSlot(for: id) { [weak self] in
            self?.startAutoAdvanceIfPermitted(expectedAppearances: expectedAppearances) ?? false
        } ?? true
        guard acquired else {
            hasPublishedInitialSlide = false
            isWaitingForAutoAdvanceSlot = true
            suppressSlideAnimation = true
            pageIndex = 0
            currentProgress = 1
            // Re-publish after Distributions initialize customStateMap during initial mount.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
                guard let self,
                      isAppeared,
                      isOfferCurrentlyVisible,
                      isWaitingForAutoAdvanceSlot,
                      appearances == expectedAppearances
                else { return }
                currentProgress = 1
            }
            return false
        }
        isWaitingForAutoAdvanceSlot = false
        if !hasPublishedInitialSlide || currentProgress == 0 {
            /// currentProgress = 0 is needed to reset the customStateMap image carousel position to 0
            /// so views can render its initial state without animations
            suppressSlideAnimation = true
            currentProgress = 0
            pageIndex = 0
            /// short delay needed for views to render initial state without animations
            /// and for customStateMap to be initialized in Distributions
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
                guard let self,
                      isAppeared,
                      isOfferCurrentlyVisible,
                      appearances == expectedAppearances
                else { return }
                hasPublishedInitialSlide = true
                currentProgress = 1
                scheduleAutoAdvanceTimer()
            }
        } else {
            scheduleAutoAdvanceTimer()
        }
        return true
    }

    private func scheduleAutoAdvanceTimer() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: TimeInterval(duration)/1000.0, repeats: true) { [weak self] timer in
            guard let self, timer.isValid else { return }
            incrementStateMap()
        }
    }

    func onDisappear() {
        isAppeared = false
        isOfferCurrentlyVisible = false
        isWaitingForAutoAdvanceSlot = false
        let appearancesAtDisappear = appearances
        /// short delay incase appear and disappear are called the same time in landscape
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            // Skip the stop if the carousel appeared again meanwhile; it would cancel the restarted timer.
            guard let self, appearances == appearancesAtDisappear else { return }
            timer?.invalidate()
            timer = nil
            layoutState?.releaseAutoAdvanceSlot(for: id)
        }
    }

    func requiresIndicator(_ colorScheme: ColorScheme) -> Bool {
        images.filter {
            ($0.light?.isEmpty == false && colorScheme == .light) ||
            ($0.dark?.isEmpty == false && colorScheme == .dark)
        }.count > 1
    }

    private func incrementStateMap() {
        suppressSlideAnimation = false
        currentProgress = max((currentProgress + 1) % (images.count + 1), 1)
        // Follow progress so the slide page stays in step after the carousel restarts.
        pageIndex = currentProgress - 1
    }
}
