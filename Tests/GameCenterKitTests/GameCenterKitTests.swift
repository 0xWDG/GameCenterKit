//
//  GameCenterKitTests.swift
//  GameCenterKit
//
//  Created by Wesley de Groot on 2026-12-20.
//  https://wesleydegroot.nl
//  https://github.com/0xWDG/GameCenterKit
//  MIT License
//
import Foundation
import Testing
@testable import GameCenterKit

/// Verifies that SwiftPM includes the Dutch translation and preserves the leaderboard identifier placeholder.
@Test func localizedLeaderboardError() throws {
    let url = try #require(Bundle.module.url(forResource: "nl", withExtension: "lproj"))
    let dutch = try #require(Bundle(url: url))
    let identifier = "highscores"
    let description = String(localized: "Game Center leaderboard \(identifier) was not found.", bundle: dutch)
    #expect(description == "Game Center-klassement highscores is niet gevonden.")
}
