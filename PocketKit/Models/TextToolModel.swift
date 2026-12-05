//
//  TextToolModel.swift
//  PocketKit
//

import Foundation

struct TextStatistics {
    let characterCount: Int
    let characterCountWithoutSpaces: Int
    let wordCount: Int
    let lineCount: Int
    let byteCount: Int

    static var empty: TextStatistics {
        TextStatistics(characterCount: 0, characterCountWithoutSpaces: 0, wordCount: 0, lineCount: 0, byteCount: 0)
    }
}

enum JSONValidationResult: Equatable {
    case idle
    case valid(formatted: String)
    case invalid(error: String)
}

enum Base64Result: Equatable {
    case idle
    case success(String)
    case error(String)
}
