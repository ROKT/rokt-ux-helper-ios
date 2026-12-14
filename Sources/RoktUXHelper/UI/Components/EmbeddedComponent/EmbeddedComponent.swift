import SwiftUI

@available(iOS 15, *)
struct EmbeddedComponent: View {

    @SwiftUI.Environment(\.colorScheme) var colorScheme
    @SwiftUI.Environment(\.embeddedSlotClipBounds) private var hostSlotClipBounds
    @StateObject var globalScreenSize = GlobalScreenSize()

    @StateObject private var viewModel: EmbeddedComponentViewModel
    @State private var availableWidth: CGFloat?
    @State private var availableHeight: CGFloat?
    @State private var slotClipBounds: CGRect?

    init(
        layout: LayoutSchemaViewModel,
        layoutState: LayoutState?,
        eventService: EventServicing?,
        onLoad: (() -> Void)?,
        onSizeChange: ((CGFloat) -> Void)?
    ) {
        self._viewModel = .init(
            wrappedValue: .init(
                layout: layout,
                layoutState: layoutState,
                eventService: eventService,
                onLoad: onLoad,
                onSizeChange: onSizeChange
            )
        )
    }

    var body: some View {
        VStack {
            LayoutSchemaComponent(config: ComponentConfig(parent: .column, position: nil),
                                  layout: viewModel.layout,
                                  parentWidth: $availableWidth,
                                  parentHeight: $availableHeight,
                                  styleState: .constant(.default))
                .environment(\.useContentHeightForPercentages, true)
                .environment(\.containerHeightFollowsContent, true)
        }
        .frame(maxWidth: .infinity)
        .readSize { size in
            availableWidth = size.width
            availableHeight = size.height

            notifyHeightChanged(size.height)
            // 0 at the start
            globalScreenSize.width = size.width
            globalScreenSize.height = size.height
        }
        .onFirstTouch {
            viewModel.onFirstTouch()
        }
        .clipped()
        .contentShape(Rectangle())
        .readGlobalFrame { slotClipBounds = $0 }
        .onLoad {
            viewModel.onLoad()
        }
        .onChange(of: colorScheme) { newColor in
            viewModel.updateColorScheme(newColor)
        }
        .environment(\.embeddedSlotClipBounds, effectiveSlotClipBounds)
        .environmentObject(globalScreenSize)
    }

    private var effectiveSlotClipBounds: CGRect? {
        switch (hostSlotClipBounds, slotClipBounds) {
        case let (host?, own?):
            return host.intersection(own)
        case let (host?, nil):
            return host
        case let (nil, own?):
            return own
        case (nil, nil):
            return nil
        }
    }

    func notifyHeightChanged(_ newHeight: CGFloat) {
        viewModel.updateHeight(newHeight)
    }
}
