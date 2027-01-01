import Foundation

func check(_ condition: @autoclosure () -> Bool, _ failure: String) {
    guard condition() else { fatalError(failure) }
}

let plain = BannerLayout.statusSides((left: 90, right: 0), notch: false)
check(plain.left + plain.right == 141, "Caps Lock icon/title and symmetric margins")
let detail = BannerLayout.statusSides((left: 70, right: 24), notch: false)
check(detail.left + detail.right == 157, "Charging with percentage uses the detail gap")

// Short title, two-sided status, and maximum permitted title/detail sizes.
for words in [(left: CGFloat(90), right: CGFloat(0)),
              (left: CGFloat(70), right: CGFloat(24)),
              (left: CGFloat(170), right: CGFloat(130))] {
    let sides = BannerLayout.statusSides(words, notch: true)
    let notch: CGFloat = 180
    let width = notch + 2 * max(sides.left, sides.right)
    let ear = BannerLayout.earWidth(total: width, notchGap: notch)
    check(ear >= sides.left && ear >= sides.right, "Both content groups fit")
    check(2 * ear + notch == width, "Camera gap remains centered and empty")
    let wider = BannerLayout.earWidth(total: width + 100, notchGap: notch)
    check(wider == ear + 50, "Wider island adds equal room to both ears")
}
check(BannerLayout.earWidth(total: 50, notchGap: 180) == 0, "Never create negative widths")
print("Banner compact layout measurements passed")
