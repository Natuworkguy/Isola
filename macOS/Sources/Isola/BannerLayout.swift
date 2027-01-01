import Foundation

/// Shared measurements for compact banners. The two hardware-notch ears have
/// the same width, with a reserved camera gap. Away from a notch the entire
/// icon/title/detail row is one centered group, not a pair of edge anchors.
enum BannerLayout {
    static let statusMargin: CGFloat = 12
    static let statusIcon: CGFloat = 20
    static let statusGap: CGFloat = 7
    static let detailGap: CGFloat = 12

    static func statusSides(_ words: (left: CGFloat, right: CGFloat), notch: Bool) -> (left: CGFloat, right: CGFloat) {
        if notch {
            let sidePadding = statusMargin * 2
            return words.right == 0
                ? (statusIcon + sidePadding, words.left + sidePadding)
                : (statusIcon + statusGap + words.left + sidePadding, words.right + sidePadding)
        }
        return (statusMargin + statusIcon + statusGap + words.left,
                statusMargin + (words.right > 0 ? detailGap + words.right : 0))
    }

    static func earWidth(total: CGFloat, notchGap: CGFloat) -> CGFloat {
        max(0, (total - notchGap) / 2)
    }
}
