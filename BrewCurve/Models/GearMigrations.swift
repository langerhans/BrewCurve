import Foundation
import SwiftData

/// One-time corrections to gear that was added from an older preset.
enum GearMigrations {
    static let zp6Key = "migration.zp6Start55"

    /// The 1Zpresso ZP6 Special's filter starting point is 5.5 now (was 4.5). A grinder that still has the old
    /// preset value gets the new one; one you changed yourself stays as it is.
    static func apply(context: ModelContext, defaults: UserDefaults = .standard) {
        guard !defaults.bool(forKey: zp6Key) else { return }
        let grinders = (try? context.fetch(FetchDescriptor<Equipment>())) ?? []
        for grinder in grinders where grinder.type == .grinder && isZP6(grinder.name) && grinder.grindDefault == 4.5 {
            grinder.grindDefault = 5.5
        }
        try? context.save()
        defaults.set(true, forKey: zp6Key)
    }

    static func isZP6(_ name: String) -> Bool {
        name.lowercased().replacingOccurrences(of: " ", with: "").contains("zp6")
    }
}
