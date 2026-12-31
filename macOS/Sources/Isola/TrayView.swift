import QuickLookThumbnailing
import SwiftUI
import UniformTypeIdentifiers

struct TrayView: View {
    @ObservedObject var tray: FileTray
    @EnvironmentObject var state: AppState

    var body: some View {
        VStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: AppState.innerRadius, style: .continuous)
                    .fill(state.isDropTargeted ? Color.accentColor.opacity(0.35) : Color.islandFill)
                    .animation(.easeOut(duration: 0.15), value: state.isDropTargeted)

                if tray.items.isEmpty {
                    VStack(spacing: 6) {
                        Image(systemName: "arrow.down.doc").font(.system(size: 26))
                        Text("Drop files here").font(.system(size: 14, weight: .semibold))
                        Text("Drag them back out whenever you need them.")
                            .font(.system(size: 11))
                            .foregroundStyle(Color.islandSecondary)
                    }
                    .foregroundStyle(.white.opacity(0.8))
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 12) {
                            ForEach(tray.items) { item in
                                TrayTile(item: item, tray: tray)
                            }
                        }
                        .padding(12)
                    }
                }
            }
            .frame(maxHeight: .infinity)
            .onDrop(of: FileActions.droppable, isTargeted: $state.isDropTargeted) { providers in
                tray.handleDrop(providers)
            }

            HStack {
                if let message = tray.statusMessage {
                    Text(message).font(.system(size: 11)).foregroundStyle(Color.islandSecondary)
                }
                Spacer()
                if !tray.items.isEmpty {
                    pill("AirDrop", "dot.radiowaves.left.and.right") { FileActions.airDrop(tray.items.map(\.url)) }
                    ShareLink(items: tray.items.map(\.url)) {
                        pillLabel("Share", "square.and.arrow.up")
                    }
                    .buttonStyle(.press)
                    Menu {
                        if tray.hasImages {
                            Button("Shrink Images to Send") { tray.compress() }
                        }
                        if tray.canCombine {
                            Button("Combine into One PDF") { tray.combinePDF() }
                        }
                        Button("Zip All") { tray.zipAll() }
                    } label: {
                        pillLabel("Actions", "wand.and.stars")
                    }
                    .menuStyle(.button)
                    .buttonStyle(.press)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    pill("Clear", "xmark") { tray.clear() }
                }
            }
            .frame(height: 26)
        }
    }

    private func pill(_ title: String, _ symbol: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { pillLabel(title, symbol) }
            .buttonStyle(.press)
    }

    private func pillLabel(_ title: String, _ symbol: String) -> some View {
        Label(title, systemImage: symbol)
            .font(.system(size: 12, weight: .medium))
            .padding(.horizontal, 12)
            .frame(height: 26)
            .background(Capsule().fill(Color.islandFillHover))
    }
}

struct TrayTile: View {
    let item: TrayItem
    @ObservedObject var tray: FileTray
    @State private var hovering = false

    var body: some View {
        VStack(spacing: 5) {
            TrayThumbnail(url: item.url, fallback: item.icon)
                .frame(width: 60, height: 52)
            Text(item.name)
                .font(.system(size: 10, weight: .medium))
                .lineLimit(2)
                .truncationMode(.middle)
                .multilineTextAlignment(.center)
                .frame(width: 72)
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(hovering ? Color.islandFillHover : Color.clear))
        .overlay(alignment: .topTrailing) {
            if hovering {
                Button { tray.remove(item) } label: {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 15))
                        .foregroundStyle(.white, .gray)
                }
                .buttonStyle(.press)
                .offset(x: 5, y: -5)
            }
        }
        .onHover { hovering = $0 }
        .onDrag { NSItemProvider(contentsOf: item.url) ?? NSItemProvider() }
        .contextMenu {
            Button("AirDrop") { FileActions.airDrop([item.url]) }
            ShareLink(item: item.url)
            if FileActions.isImage(item.url) {
                let format = FileActions.conversionTarget(for: item.url) == .png ? "PNG" : "JPEG"
                Button("Convert to \(format)") { tray.convert(item) }
                Button("Shrink to Send") { tray.compress(item) }
                Button("Copy Text in Image") { OCR.copyText(at: item.url) }
            }
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }
            Divider()
            Button("Remove from Tray") { tray.remove(item) }
        }
    }
}

/// A file's picture as Finder shows it: a photo's own picture, a PDF's first page, else its icon.
struct TrayThumbnail: View {
    let url: URL
    let fallback: NSImage
    @State private var picture: NSImage?

    var body: some View {
        Group {
            if let picture {
                Image(nsImage: picture)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            } else {
                Image(nsImage: fallback).resizable().aspectRatio(contentMode: .fit)
            }
        }
        .task(id: url) {
            let scale = NSScreen.main?.backingScaleFactor ?? 2
            let request = QLThumbnailGenerator.Request(
                fileAt: url, size: CGSize(width: 60, height: 52), scale: scale, representationTypes: .thumbnail)
            if let made = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request) {
                picture = made.nsImage
            }
        }
    }
}
