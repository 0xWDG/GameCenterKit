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

extension GameCenterKit {
    #if canImport(UIKit)
    /// Presents the Game Center dashboard from the supplied view controller.
    /// - Parameter viewController: A visible view controller belonging to the game.
    /// - Throws: If the local player has not authenticated.
    public static func showGameCenter(viewController: UIViewController) throws {
        try requireAuthentication()
        let dashboard = GKGameCenterViewController(state: .dashboard)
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
    /// - Parameter viewController: A visible view controller belonging to the game.
    /// - Throws: If the local player has not authenticated.
    public static func showGameCenter(viewController: NSViewController) throws {
        try requireAuthentication()
        let dashboard = GKGameCenterViewController(state: .dashboard)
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

    /// Creates a Game Center dashboard for presentation from SwiftUI.
    public init() {}

    /// Displays Game Center or a dismissible sign-in message if authentication is required.
    public var body: some View {
        if GKLocalPlayer.local.isAuthenticated {
            DashboardView(dismiss: { dismiss() })
        } else {
            VStack(spacing: 16) {
                Text("Sign in to Game Center to view your leaderboards and achievements.")
                    .multilineTextAlignment(.center)
                Button("Done") { dismiss() }
            }
            .padding()
        }
    }
}

#if canImport(UIKit)
/// Embeds GameKit's native dashboard in SwiftUI on UIKit platforms.
private struct DashboardView: UIViewControllerRepresentable {
    let dismiss: () -> Void

    func makeCoordinator() -> DashboardDelegate {
        DashboardDelegate(dismiss: dismiss)
    }

    func makeUIViewController(context: Context) -> GKGameCenterViewController {
        let controller = GKGameCenterViewController(state: .dashboard)
        controller.gameCenterDelegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ uiViewController: GKGameCenterViewController, context: Context) {}
}
#elseif canImport(AppKit)
/// Embeds GameKit's native dashboard in SwiftUI on macOS.
private struct DashboardView: NSViewControllerRepresentable {
    let dismiss: () -> Void

    func makeCoordinator() -> DashboardDelegate {
        DashboardDelegate(dismiss: dismiss)
    }

    func makeNSViewController(context: Context) -> GKGameCenterViewController {
        let controller = GKGameCenterViewController(state: .dashboard)
        controller.gameCenterDelegate = context.coordinator
        return controller
    }

    func updateNSViewController(_ nsViewController: GKGameCenterViewController, context: Context) {}
}
#endif
#endif
