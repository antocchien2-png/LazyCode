import AppKit
import SwiftUI

/// Colours from SpaceVibe Deck's tokens (01-tokens.css, dark theme).
enum Palette {
    static let bg = Color(hex: 0x0A0A0A)
    static let sidebar = Color(hex: 0x141414)
    static let fg = Color(hex: 0xCBCBCB)
    static let muted = Color(hex: 0x717171)
    static let faint = Color(hex: 0x4F4F4F)
    static let hair = Color.white.opacity(0.12)
    static let hairStrong = Color.white.opacity(0.20)
    static let hover = Color.white.opacity(0.06)
    static let card = Color(hex: 0x1C1C1C)
    static let tabActive = Color(hex: 0x2B2B2B)
    static let selected = Color(hex: 0xE8E8E8)
    static let accent = Color(hex: 0x7AA2F7)
    static let green = Color(hex: 0x9ECE6A)
    static let yellow = Color(hex: 0xE0AF68)
    static let red = Color(hex: 0xF7768E)
    static let claude = Color(hex: 0xD97757)
}

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }
}

/// Small icon button that lights up on hover.
struct IconButton: View {
    let symbol: String
    var size: CGFloat = 13
    var active = false
    var help = ""
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .medium))
                .foregroundStyle(active || hover ? Palette.fg : Palette.muted)
                .frame(width: size + 13, height: size + 11)
                .background(RoundedRectangle(cornerRadius: 6).fill(active ? Palette.tabActive : (hover ? Palette.hover : .clear)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help(help)
    }
}

/// Deck's outlined chip button (Worktree / Folder / dropdowns).
struct ChipButton<Label: View>: View {
    var filled = false
    var height: CGFloat = 26
    let action: () -> Void
    @ViewBuilder let label: () -> Label
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            label()
                .labelStyle(ChipLabelStyle())
                .font(.system(size: 12.5, weight: filled ? .semibold : .regular))
                .foregroundStyle(filled ? Palette.bg : (hover ? Palette.fg : Palette.fg.opacity(0.85)))
                .padding(.horizontal, 4)
                .frame(height: height)
                .frame(maxWidth: .infinity)
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(filled ? (hover ? Palette.fg.opacity(0.86) : Palette.fg) : (hover ? Palette.hover : .clear))
                )
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(filled ? .clear : Palette.hair))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}

private struct ChipLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 5) {
            configuration.icon.font(.system(size: 11))
            configuration.title.lineLimit(1).fixedSize()
        }
    }
}

struct DropItem: Identifiable {
    let id: String
    let title: String
    var subtitle: String? = nil
    var symbol: String? = nil
    var checked = false
    var divider = false
    let action: () -> Void
}

/// A dropdown that looks like Deck's: outlined chip + chevron, popover list.
struct DropButton: View {
    let symbol: String
    let title: String
    var large = false
    let items: [DropItem]
    @State private var open = false
    @State private var hover = false

    var body: some View {
        Button { open.toggle() } label: {
            HStack(spacing: large ? 10 : 7) {
                Image(systemName: symbol).font(.system(size: large ? 15 : 12))
                Text(title).font(.system(size: large ? 16 : 12.5, weight: .medium)).lineLimit(1)
                Image(systemName: "chevron.down").font(.system(size: large ? 12 : 9, weight: .semibold))
            }
            .foregroundStyle(Palette.fg)
            .padding(.horizontal, large ? 0 : 12)
            .frame(height: large ? 30 : 30)
            .background(RoundedRectangle(cornerRadius: 6).fill(!large && hover ? Palette.hover : .clear))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(large ? .clear : Palette.hair))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .popover(isPresented: $open, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(items) { item in
                    if item.divider { Divider().padding(.vertical, 3) }
                    DropRow(item: item) {
                        open = false
                        item.action()
                    }
                }
            }
            .padding(6)
            .frame(minWidth: 220)
        }
    }
}

private struct DropRow: View {
    let item: DropItem
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: item.checked ? "checkmark" : (item.symbol ?? "circle"))
                    .font(.system(size: 11, weight: .semibold))
                    .frame(width: 14)
                    .opacity(item.checked || item.symbol != nil ? 1 : 0)
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.title).font(.system(size: 12.5))
                    if let subtitle = item.subtitle {
                        Text(subtitle).font(.system(size: 10.5)).foregroundStyle(Palette.muted).lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 5).fill(hover ? Palette.hover : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}

/// Lets the custom top bar drag the window (the title bar is hidden).
struct WindowDragArea: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { DragView() }
    func updateNSView(_ nsView: NSView, context: Context) {}

    final class DragView: NSView {
        override func mouseDown(with event: NSEvent) {
            if event.clickCount == 2 {
                window?.performZoom(nil)
            } else {
                window?.performDrag(with: event)
            }
        }
    }
}

func folderName(_ path: String) -> String {
    URL(fileURLWithPath: path).lastPathComponent
}
