//
//  GameCenterKit.swift
//  GameCenterKit
//
//  Created by Wesley de Groot on 2026-12-20.
//  https://wesleydegroot.nl
//
//  https://github.com/0xWDG/GameCenterKit
//  MIT License
//

import GameKit
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// Provides access to Game Center for the local player.
/// Authenticate the player before requesting leaderboards, achievements, or the dashboard.
@MainActor
public enum GameCenterKit {
    /// Errors detected before a request can be sent to Game Center.
    public enum RequestError: LocalizedError {
        /// The local player has not signed in to Game Center.
        case notAuthenticated
        /// The requested leaderboard was not returned by Game Center.
        case leaderboardNotFound(String)
        /// The requested number of players is outside the supported range.
        case invalidPlayerCount
        /// Achievement progress must be between zero and one hundred.
        case invalidAchievementPercent

        /// A human-readable description suitable for displaying to a player.
        public var errorDescription: String? {
            switch self {
            case .notAuthenticated:
                String(localized: "The local player is not authenticated with Game Center.", bundle: .module)
            case .leaderboardNotFound(let identifier):
                String(localized: "Game Center leaderboard \(identifier) was not found.", bundle: .module)
            case .invalidPlayerCount:
                String(localized: "The number of top players must be between 1 and 50.", bundle: .module)
            case .invalidAchievementPercent:
                String(localized: "Achievement progress must be between 0 and 100.", bundle: .module)
            }
        }
    }

    /// A player and their entry on the requested leaderboard.
    public struct RankedPlayer {
        /// The player's Game Center display name.
        public let displayName: String
        /// The original GameKit entry, including score, rank and submission date.
        public let leaderboard: GKLeaderboard.Entry
    }

    /// Callbacks waiting for the current authentication attempt to finish.
    private static var authenticationCallbacks: [(Bool) -> Void] = []

    /// Authenticates the local player, presenting Apple's sign-in UI when necessary.
    /// Concurrent requests share the same authentication attempt.
    /// - Parameter completion: Called once on the main actor with the player's authentication state.
    public static func authenticate(completion: @escaping (Bool) -> Void) {
        if GKLocalPlayer.local.isAuthenticated {
            completion(true)
            return
        }

        authenticationCallbacks.append(completion)
        guard authenticationCallbacks.count == 1 else { return }

        #if os(watchOS)
        GKLocalPlayer.local.authenticateHandler = { _ in
            finishAuthentication()
        }
        #else
        GKLocalPlayer.local.authenticateHandler = { controller, _ in
            if let controller {
                if presentAuthentication(controller) { return }
            }
            finishAuthentication()
        }
        #endif
    }

    /// Authenticates the local player and waits for sign-in to finish.
    /// - Returns: Whether the local player is authenticated with Game Center.
    public static func authenticate() async -> Bool {
        await withCheckedContinuation { continuation in
            authenticate { continuation.resume(returning: $0) }
        }
    }

    /// Resolves pending authentication requests after GameKit reports a result.
    private static func finishAuthentication() {
        let callbacks = authenticationCallbacks
        authenticationCallbacks.removeAll()
        let authenticated = GKLocalPlayer.local.isAuthenticated
        for callback in callbacks {
            callback(authenticated)
        }
    }

    #if !os(watchOS)
    /// Shows or hides the system Game Center access point for the authenticated player.
    public static func toggleGameAccessPointView() {
        guard GKLocalPlayer.local.isAuthenticated else { return }
        GKAccessPoint.shared.isActive.toggle()
    }
    #endif

    /// Retrieves the local player's best score for the specified leaderboard.
    /// - Parameter identifier: Leaderboard identifier configured in App Store Connect.
    /// - Returns: The all-time score, or `nil` if the player has no entry.
    /// - Throws: A request error or an error returned by GameKit.
    public static func retrieveScore(identifier: String) async throws -> Int? {
        let leaderboard = try await loadLeaderboard(identifier: identifier)
        let (entry, _) = try await leaderboard.loadEntries(for: [GKLocalPlayer.local], timeScope: .allTime)
        return entry?.score
    }

