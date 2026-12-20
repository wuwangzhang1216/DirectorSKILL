import AppKit
import SwiftUI

/// OpenAI Apps SDK UI paths, rendered as native monochrome templates.
struct Glyph: View {
    enum Name: String, CaseIterable {
        case history = "History", compose = "ComposeEditSquare", folder = "FolderOpen", export = "Share"
        case version = "Undo", copy = "Copy", send = "ArrowUp", chat = "Chat", clock = "Clock"
        case stop = "Stop", check = "Check", director = "ClappingBoardOpen", chevron = "ChevronRightAlt"
        case close = "X", search = "MagnifyingGlassSearch", play = "Play", shots = "Storyboard"
        case video = "FileVideo", wide = "AspectRatio169", portrait = "AspectRatio916", square = "AspectRatio11"
        case script = "FileDocument", playTriangle = "PlayTriangle"
    }

    private static let images = Dictionary(uniqueKeysWithValues: Name.allCases.compactMap { name -> (Name, NSImage)? in
        guard let url = Bundle.main.url(forResource: name.rawValue, withExtension: "svg", subdirectory: "OpenAIIcons"),
              let image = NSImage(contentsOf: url) else { return nil }
        image.isTemplate = true
        return (name, image)
    })

    private let name: Name
    private let size: CGFloat

    init(_ name: Name, size: CGFloat = 18) {
        self.name = name
        self.size = size
    }

    var body: some View {
        Group {
            if let image = Self.images[name] {
                Image(nsImage: image).renderingMode(.template).resizable().interpolation(.high)
            } else {
                Image(systemName: "questionmark").resizable().scaledToFit()
            }
        }
        .frame(width: size, height: size).accessibilityHidden(true)
    }
}
