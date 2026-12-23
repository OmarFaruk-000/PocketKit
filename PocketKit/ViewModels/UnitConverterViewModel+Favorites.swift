//
//  UnitConverterViewModel+Favorites.swift
//  PocketKit
//

import Foundation

@MainActor
extension UnitConverterViewModel {
    private var effectiveFavoriteStorageModeRawValue: String {
        selectedCategory == .digitalStorage
            ? digitalStorageMode.rawValue
            : DigitalStorageMode.siDecimal.rawValue
    }

    var currentPairSignature: String {
        "\(selectedCategory.rawValue)|\(effectiveFavoriteStorageModeRawValue)|\(fromUnit.id)->\(toUnit.id)"
    }

    var isCurrentPairPinned: Bool {
        let signature = currentPairSignature
        return pinnedPairs.contains { $0.pairSignature == signature }
    }

    @discardableResult
    func pinCurrentPair() -> PinnedConversionPair? {
        let signature = currentPairSignature
        if let existing = pinnedPairs.first(where: { $0.pairSignature == signature }) {
            return existing
        }

        let pair = PinnedConversionPair(
            categoryRawValue: selectedCategory.rawValue,
            fromUnitID: fromUnit.id,
            toUnitID: toUnit.id,
            fromUnitName: fromUnit.name,
            toUnitName: toUnit.name,
            fromSymbol: fromUnit.symbol,
            toSymbol: toUnit.symbol,
            storageModeRawValue: effectiveFavoriteStorageModeRawValue
        )

        pinnedPairs.insert(pair, at: 0)
        if persistsChanges {
            storage.saveFavorites(pinnedPairs)
        }

        return pair
    }

    func unpinPair(id: UUID) {
        let originalCount = pinnedPairs.count
        pinnedPairs.removeAll { $0.id == id }
        if persistsChanges, pinnedPairs.count != originalCount {
            storage.saveFavorites(pinnedPairs)
        }
    }

    func unpinPair(_ pair: PinnedConversionPair) {
        unpinPair(id: pair.id)
    }

    func togglePinCurrentPair() {
        let signature = currentPairSignature
        if pinnedPairs.contains(where: { $0.pairSignature == signature }) {
            pinnedPairs.removeAll { $0.pairSignature == signature }
            if persistsChanges {
                storage.saveFavorites(pinnedPairs)
            }
        } else {
            pinCurrentPair()
        }
    }

    func applyPinnedPair(_ pair: PinnedConversionPair) {
        guard let targetCategory = ConversionCategory(rawValue: pair.categoryRawValue) else {
            return
        }

        let preChangeSnapshot = currentSnapshot()
        let wasLengthFeetSource = (selectedCategory == .length && fromUnit.symbol == "ft")

        performBatchUpdate {
            selectedCategory = targetCategory

            if targetCategory == .digitalStorage,
               let mode = DigitalStorageMode(rawValue: pair.storageModeRawValue) {
                digitalStorageMode = mode
            }

            let units = currentUnits
            if let fromIndex = units.firstIndex(where: { $0.id == pair.fromUnitID })
                ?? targetCategory.unitIndex(
                    matchingStoredName: pair.fromUnitName,
                    mode: digitalStorageMode,
                    includeCrossStandard: true
                ) {
                fromUnitIndex = fromIndex
            } else {
                fromUnitIndex = 0
            }

            if let toIndex = units.firstIndex(where: { $0.id == pair.toUnitID })
                ?? targetCategory.unitIndex(
                    matchingStoredName: pair.toUnitName,
                    mode: digitalStorageMode,
                    includeCrossStandard: true
                ) {
                toUnitIndex = toIndex
            } else {
                toUnitIndex = units.count > 1 ? 1 : 0
            }

            if wasLengthFeetSource,
               let normalized = normalizedValueIfLeavingFeetInches(
                   fromValueString,
                   newCategory: selectedCategory,
                   newFromUnit: fromUnit
               ) {
                fromValueString = normalized
            }

            resetActiveInputSideToSource()
        }

        if currentSnapshot() != preChangeSnapshot {
            recordUndoSnapshot(preChangeSnapshot)
        }

        convertFromSource()
        syncPreferencesFromCurrentState()
    }

    func movePinnedPair(from sourceIndex: Int, to destinationIndex: Int) {
        guard pinnedPairs.indices.contains(sourceIndex),
              pinnedPairs.indices.contains(destinationIndex),
              sourceIndex != destinationIndex else {
            return
        }

        let movedPair = pinnedPairs.remove(at: sourceIndex)
        pinnedPairs.insert(movedPair, at: destinationIndex)

        if persistsChanges {
            storage.saveFavorites(pinnedPairs)
        }
    }
}
