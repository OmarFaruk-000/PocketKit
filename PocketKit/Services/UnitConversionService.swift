//
//  UnitConversionService.swift
//  PocketKit
//
//  Created by Md. Omar Faruk on 12/9/26.
//

import Foundation

final class UnitConversionService {
    static let shared = UnitConversionService()
    private init() {}

    func convert(value: Double, from: Dimension, to: Dimension) -> Double {
        let measurement = Measurement(value: value, unit: from)
        return measurement.converted(to: to).value
    }
}
