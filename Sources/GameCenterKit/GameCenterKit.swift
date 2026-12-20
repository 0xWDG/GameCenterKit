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

    /// Whether Game Center currently recognizes the local player, including after an account change.
    public static var isAuthenticated: Bool { GKLocalPlayer.local.isAuthenticated }

    /// The signed-in player, with their display name, game-scoped identifier and account restrictions.
    /// A signed-out player has no usable profile.
    public static var localPlayer: GKLocalPlayer? {
        isAuthenticated ? GKLocalPlayer.local : nil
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
    /// - Parameters:
    ///   - identifier: Leaderboard identifier configured in App Store Connect.
    ///   - timeScope: Time period for classic leaderboards; recurring leaderboards use their current occurrence.
    /// - Returns: The best score, or `nil` if the player has no entry.
    /// - Throws: A request error or an error returned by GameKit.
    public static func retrieveScore(
        identifier: String,
        timeScope: GKLeaderboard.TimeScope = .allTime
    ) async throws -> Int? {
        try await retrieveEntry(identifier: identifier, timeScope: timeScope)?.score
    }

    /// Retrieves the local player's entry, including its formatted score, rank, date and developer context.
    /// - Parameters:
    ///   - identifier: Leaderboard identifier configured in App Store Connect.
    ///   - timeScope: Time period for classic leaderboards.
    /// - Returns: The matching entry, or `nil` if no score has been submitted.
    /// - Throws: A request error or an error returned by GameKit.
    public static func retrieveEntry(
        identifier: String,
        timeScope: GKLeaderboard.TimeScope = .allTime
    ) async throws -> GKLeaderboard.Entry? {
        let leaderboard = try await loadLeaderboard(identifier: identifier)
        let (entry, _) = try await leaderboard.loadEntries(for: [GKLocalPlayer.local], timeScope: timeScope)
        return entry
    }

    /// Retrieves the local player's current rank and rank in the previous recurring leaderboard occurrence.
    /// - Parameters:
    ///   - identifier: Leaderboard identifier configured in App Store Connect.
    ///   - timeScope: Time period for classic leaderboards.
    /// - Returns: Optional ranks. A missing entry or previous occurrence yields `nil`.
    /// - Throws: A request error or an error returned by GameKit.
    public static func retrieveRank(
        identifier: String,
        timeScope: GKLeaderboard.TimeScope = .allTime
    ) async throws -> (current: Int?, previous: Int?) {
        let leaderboard = try await loadLeaderboard(identifier: identifier)
        let (current, _) = try await leaderboard.loadEntries(for: [GKLocalPlayer.local], timeScope: timeScope)
        guard leaderboard.type == .recurring, let previous = try await leaderboard.loadPreviousOccurrence() else {
            return (current?.rank, nil)
        }
        let (previousEntry, _) = try await previous.loadEntries(for: [GKLocalPlayer.local], timeScope: .allTime)
        return (current?.rank, previousEntry?.rank)
    }

    /// Retrieves ranked players and the total participation for a selected leaderboard scope.
    /// - Parameters:
    ///   - identifier: Leaderboard identifier configured in App Store Connect.
    ///   - topPlayers: Number of entries to retrieve, between 1 and 50 inclusive.
    ///   - playerScope: Global players or the local player's friends.
    ///   - timeScope: Time period for classic leaderboards.
    /// - Returns: Ranked players in Game Center order and the total matching player count.
    /// - Throws: A request error or an error returned by GameKit.
    public static func retrieveBestPlayers(
        identifier: String,
        topPlayers: Int,
        playerScope: GKLeaderboard.PlayerScope = .global,
        timeScope: GKLeaderboard.TimeScope = .allTime
    ) async throws -> (players: [RankedPlayer], totalPlayers: Int) {
        guard (1...50).contains(topPlayers) else { throw RequestError.invalidPlayerCount }
        let leaderboard = try await loadLeaderboard(identifier: identifier)
        let (_, entries, total) = try await leaderboard.loadEntries(
            for: playerScope,
            timeScope: timeScope,
            range: NSRange(location: 1, length: topPlayers)
        )
        return (entries.map { RankedPlayer(displayName: $0.player.displayName, leaderboard: $0) }, total)
    }

    /// Submits a score for the local player. Game Center applies the leaderboard's scoring rules.
    /// - Parameters:
    ///   - score: The score earned by the player.
    ///   - identifier: Leaderboard identifier configured in App Store Connect.
    ///   - context: Optional game-specific metadata stored with the score.
    /// - Throws: A request error or an error returned by GameKit.
    public static func submitScore(score: Int, identifier: String, context: Int = 0) async throws {
        try await submitScore(score: score, identifiers: [identifier], context: context)
    }

    /// Submits the same score and metadata to multiple leaderboards in one Game Center request.
    /// - Parameters:
    ///   - score: The score earned by the player.
    ///   - identifiers: Leaderboard identifiers configured in App Store Connect.
    ///   - context: Game-specific metadata stored with the score.
    /// - Throws: A request error or an error returned by GameKit.
    public static func submitScore(score: Int, identifiers: [String], context: Int = 0) async throws {
        try requireAuthentication()
        try await GKLeaderboard.submitScore(
            score,
            context: context,
            player: GKLocalPlayer.local,
            leaderboardIDs: identifiers
        )
    }

    /// Reports progress towards a Game Center achievement.
    /// - Parameters:
    ///   - identifier: Achievement identifier configured in App Store Connect.
    ///   - percent: Progress from 0 to 100 inclusive. Game Center only accepts increases.
    ///   - showsCompletionBanner: Whether Game Center shows its banner when the achievement completes.
    /// - Throws: A request error or an error returned by GameKit.
    public static func submitAchievement(
        identifier: String,
        percent: Double,
        showsCompletionBanner: Bool = true
    ) async throws {
        try requireAuthentication()
        guard (0...100).contains(percent) else { throw RequestError.invalidAchievementPercent }
        let achievement = GKAchievement(identifier: identifier)
        achievement.percentComplete = percent
        achievement.showsCompletionBanner = showsCompletionBanner
        try await GKAchievement.report([achievement])
    }

    /// Loads the local player's reported achievements for displaying progress and completion status.
    /// Achievements with no reported progress may be absent from the returned array.
    /// - Throws: A request error or an error returned by GameKit.
    public static func retrieveAchievements() async throws -> [GKAchievement] {
        try requireAuthentication()
        return try await GKAchievement.loadAchievements()
    }

    /// Returns the local player's progress for an achievement.
    /// - Parameter identifier: Achievement identifier configured in App Store Connect.
    /// - Returns: The reported progress, or zero when no progress has been reported.
    /// - Throws: A request error or an error returned by GameKit.
    public static func retrieveAchievementProgress(identifier: String) async throws -> Double {
        try await retrieveAchievements().first { $0.identifier == identifier }?.percentComplete ?? 0
    }

    /// Loads achievement metadata configured in App Store Connect, including descriptions and point values.
    /// - Throws: A request error or an error returned by GameKit.
    public static func retrieveAchievementDescriptions() async throws -> [GKAchievementDescription] {
        try requireAuthentication()
        return try await GKAchievementDescription.loadAchievementDescriptions()
    }

    /// Loads the game's available leaderboards for discovery and displaying names or recurrence information.
    /// - Parameter identifiers: A list of App Store Connect identifiers, or `nil` to load all leaderboards.
    /// - Throws: A request error or an error returned by GameKit.
    public static func retrieveLeaderboards(identifiers: [String]? = nil) async throws -> [GKLeaderboard] {
        try requireAuthentication()
        return try await GKLeaderboard.loadLeaderboards(IDs: identifiers)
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
        let leaderboards = try await retrieveLeaderboards(identifiers: [identifier])
        guard let leaderboard = leaderboards.first else { throw RequestError.leaderboardNotFound(identifier) }
        return leaderboard
    }
}
