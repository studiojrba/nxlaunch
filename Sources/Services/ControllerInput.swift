import Foundation
import GameController

enum NavDirection {
    case left
    case right
    case up
    case down
}

struct ControllerGlyphs: Equatable {
    var a: String = "a.circle"
    var b: String = "b.circle"
    var y: String = "y.circle"
    var x: String = "x.circle"
    var lb: String = "l1.rectangle.roundedbottom"
    var lt: String = "l2.rectangle.roundedtop"
    var rt: String = "r2.rectangle.roundedtop"
    var grid: String = "rectangle.grid.2x2"
    var options: String = "ellipsis.circle"
    var menu: String = "line.3.horizontal.circle"
    var home: String = "house.circle"
    var l3: String = "l.joystick.press.down"
}

struct ConnectedControllerInfo: Equatable {
    var playerNumber: Int
    var batteryPercent: Int?
    var isCharging: Bool
    var batteryText: String?

    var isLowBattery: Bool {
        guard let pct = batteryPercent, !isCharging else { return false }
        return pct <= 20
    }
}

struct ControllerStatus {
    var connected: Bool
    var batteryText: String?
    var glyphs: ControllerGlyphs
    var controllers: [ConnectedControllerInfo] = []
}

@MainActor
final class ControllerInput {
    var onNavigate: ((NavDirection, Bool) -> Void)?
    var onPlay: (() -> Void)?
    var onBack: (() -> Void)?
    var onGameOptions: (() -> Void)?
    var onRescan: (() -> Void)?
    var onToggleSort: (() -> Void)?
    var onToggleGrid: (() -> Void)?
    var onPageUp: (() -> Void)?
    var onPageDown: (() -> Void)?
    var onMenu: (() -> Void)?
    var onReturnChord: (() -> Void)?
    var onStatusChanged: ((ControllerStatus) -> Void)?
    var onConnectionEvent: ((_ connected: Bool, _ playerNumber: Int?) -> Void)?
    var returnChordMode: ReturnChordMode = .startSelect

    private var isPaused = false
    private var isBackgroundChordOnly = false
    private var hasReportedConnected = false
    private var startedAt: TimeInterval = 0
    private var attachedControllerIDs = Set<ObjectIdentifier>()
    private var activeDirection: NavDirection?
    private var repeatTask: Task<Void, Never>?
    private var homeTapTracker = HomeButtonTapTracker()
    private var batteryObservations: [ObjectIdentifier: [NSKeyValueObservation]] = [:]

    private var wasAPressed = false
    private var wasBPressed = false
    private var wasYPressed = false
    private var wasXPressed = false
    private var wasLeftShoulderPressed = false
    private var wasRightShoulderPressed = false
    private var wasLeftTriggerPressed = false
    private var wasRightTriggerPressed = false
    private var wasGridPressed = false
    private var wasMenuPressed = false
    private var wasLeftThumbstickPressed = false
    private var wasReturnChordPressed = false

    private let stickDeadzone: Float = 0.45

    deinit {
        repeatTask?.cancel()
        NotificationCenter.default.removeObserver(self)
    }

    func start() {
        startedAt = ProcessInfo.processInfo.systemUptime
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(controllerConnected(_:)),
            name: .GCControllerDidConnect,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(controllerDisconnected(_:)),
            name: .GCControllerDidDisconnect,
            object: nil
        )

