import AppKit

/// Resolves what the Artwork Editor preview shows for a slot: the custom override when set,
/// otherwise the automatic artwork (bundle icon / cached eShop banner) or an explanatory empty state.
/// All image decoding happens off the main actor.
enum ArtworkPreviewResolver {
    static let previewPixelSize = 900

    static func resolve(
        slot: GameArtworkSlot,
        game: GameEntry,
        override: GameArtworkOverride?,
        assetStore: GameAssetStore = .shared
    ) async -> ArtworkPreviewView.State {
        if let override {
            let url = override.fileURL
            let image = await Task.detached(priority: .userInitiated) {
                ArtworkImageNormalizer.previewImage(at: url, maxPixelSize: Self.previewPixelSize)
            }.value
            guard let image else {
                return .error("The custom \(slot.displayName.lowercased()) file couldn't be read.")
            }
            return .image(image, pixelSizeText: override.pixelSizeText, isCustom: true)
        }

        switch slot {
        case .icon:
            guard let assets = await assetStore.assets(for: game.appURL, iconURL: game.iconURL) else {
                return .error("The app icon couldn't be loaded.")
            }
            return .image(assets.image, pixelSizeText: pixelSizeText(of: assets.image), isCustom: false)
        case .background:
            let titleID = game.titleID.uppercased()
            guard !titleID.isEmpty else {
                return .empty("No automatic background for this app.\nChoose a file, drop an image here, or browse SteamGridDB.")
            }
            let artwork = await MetadataService.shared.loadArtwork(for: titleID, allowNetwork: false)
            guard let banner = artwork.banner else {
                return .empty("No eShop banner cached yet.\nChoose a file, drop an image here, or browse SteamGridDB.")
            }
            return .image(banner, pixelSizeText: pixelSizeText(of: banner), isCustom: false)
        case .cover:
            return .empty("No cover art yet.\nChoose a file, drop an image here, or browse SteamGridDB.")
        case .logo:
            return .empty("No logo set — the hero shows the text title.\nChoose a transparent PNG or browse SteamGridDB.")
        }
    }

    static func pixelSizeText(of image: NSImage) -> String {
        let reps = image.representations
        let width = reps.map(\.pixelsWide).max() ?? Int(image.size.width)
        let height = reps.map(\.pixelsHigh).max() ?? Int(image.size.height)
        let resolvedW = width > 0 ? width : Int(image.size.width)
        let resolvedH = height > 0 ? height : Int(image.size.height)
        return "\(resolvedW)×\(resolvedH)"
    }
}
