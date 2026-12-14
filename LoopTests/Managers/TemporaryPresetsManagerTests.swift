//
//  TemporaryPresetsManagerTests.swift
//  LoopTests
//
//  Created by Pete Schwamb on 12/11/23.
//  Copyright © 2023 LoopKit Authors. All rights reserved.
//

import XCTest
import LoopKit

@testable import Loop

@MainActor
class TemporaryPresetsManagerTests: XCTestCase {
    private let preMealRange = DoubleRange(minValue: 80, maxValue: 80).quantityRange(for: .milligramsPerDeciliter)
    private let targetRange = DoubleRange(minValue: 95, maxValue: 105)

    private lazy var settings: StoredSettings = {
        var settings = StoredSettings()
        settings.preMealTargetRange = preMealRange
        settings.glucoseTargetRangeSchedule = GlucoseRangeSchedule(
            unit: .milligramsPerDeciliter,
            dailyItems: [.init(startTime: 0, value: targetRange)]
        )
        return settings
    }()

    var manager: TemporaryPresetsManager!

    override func setUp() async throws {
        let settingsProvider = MockSettingsProvider(settings: settings)
        manager = TemporaryPresetsManager(settingsProvider: settingsProvider)
    }

    func testPreMealOverride() {
        let preMealStart = Date()
        manager.enablePreMealOverride(at: preMealStart, for: 1 /* hour */ * 60 * 60)
        let actualPreMealRange = manager.effectiveCorrectionRangeSchedule()?.quantityRange(at: preMealStart.addingTimeInterval(30 /* minutes */ * 60))
        XCTAssertEqual(preMealRange, actualPreMealRange)
    }

    func testPreMealOverrideWithPotentialCarbEntry() {
        let preMealStart = Date()
        manager.enablePreMealOverride(at: preMealStart, for: 1 /* hour */ * 60 * 60)
        let actualRange = manager.effectiveCorrectionRangeSchedule(presumingMealEntry: true)?.value(at: preMealStart.addingTimeInterval(30 /* minutes */ * 60))
        XCTAssertEqual(targetRange, actualRange)
    }

    func testScheduleOverride() {
        let overrideStart = Date()
        let overrideTargetRange = DoubleRange(minValue: 130, maxValue: 150)
        let override = TemporaryScheduleOverride(
            context: .custom,
            settings: TemporaryPresetSettings(
                unit: .milligramsPerDeciliter,
                targetRange: overrideTargetRange
            ),
            startDate: overrideStart,
            duration: .finite(3 /* hours */ * 60 * 60),
            enactTrigger: .local,
            syncIdentifier: UUID()
        )
        manager.scheduleOverride = override
        let actualOverrideRange = manager.effectiveCorrectionRangeSchedule()?.value(at: overrideStart.addingTimeInterval(30 /* minutes */ * 60))
        XCTAssertEqual(actualOverrideRange, overrideTargetRange)
    }

    func testScheduleOverrideWithExpiredPreMealOverride() {
        manager.scheduleOverride = TemporaryScheduleOverride(
            context: .preMeal,
            settings: TemporaryPresetSettings(targetRange: preMealRange),
            startDate: Date(timeIntervalSinceNow: -2 /* hours */ * 60 * 60),
            duration: .finite(1 /* hours */ * 60 * 60),
            enactTrigger: .local,
            syncIdentifier: UUID()
        )

        let overrideStart = Date()
        let overrideTargetRange = DoubleRange(minValue: 130, maxValue: 150)
        let override = TemporaryScheduleOverride(
            context: .custom,
            settings: TemporaryPresetSettings(
                unit: .milligramsPerDeciliter,
                targetRange: overrideTargetRange
            ),
            startDate: overrideStart,
            duration: .finite(3 /* hours */ * 60 * 60),
            enactTrigger: .local,
            syncIdentifier: UUID()
        )
        manager.scheduleOverride = override

        let actualOverrideRange = manager.effectiveCorrectionRangeSchedule()?.value(at: overrideStart.addingTimeInterval(2 /* hours */ * 60 * 60))
        XCTAssertEqual(actualOverrideRange, overrideTargetRange)
    }

    private var now: Date { TestingDate.currentTestingDate() }

    func testScheduleNextPresetReminderSchedulesEveryPresetAtTheSameTime() async {
        let startDate = now.addingTimeInterval(.minutes(10))
        let presets = ["Biking", "Jogging", "Strength Training"].map { makePreset(name: $0, scheduleStartDate: startDate) }
        let alertIssuer = RecordingAlertIssuer()
        manager = makeManager(presets: presets, alertIssuer: alertIssuer)

        await manager.scheduleNextPresetReminder()

        XCTAssertEqual(alertIssuer.issuedAlerts.map(\.identifier), presets.map { manager.scheduledPresetReminderIdentifier(for: $0.id) })
        for alert in alertIssuer.issuedAlerts {
            guard case .delayed(let interval) = alert.trigger else {
                return XCTFail("Expected a delayed trigger for \(alert.identifier)")
            }
            XCTAssertEqual(interval, .minutes(10), accuracy: 5)
        }
    }

    func testScheduleNextPresetReminderSkipsUnscheduledAndPastPresets() async {
        let scheduled = makePreset(name: "Scheduled", scheduleStartDate: now.addingTimeInterval(.minutes(10)))
        let presets = [
            makePreset(name: "Unscheduled", scheduleStartDate: nil),
            makePreset(name: "Past", scheduleStartDate: now.addingTimeInterval(.minutes(-10))),
            scheduled
        ]
        let alertIssuer = RecordingAlertIssuer()
        manager = makeManager(presets: presets, alertIssuer: alertIssuer)

        await manager.scheduleNextPresetReminder()

        XCTAssertEqual(alertIssuer.issuedAlerts.map(\.identifier), [manager.scheduledPresetReminderIdentifier(for: scheduled.id)])
    }

