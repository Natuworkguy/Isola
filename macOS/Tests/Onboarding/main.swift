import AppKit
import SwiftUI

// Snapshot the same native SwiftUI pages that Onboarding.show() hosts, without completing the tour,
// starting playback or asking for permissions. The runner stores these PNGs for visual review.
@MainActor
func smoke() throws {
    _ = NSApplication.shared
    let directory = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "/tmp/isola-onboarding")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    for step in 0..<6 {
        let content = OnboardingView(startAt: step) { fatalError("Snapshot must not finish the tour") }
            .environment(\.colorScheme, .dark)
        let renderer = ImageRenderer(content: content)
        renderer.proposedSize = ProposedViewSize(width: 860, height: 580)
        renderer.scale = 1
        guard let image = renderer.cgImage, image.width == 860, image.height == 580 else {
            fatalError("Step \(step + 1) must draw at the actual welcome window size")
        }
        let bitmap = NSBitmapImageRep(cgImage: image)
        // Reject a blank or uniformly filled page, not just a successful compilation.
        var light = 0
        var dark = 0
        for y in stride(from: 0, to: image.height, by: 4) {
            for x in stride(from: 0, to: image.width, by: 4) {
                guard let color = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) else { continue }
                let value = max(color.redComponent, color.greenComponent, color.blueComponent)
                if value > 0.65 { light += 1 }
                if value < 0.1 { dark += 1 }
            }
        }
        guard light > 100, dark > 5000, let png = bitmap.representation(using: .png, properties: [:]) else {
            fatalError("Step \(step + 1) must show light content on a dark surface (\(light), \(dark))")
        }
        try png.write(to: directory.appendingPathComponent("Step-\(step + 1).png"))
        print("Welcome step \(step + 1): 860 × 580, dark canvas with visible content")
    }
}

try MainActor.assumeIsolated { try smoke() }
