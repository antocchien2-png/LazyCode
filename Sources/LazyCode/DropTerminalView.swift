import AppKit
import SwiftTerm
import UniformTypeIdentifiers

/// Terminal that accepts drag & drop like Terminal.app: dropped files (images included) are
/// pasted as shell-escaped paths, so Claude Code attaches them as `[Image #n]`. Raw image data
/// (e.g. dragged from a browser or a screenshot thumbnail) is written to a temp PNG first.
final class DropTerminalView: LocalProcessTerminalView {
    private static let imageTypes: [NSPasteboard.PasteboardType] = [.png, .tiff, NSPasteboard.PasteboardType(UTType.jpeg.identifier)]

    override init(frame: NSRect) {
        super.init(frame: frame)
        registerForDraggedTypes([.fileURL, .URL] + Self.imageTypes)
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        registerForDraggedTypes([.fileURL, .URL] + Self.imageTypes)
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        canAccept(sender.draggingPasteboard) ? .copy : []
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        canAccept(sender.draggingPasteboard) ? .copy : []
    }

    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
        canAccept(sender.draggingPasteboard)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let paths = droppedPaths(sender.draggingPasteboard)
        guard !paths.isEmpty else { return false }
        window?.makeFirstResponder(self)
        paste(paths.map(Self.escape).joined(separator: " ") + " ")
        return true
    }

    /// Backslash-escapes shell metacharacters, matching what Terminal.app inserts on drop.
    private static func escape(_ path: String) -> String {
        let special = Set(" \t\\'\"()[]{}<>&;|$`!*?#~=%^,")
        return path.map { special.contains($0) ? "\\\($0)" : String($0) }.joined()
    }

    private func canAccept(_ board: NSPasteboard) -> Bool {
        board.canReadObject(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])
            || board.availableType(from: Self.imageTypes) != nil
    }

    private func droppedPaths(_ board: NSPasteboard) -> [String] {
        let urls = board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        if !urls.isEmpty { return urls.map(\.path) }
        guard let image = NSImage(pasteboard: board), let path = Self.writeTemporaryPNG(image) else { return [] }
        return [path]
    }

    private static func writeTemporaryPNG(_ image: NSImage) -> String? {
        guard let tiff = image.tiffRepresentation,
              let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else { return nil }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("LazyCodeDrops", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("image-\(UUID().uuidString.prefix(8)).png")
        do {
            try png.write(to: url)
            return url.path
        } catch {
            return nil
        }
    }

    /// Sends text the way a ⌘V paste does (bracketed when the app asked for it), which is
    /// what lets Claude Code recognise image paths and turn them into attachments.
    private func paste(_ text: String) {
        if getTerminal().bracketedPasteMode {
            send(data: EscapeSequences.bracketedPasteStart[0...])
            send(txt: text)
            send(data: EscapeSequences.bracketedPasteEnd[0...])
        } else {
            send(txt: text)
        }
    }
}