    /// Retrieves the local player's current rank and rank in the previous recurring leaderboard occurrence.
    /// - Parameter identifier: Leaderboard identifier configured in App Store Connect.
    /// - Returns: Optional ranks. A missing entry or previous occurrence yields `nil`.
    /// - Throws: A request error or an error returned by GameKit.
    public static func retrieveRank(identifier: String) async throws -> (current: Int?, previous: Int?) {
        let leaderboard = try await loadLeaderboard(identifier: identifier)
        let (current, _) = try await leaderboard.loadEntries(for: [GKLocalPlayer.local], timeScope: .allTime)
        guard leaderboard.type == .recurring, let previous = try await leaderboard.loadPreviousOccurrence() else {
            return (current?.rank, nil)
        }
        let (previousEntry, _) = try await previous.loadEntries(for: [GKLocalPlayer.local], timeScope: .allTime)
        return (current?.rank, previousEntry?.rank)
    }

    /// Retrieves the leading players and total participation for an all-time global leaderboard.
    /// - Parameters:
    ///   - identifier: Leaderboard identifier configured in App Store Connect.
    ///   - topPlayers: Number of entries to retrieve, between 1 and 50 inclusive.
    /// - Returns: Ranked players in Game Center order and the total matching player count.
    /// - Throws: A request error or an error returned by GameKit.
    public static func retrieveBestPlayers(
        identifier: String,
        topPlayers: Int
    ) async throws -> (players: [RankedPlayer], totalPlayers: Int) {
        guard (1...50).contains(topPlayers) else { throw RequestError.invalidPlayerCount }
        let leaderboard = try await loadLeaderboard(identifier: identifier)
        let (_, entries, total) = try await leaderboard.loadEntries(
            for: .global,
            timeScope: .allTime,
            range: NSRange(location: 1, length: topPlayers)
        )
        return (entries.map { RankedPlayer(displayName: $0.player.displayName, leaderboard: $0) }, total)
    }

    /// Submits a score for the local player. Game Center applies the leaderboard's scoring rules.
    /// - Parameters:
    ///   - score: The score earned by the player.
    ///   - identifier: Leaderboard identifier configured in App Store Connect.
    /// - Throws: A request error or an error returned by GameKit.
    public static func submitScore(score: Int, identifier: String) async throws {
        try requireAuthentication()
        try await GKLeaderboard.submitScore(
            score,
            context: 0,
            player: GKLocalPlayer.local,
            leaderboardIDs: [identifier]
        )
    }

    /// Reports progress towards a Game Center achievement and enables its completion banner.
    /// - Parameters:
    ///   - identifier: Achievement identifier configured in App Store Connect.
    ///   - percent: Progress from 0 to 100 inclusive. Game Center only accepts increases.
    /// - Throws: A request error or an error returned by GameKit.
    public static func submitAchievement(identifier: String, percent: Double) async throws {
        try requireAuthentication()
        guard (0...100).contains(percent) else { throw RequestError.invalidAchievementPercent }
        let achievement = GKAchievement(identifier: identifier)
        achievement.percentComplete = percent
        achievement.showsCompletionBanner = true
        try await GKAchievement.report([achievement])
    }

    /// Resets progress for every achievement belonging to the local player.
    /// - Important: This removes achievement progress from Game Center.
    /// - Throws: A request error or an error returned by GameKit.
    public static func resetAchievements() async throws {
        try requireAuthentication()
        try await GKAchievement.resetAchievements()
    }

    /// Ensures a Game Center request has an authenticated local player.
    static func requireAuthentication() throws {
        guard GKLocalPlayer.local.isAuthenticated else { throw RequestError.notAuthenticated }
    }

    /// Loads the leaderboard matching an App Store Connect identifier.
    private static func loadLeaderboard(identifier: String) async throws -> GKLeaderboard {
        try requireAuthentication()
        let leaderboards = try await GKLeaderboard.loadLeaderboards(IDs: [identifier])
        guard let leaderboard = leaderboards.first else { throw RequestError.leaderboardNotFound(identifier) }
        return leaderboard
    }
}
