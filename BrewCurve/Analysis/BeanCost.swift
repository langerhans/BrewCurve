import Foundation

/// What the coffee in a cup costs, from the price of the bag. Same rules as `BeanCost` on Android.
enum BeanCost {
    /// Until the beans were brewed once.
    static let usualDose = 15.0

    /// Nil without a price, a bag weight or a dose.
    static func of(dose: Double, price: Double?, bagWeight: Double) -> Double? {
        guard let price, price > 0, bagWeight > 0, dose > 0 else { return nil }
        return price * dose / bagWeight
    }

    /// In the currency of the device's region ("€0.90", "0,90 €"); just the number when the region is unknown.
    static func text(_ value: Double, locale: Locale = Lang.locale) -> String {
        guard let currency = locale.currency?.identifier else { return num(String(format: "%.2f", value)) }
        return value.formatted(.currency(code: currency).locale(locale))
    }

    /// "€", or nothing when the region is unknown.
    static func symbol(locale: Locale = Lang.locale) -> String { locale.currency == nil ? "" : locale.currencySymbol ?? "" }
}
