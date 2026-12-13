import Foundation

/// Share exact pane bounds with the floating editor so it follows its target
/// through a resize, stack or three-page arrangement.
struct SplitGeometry {
    let vertical: Bool
    let available: CGFloat
    let leading: CGFloat
    let divider: CGRect
    let frames: [UUID: CGRect]

    init(_ split: BrowserSplit, size: CGSize, gap: CGFloat) {
        let w = size.width, h = size.height
        vertical = split.stacked || w < 560 + gap
        available = max(1, (vertical ? h : w) - gap)
        let column = vertical && split.thirdTabID != nil && w < 560 + gap
        let minimum = min(column ? max(1, (available - gap) / 3) : available / 2, vertical ? 160 : 280)
        let tail = column ? 2 * minimum + gap : minimum
        leading = max(0, min(available - tail, max(minimum, available * split.leadingFraction)))
        let offset = leading + gap
        let first = CGRect(x: 0, y: 0, width: vertical ? w : leading, height: vertical ? leading : h)
        divider = vertical ? CGRect(x: 0, y: leading, width: w, height: gap)
                           : CGRect(x: leading, y: 0, width: gap, height: h)
        let second = vertical ? CGRect(x: 0, y: offset, width: w, height: max(0, h - offset))
                              : CGRect(x: offset, y: 0, width: max(0, w - offset), height: h)
        var panes = [split.leftTabID: first, split.rightTabID: second]
        if let third = split.thirdTabID {
            let across = vertical && !column
            let length = max(0, ((across ? second.width : second.height) - gap) / 2)
            let a = CGRect(origin: second.origin, size: CGSize(width: across ? length : second.width,
                                                               height: across ? second.height : length))
            panes[split.rightTabID] = a
            panes[third] = a.offsetBy(dx: across ? length + gap : 0, dy: across ? 0 : length + gap)
        }
        frames = panes
    }
}
