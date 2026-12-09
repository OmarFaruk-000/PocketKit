//
//  HistoryStorageService.swift
//  PocketKit
//
//  Created by Md. Omar Faruk on 12/9/26.
//

import Foundation

final class HistoryStorageService {
    static let shared = HistoryStorageService()
    private let defaults = UserDefaults.standard
    private let historyKey = "conversion_history_data"

    private init() {}

    func saveHistory(_ history: [ConversionRecord]) {
        if let encoded = try? JSONEncoder().encode(history) {
            defaults.set(encoded, forKey: historyKey)
        }
    }

    func loadHistory() -> [ConversionRecord] {
        guard let data = defaults.data(forKey: historyKey) else { return [] }
        return (try? JSONDecoder().decode([ConversionRecord].self, from: data)) ?? []
    }
}
