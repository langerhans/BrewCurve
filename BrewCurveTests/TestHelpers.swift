import SwiftData
import XCTest
@testable import BrewLog

/// An empty store in memory. Keep it until the end of the test: a context alone doesn't hold on to its store.
func memoryStore() throws -> ModelContainer {
    try ModelContainer(for: Bean.self, Equipment.self, Brew.self, SavedRecipe.self,
                       configurations: ModelConfiguration(isStoredInMemoryOnly: true))
}

extension XCTestCase {
    /// Puts these app settings back after the test.
    func restoreSettings(_ keys: String...) {
        let before = keys.map { UserDefaults.standard.object(forKey: $0) }
        addTeardownBlock { for (key, value) in zip(keys, before) { UserDefaults.standard.set(value, forKey: key) } }
    }
}
