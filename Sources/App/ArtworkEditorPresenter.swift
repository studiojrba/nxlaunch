import AppKit

/// Presents `GameArtworkEditorView` as a child modal of Game Options and routes artwork-change
/// notifications to the launcher so every surface refreshes immediately.
@MainActor
final class ArtworkEditorPresenter {
    let artworkCoordinator: GameArtworkCoordinator
    let editorView: GameArtworkEditorView
    private weak var gameOptionsView: GameOptionsView?
    private weak var launcherView: LauncherView?
    private let controllerStatus: () -> ControllerStatus
    private let isGameOptionsOpen: () -> Bool
    private(set) var isOpen = false
    private var isSuspendingParent = false

    init(
        editorView: GameArtworkEditorView,
        gameOptionsView: GameOptionsView,
        launcherView: LauncherView,
        artworkCoordinator: GameArtworkCoordinator? = nil,
        controllerStatus: @escaping () -> ControllerStatus,
        isGameOptionsOpen: @escaping () -> Bool
    ) {
        self.editorView = editorView
        self.gameOptionsView = gameOptionsView
        self.launcherView = launcherView
        // Built here rather than as a default argument: default arguments are evaluated in a
        // nonisolated context, but `GameArtworkCoordinator.init` is main-actor isolated.
        let artworkCoordinator = artworkCoordinator ?? GameArtworkCoordinator()
        self.artworkCoordinator = artworkCoordinator
        self.controllerStatus = controllerStatus
        self.isGameOptionsOpen = isGameOptionsOpen

        artworkCoordinator.onArtworkChanged = { [weak launcherView, weak editorView] game, slot in
            launcherView?.reloadArtwork(for: game)
            editorView?.artworkDidChange(for: game, slot: slot)
        }
        artworkCoordinator.onBundleIconStatusChanged = { [weak editorView] game, status in
            editorView?.updateBundleStatus(status, for: game)
        }
        editorView.onClose = { [weak self] in self?.close() }
        editorView.onToast = { [weak launcherView] message, symbol, style in
            launcherView?.showToast(message, symbol: symbol, style: style)
        }
        gameOptionsView.onEditArtwork = { [weak self] game in self?.open(for: game) }
    }

    func open(for game: GameEntry) {
        guard !isOpen else { return }
        isOpen = true
        CursorActivity.clearAllHoverStates()
        isSuspendingParent = isGameOptionsOpen()
        editorView.setScrimVisible(!isSuspendingParent)
        if isSuspendingParent {
            gameOptionsView?.setSuspendedForChildModal(true)
        }
        editorView.present(for: game, coordinator: artworkCoordinator, controllerStatus: controllerStatus())
    }

    func close() {
        guard isOpen else { return }
        isOpen = false
        SoundFX.play(.back)
        Haptics.play(.tick)
        editorView.dismiss()
        if isSuspendingParent {
            gameOptionsView?.setSuspendedForChildModal(false)
            isSuspendingParent = false
        }
    }
}
