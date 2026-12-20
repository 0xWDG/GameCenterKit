//
//  GameCenterView.swift
//  GameCenterKit
//
//  Created by Wesley de Groot on 2026-12-20.
//  https://wesleydegroot.nl
//
//  https://github.com/0xWDG/GameCenterKit
//  MIT License
//

#if !os(watchOS)
import GameKit
import SwiftUI

#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// Selects the initial screen shown when opening the Game Center dashboard.
public enum GameCenterDestination {
    /// The game's overview, including recently earned achievements and leaderboard highlights.
    case dashboard
    /// The game's leaderboards or leaderboard sets.
    case leaderboards
    /// The game's achievements.
    case achievements
    /// The local player's Game Center profile.
    case profile
    /// The local player's Game Center friends list.
    case friends
    /// The selected leaderboard and the initial scopes used when displaying it.
    case leaderboard(
        identifier: String,
        playerScope: GKLeaderboard.PlayerScope = .global,
        timeScope: GKLeaderboard.TimeScope = .allTime
    )
    /// The details for an achievement identified in App Store Connect.
    case achievement(identifier: String)

    /// Creates the platform's system dashboard for the selected destination.
    @MainActor
    fileprivate func makeController() -> GKGameCenterViewController {
        switch self {
        case .dashboard: GKGameCenterViewController(state: .dashboard)
        case .leaderboards: GKGameCenterViewController(state: .leaderboards)
        case .achievements: GKGameCenterViewController(state: .achievements)
        case .profile: GKGameCenterViewController(state: .localPlayerProfile)
        case .friends: GKGameCenterViewController(state: .localPlayerFriendsList)
        case .leaderboard(let identifier, let playerScope, let timeScope):
            GKGameCenterViewController(leaderboardID: identifier, playerScope: playerScope, timeScope: timeScope)
        case .achievement(let identifier):
            GKGameCenterViewController(achievementID: identifier)
        }
    }
}

extension GameCenterKit {
    /// Whether the system access point is enabled for the authenticated player.
    public static var isGameAccessPointActive: Bool {
        isAuthenticated && GKAccessPoint.shared.isActive
    }

    /// Sets the Game Center access point's visibility and optionally changes its screen position.
    /// - Parameters:
    ///   - isActive: Whether the access point should be shown for the authenticated player.
    ///   - location: The corner to use, or `nil` to retain the current position.
    /// - Throws: If the local player has not authenticated.
    public static func configureGameAccessPoint(isActive: Bool, location: GKAccessPoint.Location? = nil) throws {
        try requireAuthentication()
        if let location {
            GKAccessPoint.shared.location = location
        }
        GKAccessPoint.shared.isActive = isActive
    }

    /// Opens the system Game Center dashboard using the access point.
    /// - Throws: If the local player has not authenticated.
    public static func showGameCenter() throws {
        try requireAuthentication()
        GKAccessPoint.shared.trigger {}
    }

    #if canImport(UIKit)
    /// Presents the Game Center dashboard from the supplied view controller.
    /// - Parameters:
    ///   - viewController: A visible view controller belonging to the game.
    ///   - destination: The initial dashboard content.
    /// - Throws: If the local player has not authenticated.
    public static func showGameCenter(
        viewController: UIViewController,
        destination: GameCenterDestination = .dashboard
    ) throws {
        try requireAuthentication()
        let dashboard = destination.makeController()
        dashboard.gameCenterDelegate = DashboardDelegate.shared
        viewController.present(dashboard, animated: true)
    }

    /// Presents GameKit's sign-in controller in the active game window.
    /// - Returns: Whether a suitable presenter was found.
    static func presentAuthentication(_ controller: UIViewController) -> Bool {
        let windows = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .filter { $0.activationState == .foregroundActive || $0.activationState == .foregroundInactive }
            .flatMap(\.windows)
        guard var presenter = windows.first(where: \.isKeyWindow)?.rootViewController else { return false }
        while let presented = presenter.presentedViewController {
            presenter = presented
        }
        presenter.present(controller, animated: true)
        return true
    }
    #elseif canImport(AppKit)
    /// Presents the Game Center dashboard from the supplied view controller.
    /// - Parameters:
    ///   - viewController: A visible view controller belonging to the game.
    ///   - destination: The initial dashboard content.
    /// - Throws: If the local player has not authenticated.
    public static func showGameCenter(
        viewController: NSViewController,
        destination: GameCenterDestination = .dashboard
    ) throws {
        try requireAuthentication()
        let dashboard = destination.makeController()
        dashboard.gameCenterDelegate = DashboardDelegate.shared
        viewController.presentAsModalWindow(dashboard)
    }

