import HealthKit

extension HealthTypeCatalog {
    /// The generated catalog is what the SDK header claims. This is what the
    /// store will actually hand over.
    ///
    /// The two differ: iOS 26.2 declares
    /// `HKCategoryTypeIdentifierEnvironmentalAudioExposureEvent` as available
    /// on iOS, and then `HKObjectType.categoryType(forIdentifier:)` returns nil
    /// for it. Filtering here rather than editing the generated file means the
    /// next SDK's own mismatches are handled the same way, without an edit.
    static let availableQuantities: [QuantityType] = quantities.filter { $0.type != nil }
    static let availableCategories: [CategoryType] = categories.filter { $0.type != nil }
}
