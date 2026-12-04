import CoreGraphics

/// Where the pointer HUD goes, in Cocoa screen coordinates (y points up).
public enum HUDPlacement {
    /// Below and to the right of the pointer; flips to the left or above when it would leave
    /// `visibleFrame`, then clamps into the frame. When the HUD is larger than the frame, the
    /// minimum edge wins.
    public static func origin(
        size: CGSize, mouse: CGPoint, visibleFrame: CGRect, offset: CGFloat = 16, margin: CGFloat = 8
    ) -> CGPoint {
        var x = mouse.x + offset
        var y = mouse.y - offset - size.height
        if x > visibleFrame.maxX - margin - size.width {
            x = mouse.x - offset - size.width
        }
        if y < visibleFrame.minY + margin {
            y = mouse.y + offset
        }
        x = max(visibleFrame.minX + margin, min(x, visibleFrame.maxX - margin - size.width))
        y = max(visibleFrame.minY + margin, min(y, visibleFrame.maxY - margin - size.height))
        return CGPoint(x: x, y: y)
    }
}
