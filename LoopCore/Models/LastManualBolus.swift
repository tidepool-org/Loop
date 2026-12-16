//
//  LastManualBolus.swift
//  Loop
//
//  Created by Pete Schwamb on 10/10/25.
//  Copyright © 2025 LoopKit Authors. All rights reserved.
//

public struct LastManualBolus: RawRepresentable {
    public typealias RawValue = [String: Any]

    public let amount: Double
    public let startDate: Date

    /// How long after delivery a manual bolus is shown as the last bolus (24 hours).
    public static let visibilityWindow: TimeInterval = 24 * 60 * 60

    public init (amount: Double, startDate: Date) {
        self.amount = amount
        self.startDate = startDate
    }

    /// Whether the bolus is recent enough to show as the last bolus at `date`.
    public func isVisible(at date: Date) -> Bool {
        startDate >= date.addingTimeInterval(-Self.visibilityWindow)
    }

    public init?(rawValue: RawValue) {
        guard let amount = rawValue["amount"] as? Double,
              let startDate = rawValue["startDate"] as? Date else {
            return nil
        }
        self.amount = amount
        self.startDate = startDate
    }

    public var rawValue: [String : Any] {
        ["amount": amount, "startDate": startDate]
    }
}
