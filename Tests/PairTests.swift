import Foundation

// Exercise the plist transformations with synthetic data only. Never load a
// user's wallpaper store, call apply(), or restart WallpaperAgent in tests.
@main
struct PairTests {
    static let options = Data([1, 2, 3, 4])
    static let instant = Date(timeIntervalSince1970: 1_700_000_000)

    static func entry(provider: String = "default", asset: String? = nil) throws -> Dict {
        let configuration = try asset.map { try packed(["assetID": $0]) } ?? Data()
        let choice: Dict = [
            "Provider": provider, "Configuration": configuration, "Files": [String](),
        ]
        let content: Dict = [
            "Choices": [choice], "EncodedOptionValues": options, "Shuffle": "$null",
        ]
        return ["Type": "linked", "Linked": ["Content": content]]
    }

    static func fixture() throws -> Dict {
        var result: Dict = ["Spaces": Dict(), "Displays": Dict()]
        for key in roots { result[key] = try entry() }
        return result
    }

    static func expectRejection(_ index: Dict, _ label: String) throws {
        do {
            try validateLayout(index)
        } catch is Problem {
            return
        }
        throw Problem("Unexpectedly accepted \(label)")
    }

    static func main() throws {
        var index = try fixture()
        try validateLayout(index)
        for scene in [Scene.sunset, .night, .sunset] {
            for key in roots {
                var field = try Entry(index[key])
                index[key] = try field.select(scene, at: instant)
            }
            index = try plist(packed(index))
            try validateLayout(index)
            for key in roots {
                let current = try Entry(index[key])
                try require(current.scene == scene, "Wrong aerial after round trip")
                try require(current.name == provider, "Wrong provider")
                try require(current.content["EncodedOptionValues"] as? Data == options, "Options changed")
                try require(current.content["Shuffle"] as? String == "$null", "Shuffle changed")
                try require(current.linked["LastSet"] as? Date == instant, "Missing timestamp")
            }
        }
        print("PASS  Sunset and night round trips preserve wallpaper options")

        for key in ["Spaces", "Displays"] {
            var custom = try fixture()
            custom[key] = ["separate": Dict()]
            try expectRejection(custom, key)
        }
        for key in roots {
            var custom = try fixture()
            custom[key] = try entry(provider: "com.apple.wallpaper.choice.image")
            try expectRejection(custom, "a custom picture")
            custom[key] = try entry(provider: provider, asset: "unrelated-aerial")
            try expectRejection(custom, "a different aerial")
            custom[key] = ["Type": "individual"]
            try expectRejection(custom, "independent screen saver")
            custom[key] = ["Type": "linked", "Linked": ["Content": ["Choices": [Dict(), Dict()]]]]
            try expectRejection(custom, "multiple choices")
            custom.removeValue(forKey: key)
            try expectRejection(custom, "missing key")
        }
        print("PASS  Custom and incomplete configurations are left alone")
    }
}