        // Always on: the background Quick-Return chord needs controller events while a game (or Apple
        // Games, before GamesAppInterceptor closes it) is frontmost. Never reset when interception is off.
        GCController.shouldMonitorBackgroundEvents = true
        GCController.startWirelessControllerDiscovery(completionHandler: nil)
        for controller in GCController.controllers() {
            attach(controller)
        }
        syncPlayerIndices()
        notifyConnection()
    }

    func setBackgroundChordOnly(_ enabled: Bool) {
        isBackgroundChordOnly = enabled
        stopRepeat()
        activeDirection = nil
        if enabled {
            resetPressedStates()
        } else {
            syncPressedStatesFromControllers()
        }
    }

    func pause() {
        isPaused = true
        stopRepeat()
        activeDirection = nil
        resetPressedStates()
    }

    func resume() {
        isPaused = false
        syncPressedStatesFromControllers()
        syncPlayerIndices()
        notifyConnection()
    }

    private func resetPressedStates() {
        wasAPressed = false
        wasBPressed = false
        wasYPressed = false
        wasXPressed = false
        wasLeftShoulderPressed = false
        wasRightShoulderPressed = false
        wasLeftTriggerPressed = false
        wasRightTriggerPressed = false
        wasGridPressed = false
        wasMenuPressed = false
        wasLeftThumbstickPressed = false
        wasReturnChordPressed = false
        homeTapTracker.reset()
    }

    private func syncPressedStatesFromControllers() {
        // Sync current button state so a button held during transition doesn't fire
        for controller in GCController.controllers() {
            if !attachedControllerIDs.contains(ObjectIdentifier(controller)) {
                attach(controller)
            }
            if let gp = controller.extendedGamepad {
                wasAPressed = wasAPressed || gp.buttonA.isPressed
                wasBPressed = wasBPressed || gp.buttonB.isPressed
                wasYPressed = wasYPressed || gp.buttonY.isPressed
                wasXPressed = wasXPressed || gp.buttonX.isPressed
                wasLeftShoulderPressed = wasLeftShoulderPressed || gp.leftShoulder.isPressed
                wasRightShoulderPressed = wasRightShoulderPressed || gp.rightShoulder.isPressed
                wasLeftTriggerPressed = wasLeftTriggerPressed || gp.leftTrigger.isPressed
                wasRightTriggerPressed = wasRightTriggerPressed || gp.rightTrigger.isPressed
                wasGridPressed = wasGridPressed || (gp.buttonOptions?.isPressed ?? false) || (gp.rightThumbstickButton?.isPressed ?? false)
                wasMenuPressed = wasMenuPressed || gp.buttonMenu.isPressed
                wasLeftThumbstickPressed = wasLeftThumbstickPressed || (gp.leftThumbstickButton?.isPressed ?? false)
                let chordPressed = isReturnChordPressed(gp)
                wasReturnChordPressed = wasReturnChordPressed || chordPressed
            }
        }
    }

    private func isReturnChordPressed(_ gp: GCExtendedGamepad) -> Bool {
        switch returnChordMode {
        case .startSelect:
            gp.buttonMenu.isPressed && (gp.buttonOptions?.isPressed ?? false)
        case .home:
            gp.buttonHome?.isPressed ?? false
        case .off:
            false
        }
    }

    func currentStatus() -> ControllerStatus {
        var primaryGlyphs: ControllerGlyphs?
        var controllers: [ConnectedControllerInfo] = []
        var usedPlayerNumbers = Set<Int>()

        for controller in GCController.controllers() {
            guard let gp = controller.extendedGamepad else { continue }
            if primaryGlyphs == nil {
                primaryGlyphs = ControllerGlyphs(
                    a: gp.buttonA.sfSymbolsName ?? "a.circle",
                    b: gp.buttonB.sfSymbolsName ?? "b.circle",
                    y: gp.buttonY.sfSymbolsName ?? "y.circle",
                    x: gp.buttonX.sfSymbolsName ?? "x.circle",
                    lb: gp.leftShoulder.sfSymbolsName ?? "l1.rectangle.roundedbottom",
                    lt: gp.leftTrigger.sfSymbolsName ?? "l2.rectangle.roundedtop",
                    rt: gp.rightTrigger.sfSymbolsName ?? "r2.rectangle.roundedtop",
                    grid: gp.buttonOptions?.sfSymbolsName ?? "rectangle.grid.2x2",
                    options: gp.buttonOptions?.sfSymbolsName ?? "ellipsis.circle",
                    menu: gp.buttonMenu.sfSymbolsName ?? "line.3.horizontal.circle",
                    home: gp.buttonHome?.sfSymbolsName ?? "house.circle",
                    l3: gp.leftThumbstickButton?.sfSymbolsName ?? "l.joystick.press.down"
                )
            }

            let candidate = controller.playerIndex != .indexUnset
                ? controller.playerIndex.rawValue + 1
                : controllers.count + 1
            let playerNumber = usedPlayerNumbers.contains(candidate)
                ? ((1 ... max(controllers.count + 1, 4)).first(where: { !usedPlayerNumbers.contains($0) }) ?? (controllers.count + 1))
                : candidate
            usedPlayerNumbers.insert(playerNumber)

            var batteryPercent: Int?
            var isCharging = false
            var batteryText: String?
            if let bat = controller.battery, bat.batteryState != .unknown {
                let pct = max(0, min(100, Int(round(bat.batteryLevel * 100))))
                isCharging = bat.batteryState == .charging
                batteryPercent = pct
                batteryText = "\(pct)%"
            }

            controllers.append(
                ConnectedControllerInfo(
                    playerNumber: playerNumber,
                    batteryPercent: batteryPercent,
                    isCharging: isCharging,
                    batteryText: batteryText
                )
            )
        }

        guard let glyphs = primaryGlyphs else {
            return ControllerStatus(connected: false, batteryText: nil, glyphs: ControllerGlyphs(), controllers: [])
        }
        controllers.sort { $0.playerNumber < $1.playerNumber }
        return ControllerStatus(
            connected: true,
            batteryText: controllers.first?.batteryText,
            glyphs: glyphs,
            controllers: controllers
        )
    }

    @objc private func controllerConnected(_ note: Notification) {
        let controller = note.object as? GCController
        let wasAlreadyAttached = controller.map { attachedControllerIDs.contains(ObjectIdentifier($0)) } ?? false
        if let controller {
            attach(controller)
        }
        syncPlayerIndices()
        let isInitialDiscovery = ProcessInfo.processInfo.systemUptime - startedAt < 1.2
        let playerNumber: Int? = controller.flatMap { ctrl in
            ctrl.playerIndex == .indexUnset ? nil : ctrl.playerIndex.rawValue + 1
        }
        if !isPaused, !wasAlreadyAttached, !isInitialDiscovery {
            SoundFX.play(.connect)
            Haptics.play(.tick)
            onConnectionEvent?(true, playerNumber)
        }
        syncPlayerIndices()
        notifyConnection()
    }

    @objc private func controllerDisconnected(_ note: Notification) {
        var disconnectedPlayer: Int?
        if let controller = note.object as? GCController {
            let key = ObjectIdentifier(controller)
            if controller.playerIndex != .indexUnset {
                disconnectedPlayer = controller.playerIndex.rawValue + 1
            }
            attachedControllerIDs.remove(key)
            batteryObservations.removeValue(forKey: key)
        }
        stopRepeat()
        activeDirection = nil
        syncPlayerIndices()
        if !isPaused {
            SoundFX.play(.disconnect)
            onConnectionEvent?(false, disconnectedPlayer)
        }
        syncPlayerIndices()
        notifyConnection()
    }

    private func syncPlayerIndices() {
        let slots: [GCControllerPlayerIndex] = [.index1, .index2, .index3, .index4]
        var used = Set<GCControllerPlayerIndex>()
        var unassigned: [GCController] = []

        for controller in GCController.controllers() where controller.extendedGamepad != nil {
            let current = controller.playerIndex
            if slots.contains(current), !used.contains(current) {
                used.insert(current)
            } else {
                unassigned.append(controller)
            }
        }

        for controller in unassigned {
            if let nextSlot = slots.first(where: { !used.contains($0) }) {
                controller.playerIndex = nextSlot
                used.insert(nextSlot)
            } else {
                controller.playerIndex = .indexUnset
            }
        }

        let ledTargets: [ControllerLEDTarget] = GCController.controllers()
            .compactMap { controller in
                guard controller.extendedGamepad != nil, controller.playerIndex != .indexUnset else {
                    return nil
                }
                return ControllerLEDTarget(
                    playerNumber: controller.playerIndex.rawValue + 1,
                    vendorName: controller.vendorName,
                    productCategory: controller.productCategory
                )
            }
            .sorted { $0.playerNumber < $1.playerNumber }
        ControllerLEDs.applyPlayerIndices(ledTargets)
    }

    private func notifyConnection() {
        let status = currentStatus()
        hasReportedConnected = status.connected
        onStatusChanged?(status)
    }

    private func attach(_ controller: GCController) {
        guard let gp = controller.extendedGamepad else { return }
        let key = ObjectIdentifier(controller)
        attachedControllerIDs.insert(key)
        gp.valueChangedHandler = { [weak self] gamepad, _ in
            Task { @MainActor [weak self] in
                self?.handleGamepad(gamepad)
            }
        }
        gp.buttonHome?.pressedChangedHandler = { [weak self, weak gp] _, _, pressed in
            Task { @MainActor [weak self, weak gp] in
                guard let self, let gp else { return }
                handleHomeButtonChanged(pressed: pressed, gamepad: gp)
            }
        }
        batteryObservations.removeValue(forKey: key)
        if let battery = controller.battery {
            let stateObs = battery.observe(\.batteryState, options: [.new]) { [weak self] _, _ in
                Task { @MainActor [weak self] in
                    self?.notifyConnection()
                }
            }
            let levelObs = battery.observe(\.batteryLevel, options: [.new]) { [weak self] _, _ in
                Task { @MainActor [weak self] in
                    self?.notifyConnection()
                }
            }
            batteryObservations[key] = [stateObs, levelObs]
        }
    }

    private func handleHomeButtonChanged(pressed: Bool, gamepad gp: GCExtendedGamepad) {
        guard !isPaused else { return }
        if returnChordMode == .home, isBackgroundChordOnly {
            if pressed {
                homeTapTracker.press(at: Date())
                wasReturnChordPressed = true
            } else {
                wasReturnChordPressed = false
                if homeTapTracker.release(at: Date()) {
                    onReturnChord?()
                }
            }
            return
        }
        handleGamepad(gp)
    }

    private func handleGamepad(_ gp: GCExtendedGamepad) {
        guard !isPaused else { return }

        let returnChord = isReturnChordPressed(gp)
        if isBackgroundChordOnly {
            if returnChordMode == .home {
                return
            }
            if returnChord, !wasReturnChordPressed {
                wasReturnChordPressed = true
                wasMenuPressed = true
                wasGridPressed = true
                onReturnChord?()
            } else if !returnChord {
                wasReturnChordPressed = false
            }
            return
        }
        wasReturnChordPressed = returnChord

        if !hasReportedConnected {
            syncPlayerIndices()
            notifyConnection()
        }

        let left = gp.dpad.left.isPressed || gp.leftThumbstick.xAxis.value < -stickDeadzone
        let right = gp.dpad.right.isPressed || gp.leftThumbstick.xAxis.value > stickDeadzone
        let up = gp.dpad.up.isPressed || gp.leftThumbstick.yAxis.value > stickDeadzone
        let down = gp.dpad.down.isPressed || gp.leftThumbstick.yAxis.value < -stickDeadzone

        let newDir: NavDirection? = if left, !right {
            .left
        } else if right, !left {
            .right
        } else if up, !down {
            .up
        } else if down, !up {
            .down
        } else {
            nil
        }
        if newDir != activeDirection {
            activeDirection = newDir
            stopRepeat()
            if let dir = newDir {
                onNavigate?(dir, false)
                startRepeat(dir)
            }
        }

        let a = gp.buttonA.isPressed
        if a, !wasAPressed {
            onPlay?()
        }
        wasAPressed = a

        let b = gp.buttonB.isPressed
        if b, !wasBPressed {
            onBack?()
        }
        wasBPressed = b

        let y = gp.buttonY.isPressed
        if y, !wasYPressed {
            onToggleSort?()
        }
        wasYPressed = y

        let x = gp.buttonX.isPressed
        if x, !wasXPressed {
            onGameOptions?()
        }
        wasXPressed = x

        let l3 = gp.leftThumbstickButton?.isPressed ?? false
        if l3, !wasLeftThumbstickPressed {
            onRescan?()
        }
        wasLeftThumbstickPressed = l3

        let lb = gp.leftShoulder.isPressed
        if lb, !wasLeftShoulderPressed {
            onPageUp?()
        }
        wasLeftShoulderPressed = lb

        let rb = gp.rightShoulder.isPressed
        if rb, !wasRightShoulderPressed {
            onPageDown?()
        }
        wasRightShoulderPressed = rb

        let lt = gp.leftTrigger.isPressed
        if lt, !wasLeftTriggerPressed {
            onPageUp?()
        }
        wasLeftTriggerPressed = lt

        let rt = gp.rightTrigger.isPressed
        if rt, !wasRightTriggerPressed {
            onPageDown?()
        }
        wasRightTriggerPressed = rt

        let grid = (gp.buttonOptions?.isPressed ?? false) || (gp.rightThumbstickButton?.isPressed ?? false)
        if grid, !wasGridPressed {
            onToggleGrid?()
        }
        wasGridPressed = grid

        let menu = gp.buttonMenu.isPressed
        if menu, !wasMenuPressed {
            onMenu?()
        }
        wasMenuPressed = menu
    }

    private func startRepeat(_ dir: NavDirection) {
        repeatTask?.cancel()
        repeatTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 240_000_000)
            var ticks = 0
            while let self, !Task.isCancelled, !self.isPaused, activeDirection == dir {
                ticks += 1
                onNavigate?(dir, true)
                let intervalNs: UInt64 = ticks >= 4 ? 65_000_000 : 100_000_000
                try? await Task.sleep(nanoseconds: intervalNs)
            }
        }
    }

    private func stopRepeat() {
        repeatTask?.cancel()
        repeatTask = nil
    }
}
