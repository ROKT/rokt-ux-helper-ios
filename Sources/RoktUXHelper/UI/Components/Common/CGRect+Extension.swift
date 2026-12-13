import SwiftUI

@available(iOS 15, *)
extension CGRect {
    func intersectPercent(_ geoProxy: GeometryProxy) -> CGFloat {
        intersectPercent(of: geoProxy.frame(in: .global))
    }

    func intersectPercent(of frame: CGRect) -> CGFloat {
        guard intersects(frame) else { return 0 }
        guard frame.width > 0 && frame.height > 0 else { return 0 }
        let intersection = intersection(frame)
        return (intersection.width * intersection.height)/(frame.width * frame.height)
    }

    func intersectPercentWithFrame(_ frame: CGRect) -> CGFloat {
        guard intersects(frame) else { return 0 }
        guard self.width > 0 && self.height > 0 else { return 0 }
        let intersection = intersection(frame)
        return (intersection.width * intersection.height)/(self.width * self.height)
    }

    func clippedVisibilityBounds(slotBounds: CGRect?) -> CGRect {
        guard let slotBounds else { return self }
        return intersection(slotBounds)
    }
}
