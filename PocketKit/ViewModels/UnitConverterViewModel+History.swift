//
//  UnitConverterViewModel+History.swift
//  PocketKit
//

import Foundation

enum UnitSaveHistoryOutcome: Equatable, Sendable {
    case saved(ConversionRecord)
    case duplicate
    case invalid
}

@MainActor
extension UnitConverterViewModel {
    var filteredHistory: [ConversionRecord] {
        let query = historySearchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else {
            return history
        }

        return history.filter { record in
            record.category.localizedCaseInsensitiveContains(query)
                || record.fromValue.localizedCaseInsensitiveContains(query)
                || record.toValue.localizedCaseInsensitiveContains(query)
                || record.fromUnit.localizedCaseInsensitiveContains(query)
                || record.toUnit.localizedCaseInsensitiveContains(query)
                || record.formattedEquation.localizedCaseInsensitiveContains(query)
        }
    }

    /// Captures and prepends the current conversion to `history`, distinguishing between saved, duplicate, and invalid states.
    @discardableResult
    func saveCurrentToHistoryOutcome() -> UnitSaveHistoryOutcome {
        guard let record = makeRecord() else {
            return .invalid
        }

        if persistsChanges {
            let result = storage.appendHistoryRecord(record)
            history = result.history
            return result.didInsert ? .saved(record) : .duplicate
        }

        if let latest = history.first,
           latest.category == record.category,
           latest.fromValue == record.fromValue,
           latest.fromUnit == record.fromUnit,
           latest.toValue == record.toValue,
           latest.toUnit == record.toUnit,
           latest.storageModeRawValue == record.storageModeRawValue {
            return .duplicate
        }

        history.insert(record, at: 0)
        if history.count > HistoryStorageService.maxHistoryEntries {
            history = Array(history.prefix(HistoryStorageService.maxHistoryEntries))
        }

        return .saved(record)
    }

    /// Captures and prepends the current conversion to `history`, skipping consecutive identical entries.
    /// Returns the newly inserted record, or `nil` if the current conversion is invalid or a duplicate of the top entry.
    @discardableResult
    func saveCurrentToHistory() -> ConversionRecord? {
        switch saveCurrentToHistoryOutcome() {
        case .saved(let record):
            return record
        case .duplicate, .invalid:
            return nil
        }
    }

    func deleteHistoryItem(_ record: ConversionRecord) {
        if persistsChanges {
            history = storage.removeHistoryRecords(ids: [record.id])
        } else {
            history.removeAll { $0.id == record.id }
        }
        selectedHistoryIDs.remove(record.id)
        if history.isEmpty {
            isEditingHistory = false
        }
    }

    func deleteSelectedHistory() {
        let idsToRemove = selectedHistoryIDs
        selectedHistoryIDs.removeAll()
        if persistsChanges {
            history = storage.removeHistoryRecords(ids: idsToRemove)
        } else {
            history.removeAll { idsToRemove.contains($0.id) }
        }
        if history.isEmpty {
            isEditingHistory = false
        }
    }

    func clearHistory() {
        history.removeAll()
        selectedHistoryIDs.removeAll()
        isEditingHistory = false
        if persistsChanges {
            storage.saveHistory(history)
        }
    }

    func copyableValue(for record: ConversionRecord) -> String {
        record.toValue
    }

    func copyableEquation(for record: ConversionRecord) -> String {
        record.formattedEquation
    }
}