    /// Presents GameKit's sign-in controller in the active game window.
    /// - Returns: Whether a suitable presenter was found.
    static func presentAuthentication(_ controller: NSViewController) -> Bool {
        guard let presenter = (NSApp.keyWindow ?? NSApp.mainWindow)?.contentViewController else { return false }
        presenter.presentAsModalWindow(controller)
        return true
    }
    #endif
}

/// Handles the system's Done action for both imperative and SwiftUI presentation.
@MainActor
private final class DashboardDelegate: NSObject, GKGameCenterControllerDelegate {
    /// Retains the delegate for dashboards presented directly by a view controller.
    static let shared = DashboardDelegate()

    /// SwiftUI's sheet dismissal action, when supplied by a representable.
    private let dismiss: (() -> Void)?

    /// Creates a delegate that can dismiss its containing SwiftUI sheet.
    init(dismiss: (() -> Void)? = nil) {
        self.dismiss = dismiss
    }

    /// Closes the dashboard when Game Center reports that the player is finished.
    func gameCenterViewControllerDidFinish(_ gameCenterViewController: GKGameCenterViewController) {
        if let dismiss {
            dismiss()
        } else {
            #if canImport(UIKit)
            gameCenterViewController.dismiss(animated: true)
            #elseif canImport(AppKit)
            gameCenterViewController.dismiss(nil)
            #endif
        }
    }
}

/// Displays the authenticated player's Game Center dashboard in a SwiftUI sheet.
/// The system-provided dashboard supplies its own accessibility and navigation.
public struct GameCenterView: View {
    @Environment(\.dismiss) private var dismiss

    /// The destination displayed when the dashboard is first presented.
    private let destination: GameCenterDestination

    /// Creates a Game Center dashboard for presentation from SwiftUI.
    /// - Parameter destination: The initial content to show when the sheet opens.
    public init(destination: GameCenterDestination = .dashboard) {
        self.destination = destination
    }

    /// Displays Game Center or a dismissible sign-in message if authentication is required.
    public var body: some View {
        if GKLocalPlayer.local.isAuthenticated {
            DashboardView(destination: destination, dismiss: { dismiss() })
        } else {
            VStack(spacing: 16) {
                Text("Sign in to Game Center to view your leaderboards and achievements.", bundle: .module)
                    .multilineTextAlignment(.center)
                Button { dismiss() } label: {
                    Text("Done", bundle: .module)
                }
            }
            .padding()
        }
    }
}

#if canImport(UIKit)
/// Embeds GameKit's native dashboard in SwiftUI on UIKit platforms.
private struct DashboardView: UIViewControllerRepresentable {
    let destination: GameCenterDestination
    let dismiss: () -> Void

    func makeCoordinator() -> DashboardDelegate {
        DashboardDelegate(dismiss: dismiss)
    }

    func makeUIViewController(context: Context) -> GKGameCenterViewController {
        let controller = destination.makeController()
        controller.gameCenterDelegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ uiViewController: GKGameCenterViewController, context: Context) {}
}
#elseif canImport(AppKit)
/// Embeds GameKit's native dashboard in SwiftUI on macOS.
private struct DashboardView: NSViewControllerRepresentable {
    let destination: GameCenterDestination
    let dismiss: () -> Void

    func makeCoordinator() -> DashboardDelegate {
        DashboardDelegate(dismiss: dismiss)
    }

    func makeNSViewController(context: Context) -> GKGameCenterViewController {
        let controller = destination.makeController()
        controller.gameCenterDelegate = context.coordinator
        return controller
    }

    func updateNSViewController(_ nsViewController: GKGameCenterViewController, context: Context) {}
}
#endif
#endif