    func testScheduleNextPresetReminderSkipsActiveIndefinitePreset() async {
        let startDate = now.addingTimeInterval(.minutes(10))
        let activePreset = makePreset(name: "Active", scheduleStartDate: startDate, duration: .indefinite)
        let otherPreset = makePreset(name: "Other", scheduleStartDate: startDate)
        let presetHistory = TemporaryScheduleOverrideHistory()
        presetHistory.recordOverride(activePreset.createOverride(enactTrigger: .local, beginningAt: now), at: now)
        let alertIssuer = RecordingAlertIssuer()
        manager = makeManager(presets: [activePreset, otherPreset], alertIssuer: alertIssuer, presetHistory: presetHistory)

        await manager.scheduleNextPresetReminder()

        XCTAssertEqual(alertIssuer.issuedAlerts.map(\.identifier), [manager.scheduledPresetReminderIdentifier(for: otherPreset.id)])
        XCTAssertEqual(alertIssuer.retractedIdentifiers, [manager.scheduledPresetReminderIdentifier(for: otherPreset.id)])
    }

    func testEndingIndefinitePresetSchedulesItsReminder() async {
        let activePreset = makePreset(name: "Active", scheduleStartDate: now.addingTimeInterval(.minutes(10)), duration: .indefinite)
        let presetHistory = TemporaryScheduleOverrideHistory()
        presetHistory.recordOverride(activePreset.createOverride(enactTrigger: .local, beginningAt: now), at: now)
        let alertIssuer = RecordingAlertIssuer()
        manager = makeManager(presets: [activePreset], alertIssuer: alertIssuer, presetHistory: presetHistory)
        await manager.scheduleNextPresetReminder()
        XCTAssertTrue(alertIssuer.issuedAlerts.isEmpty)

        let reminderScheduled = expectation(description: "scheduled reminder issued")
        reminderScheduled.assertForOverFulfill = false
        alertIssuer.onIssue = { _ in reminderScheduled.fulfill() }
        manager.clearOverride()
        await fulfillment(of: [reminderScheduled], timeout: 1)

        XCTAssertEqual(alertIssuer.issuedAlerts.map(\.identifier), [manager.scheduledPresetReminderIdentifier(for: activePreset.id)])
        XCTAssertEqual(alertIssuer.retractedIdentifiers, [
            LoopKit.Alert.Identifier(managerIdentifier: manager.managerIdentifier, alertIdentifier: activePreset.id),
            manager.scheduledPresetReminderIdentifier(for: activePreset.id)
        ])
    }

    func testStartingPresetFromItsReminderKeepsStillActiveReminder() async throws {
        let preset = makePreset(name: "Biking", scheduleStartDate: now.addingTimeInterval(.minutes(10)), duration: .indefinite)
        let alertIssuer = RecordingAlertIssuer()
        manager = makeManager(presets: [preset], alertIssuer: alertIssuer)
        await manager.scheduleNextPresetReminder()
        let reminder = try XCTUnwrap(alertIssuer.issuedAlerts.first)
        alertIssuer.issuedAlerts = []
        alertIssuer.retractedIdentifiers = []

        let stillActiveIssued = expectation(description: "Still Active reminder issued")
        stillActiveIssued.assertForOverFulfill = false
        alertIssuer.onIssue = { _ in stillActiveIssued.fulfill() }
        try await manager.handleAlertAction(actionIdentifier: "startPreset", from: reminder)
        await fulfillment(of: [stillActiveIssued], timeout: 1)

        let stillActiveIdentifier = LoopKit.Alert.Identifier(managerIdentifier: manager.managerIdentifier, alertIdentifier: preset.id)
        XCTAssertEqual(alertIssuer.issuedAlerts.map(\.identifier), [stillActiveIdentifier])
        XCTAssertEqual(alertIssuer.retractedIdentifiers, [reminder.identifier])
        XCTAssertFalse(alertIssuer.retractedIdentifiers.contains(stillActiveIdentifier))
    }

    private func makePreset(name: String, scheduleStartDate: Date?, duration: TemporaryScheduleOverride.Duration = .finite(.hours(1))) -> TemporaryPreset {
        TemporaryPreset(
            symbol: nil,
            name: name,
            settings: TemporaryPresetSettings(unit: .milligramsPerDeciliter, targetRange: DoubleRange(minValue: 130, maxValue: 150)),
            duration: duration,
            scheduleStartDate: scheduleStartDate
        )
    }

    private func makeManager(presets: [TemporaryPreset], alertIssuer: AlertIssuer, presetHistory: TemporaryScheduleOverrideHistory = TemporaryScheduleOverrideHistory()) -> TemporaryPresetsManager {
        var settings = self.settings
        settings.overridePresets = presets
        return TemporaryPresetsManager(settingsProvider: MockSettingsProvider(settings: settings), alertIssuer: alertIssuer, presetHistory: presetHistory)
    }

    private class RecordingAlertIssuer: AlertIssuer {
        var issuedAlerts: [LoopKit.Alert] = []
        var retractedIdentifiers: [LoopKit.Alert.Identifier] = []
        var onIssue: ((LoopKit.Alert) -> Void)?

        func issueAlert(_ alert: LoopKit.Alert) {
            issuedAlerts.append(alert)
            onIssue?(alert)
        }

        func retractAlert(identifier: LoopKit.Alert.Identifier) {
            retractedIdentifiers.append(identifier)
        }
    }
}
