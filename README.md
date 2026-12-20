# GameCenterKit

GameCenterKit is a Swift package for Game Center authentication, leaderboards, achievements, and dashboard presentation.

[![](https://img.shields.io/endpoint?url=https%3A%2F%2Fswiftpackageindex.com%2Fapi%2Fpackages%2F0xWDG%2FGameCenterKit%2Fbadge%3Ftype%3Dplatforms)](https://swiftpackageindex.com/0xWDG/GameCenterKit)

[![](https://img.shields.io/endpoint?url=https%3A%2F%2Fswiftpackageindex.com%2Fapi%2Fpackages%2F0xWDG%2FGameCenterKit%2Fbadge%3Ftype%3Dswift-versions)](https://swiftpackageindex.com/0xWDG/GameCenterKit)

[![Swift Package Manager](https://img.shields.io/badge/SPM-compatible-brightgreen.svg)](https://swift.org/package-manager)

![License](https://img.shields.io/github/license/0xWDG/GameCenterKit)

## Requirements

- Swift 6.0+ (Xcode 16+)
- iOS 16+, macOS 13+, watchOS 9+, tvOS 16+, visionOS 1+

## Installation (Package.swift)

```swift
dependencies: [
    .package(url: "https://github.com/0xWDG/GameCenterKit.git", branch: "main"),
],
targets: [
    .target(name: "MyTarget", dependencies: [
        .product(name: "GameCenterKit", package: "GameCenterKit"),
    ]),
]
```

## Installation (Xcode)

1. In Xcode, open your project and navigate to **File > Swift Packages > Add Package Dependency...**
2. Paste the repository URL (`https://github.com/0xWDG/GameCenterKit`) and click **Next**.
3. Click **Finish**.

## Usage

Enable the Game Center capability in your app and configure your leaderboards and achievements in App Store Connect.

### Authenticate player

Authenticate the local player before using other Game Center features.

```swift
import GameCenterKit

GameCenterKit.authenticate { isAuthenticated in
    print(isAuthenticated)
}
```

Or use async/await:

```swift
let isAuthenticated = await GameCenterKit.authenticate()
```

### Present Game Center

On iOS, macOS, tvOS and visionOS, you can toggle the system access point:

```swift
GameCenterKit.toggleGameAccessPointView()
```

Present the dashboard from a UIKit or AppKit view controller:

```swift
try GameCenterKit.showGameCenter(viewController: self)
```

Present it in a SwiftUI sheet:

```swift
import SwiftUI
import GameCenterKit

struct ContentView: View {
    @State private var isGameCenterOpen = false

    var body: some View {
        Button("Open Game Center") {
            isGameCenterOpen = true
        }
        .sheet(isPresented: $isGameCenterOpen) {
            GameCenterView()
        }
    }
}
```

### Leaderboards

```swift
let identifier = "your-app-leaderboard-id"

let score = try await GameCenterKit.retrieveScore(identifier: identifier)
let (current, previous) = try await GameCenterKit.retrieveRank(identifier: identifier)
let (players, totalPlayers) = try await GameCenterKit.retrieveBestPlayers(
    identifier: identifier,
    topPlayers: 10
)

for player in players {
    print(player.displayName, player.leaderboard.score)
}

try await GameCenterKit.submitScore(score: 10, identifier: identifier)
```

Scores, ranks and top players use all-time leaderboard entries. For recurring leaderboards, the previous rank refers to the previous occurrence. Classic leaderboards have no previous occurrence. Request between 1 and 50 top players.

### Achievements

```swift
try await GameCenterKit.submitAchievement(identifier: "your-app-achievement-id", percent: 10.0)
try await GameCenterKit.resetAchievements()
```

Achievement progress must be between 0 and 100. Resetting achievements clears all progress for the local player.

## Documentation

- [Apple GameKit documentation](https://developer.apple.com/documentation/gamekit/)

## Contact

[https://wesleydegroot.nl](https://wesleydegroot.nl)

Interested learning more about Swift? [Check out my blog](https://wesleydegroot.nl/blog/).