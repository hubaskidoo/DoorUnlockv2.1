import AppIntents

enum Door: String, AppEnum {

    case lockshop = "036-102a"
    case west84d  = "084-D120a"

    static var typeDisplayRepresentation: TypeDisplayRepresentation {
        TypeDisplayRepresentation(name: "Door")
    }

    static var caseDisplayRepresentations: [Door: DisplayRepresentation] {
        [
            .lockshop: DisplayRepresentation(title: "Lockshop"),
            .west84d:  DisplayRepresentation(title: "84d West"),
        ]
    }
}

struct DoorUnlockShortcuts: AppShortcutsProvider {

    static var shortcutTileColor: ShortcutTileColor = .blue

    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: OpenDoorIntent(),
            phrases: [
                "Open \(\.$door) with \(.applicationName)",
                "Unlock \(\.$door) with \(.applicationName)",
            ],
            shortTitle: "Open Door",
            systemImageName: "lock.open.fill"
        )
    }
}

struct OpenDoorIntent: AppIntent {

    static var title: LocalizedStringResource = "Open Door"

    @Parameter(title: "Door", description: "The door to unlock")
    var door: Door

    static var openAppWhenRun: Bool = false

    func perform() async throws -> some IntentResult & ProvidesDialog {

        let result = await ProxyClient.shared.unlock(doorId: door.rawValue)

        let displayName = Door.caseDisplayRepresentations[door]?.title.key ?? door.rawValue

        switch result {
        case .success:
            return .result(dialog: "\(displayName) is unlocked.")
        case .rateLimited:
            return .result(dialog: "Too many requests. Please wait a moment.")
        case .accessDenied(let reason):
            return .result(dialog: "Access denied for \(displayName): \(reason).")
        case .serviceUnavailable(let reason):
            return .result(dialog: "Door system unavailable: \(reason). Try again shortly.")
        case .networkError(let error):
            return .result(dialog: "Network error: \(error.localizedDescription)")
        }
    }
}
