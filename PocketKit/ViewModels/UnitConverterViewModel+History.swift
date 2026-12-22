//
//  UnitConverterViewModel+History.swift
//  PocketKit
//

import Foundation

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

    /// Captures and prepends the current conversion to `history`, skipping consecutive identical entries.
    /// Returns the newly inserted record, or `nil` if the current conversion is invalid or a duplicate of the top entry.
    @discardableResult
    func saveCurrentToHistory() -> ConversionRecord? {
        guard let record = makeRecord() else {
            return nil
        }

        if persistsChanges {
            let result = storage.appendHistoryRecord(record)
            history = result.history
            return result.didInsert ? record : nil
        }

        if let latest = history.first,
           latest.category == record.category,
           latest.fromValue == record.fromValue,
           latest.fromUnit == record.fromUnit,
           latest.toValue == record.toValue,
           latest.toUnit == record.toUnit {
            return nil
        }

        history.insert(record, at: 0)
        if history.count > HistoryStorageService.maxHistoryEntries {
            history = Array(history.prefix(HistoryStorageService.maxHistoryEntries))
        }

        return record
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
