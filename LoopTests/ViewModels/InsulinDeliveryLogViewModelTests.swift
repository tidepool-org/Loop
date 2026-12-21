//
//  InsulinDeliveryLogViewModelTests.swift
//  LoopTests
//
//  Created by Martin Stachon on 2026-10-14.
//  Copyright © 2026 LoopKit Authors. All rights reserved.
//

import XCTest
import LoopAlgorithm
import LoopKit
@testable import Loop

@MainActor
final class InsulinDeliveryLogViewModelTests: XCTestCase {

    class MockAlertIssuer: AlertIssuer {
        func issueAlert(_ alert: LoopKit.Alert) {
        }

        func retractAlert(identifier: LoopKit.Alert.Identifier) {
        }
    }

    private let now = Date()
    private lazy var since = now.addingTimeInterval(.days(-1))

    private let targetRange = LoopQuantity(unit: .milligramsPerDeciliter, doubleValue: 100)...LoopQuantity(unit: .milligramsPerDeciliter, doubleValue: 110)

    private let singleUsePresetName = NSLocalizedString("Single Use Preset", comment: "The title shown for a single use preset")

    private func makeSavedPreset(named name: String) -> TemporaryPreset {
        TemporaryPreset(
            id: "saved-preset-\(name)",
            symbol: .emoji("🏃"),
            name: name,
            settings: TemporaryPresetSettings(targetRange: targetRange, insulinNeedsScaleFactor: 0.8),
            duration: .finite(.hours(1))
        )
    }

    private func makeOverride(context: TemporaryScheduleOverride.Context, startDate: Date, duration: TimeInterval) -> TemporaryScheduleOverride {
        TemporaryScheduleOverride(
            context: context,
            settings: TemporaryPresetSettings(targetRange: targetRange, insulinNeedsScaleFactor: 0.8),
            startDate: startDate,
            duration: .finite(duration),
            enactTrigger: .local,
            syncIdentifier: UUID()
        )
    }

    private func makeHistory(recording overrides: TemporaryScheduleOverride...) -> TemporaryScheduleOverrideHistory {
        let history = TemporaryScheduleOverrideHistory()
        overrides.forEach { history.recordOverride($0, at: $0.startDate) }
        return history
    }

    func testEndedSavedPresetKeepsNameAndIconRecordedAtActivation() {
        let override = makeOverride(context: .preset(makeSavedPreset(named: "Old Name")), startDate: now.addingTimeInterval(.hours(-3)), duration: .hours(1))

        let events = InsulinDeliveryLogViewModel.presetEvents(from: makeHistory(recording: override), since: since, now: now)

        XCTAssertEqual(events.map(\.type), [
            .preset(.enabled, icon: .emoji("🏃"), name: "Old Name"),
            .preset(.disabled, icon: .emoji("🏃"), name: "Old Name")
        ])
        XCTAssertEqual(events.map(\.date), [override.startDate, override.actualEndDate])
    }

    func testEndedSingleUsePresetIsListed() {
        let override = makeOverride(context: .custom, startDate: now.addingTimeInterval(.hours(-3)), duration: .hours(1))

        let events = InsulinDeliveryLogViewModel.presetEvents(from: makeHistory(recording: override), since: since, now: now)

        XCTAssertEqual(events.map(\.type), [
            .preset(.enabled, icon: nil, name: singleUsePresetName),
            .preset(.disabled, icon: nil, name: singleUsePresetName)
        ])
    }

    func testActivityStartedFromPresetListKeepsActivityNameAndIcon() {
        let jogging = ActivityPreset.ActivityType.jogging
        let override = SelectablePreset.activity(ActivityPreset(activityType: jogging, preset: jogging.completeDefaultPreset))
            .createOverride(beginningAt: now.addingTimeInterval(.hours(-3)))

        let events = InsulinDeliveryLogViewModel.presetEvents(from: makeHistory(recording: override), since: since, now: now)

        XCTAssertEqual(events.map(\.type), [
            .preset(.enabled, icon: jogging.symbol, name: jogging.name),
            .preset(.disabled, icon: jogging.symbol, name: jogging.name)
        ])
    }

    func testEndedPreMealPresetIsListed() {
        let override = makeOverride(context: .preMeal, startDate: now.addingTimeInterval(.hours(-3)), duration: .hours(1))
        let preMeal = SelectablePreset.preMeal(range: targetRange)

        let events = InsulinDeliveryLogViewModel.presetEvents(from: makeHistory(recording: override), since: since, now: now)

        XCTAssertEqual(events.map(\.type), [
            .preset(.enabled, icon: preMeal.icon, name: preMeal.name),
            .preset(.disabled, icon: preMeal.icon, name: preMeal.name)
        ])
    }

    func testActivePresetHasNoDisabledEvent() {
        let override = makeOverride(context: .custom, startDate: now.addingTimeInterval(.minutes(-30)), duration: .hours(1))

        let events = InsulinDeliveryLogViewModel.presetEvents(from: makeHistory(recording: override), since: since, now: now)

        XCTAssertEqual(events.map(\.type), [.preset(.enabled, icon: nil, name: singleUsePresetName)])
    }

    func testPresetCancelledBeforeItStartedIsNotListed() {
        let override = makeOverride(context: .custom, startDate: now.addingTimeInterval(.hours(1)), duration: .hours(1))
        let history = TemporaryScheduleOverrideHistory()
        history.recordOverride(override, at: now)
        history.recordOverride(nil, at: now)

        let events = InsulinDeliveryLogViewModel.presetEvents(from: history, since: since, now: now)

        XCTAssertEqual(history.recentEvents.map(\.override.actualEnd), [.deleted])
        XCTAssertTrue(events.isEmpty)
    }

    func testOnlyPresetsEndingWithinTheLogWindowAreListed() {
        let endedBeforeWindow = makeOverride(context: .preset(makeSavedPreset(named: "Before")), startDate: since.addingTimeInterval(.hours(-2)), duration: .hours(1))
        let endedAtWindowStart = makeOverride(context: .preset(makeSavedPreset(named: "At Start")), startDate: since.addingTimeInterval(.minutes(-30)), duration: .minutes(30))

        let events = InsulinDeliveryLogViewModel.presetEvents(from: makeHistory(recording: endedBeforeWindow, endedAtWindowStart), since: since, now: now)

        XCTAssertEqual(events.map(\.type), [
            .preset(.enabled, icon: .emoji("🏃"), name: "At Start"),
            .preset(.disabled, icon: .emoji("🏃"), name: "At Start")
        ])
    }

    func testEventsFromBeforeTheLogWindowAreLeftOut() {
        func event(_ type: InsulinDeliveryLogEvent.EventType, at date: Date) -> InsulinDeliveryLogEvent {
            InsulinDeliveryLogEvent(id: UUID().uuidString, type: type, date: date)
        }
        let beforeWindow = since.addingTimeInterval(-1)
        let atWindowStart = event(.automation(.on), at: since)
        let inWindow = event(.pumpEvent(.insulin(.resumed), nil), at: now)

        let events = InsulinDeliveryLogViewModel.eventsForLog([
            event(.automation(.on), at: beforeWindow),
            event(.pumpEvent(.insulin(.suspended), nil), at: beforeWindow),
            event(.preset(.enabled, icon: nil, name: singleUsePresetName), at: beforeWindow),
            atWindowStart,
            inWindow
        ], since: since)

        XCTAssertEqual(events, [atWindowStart, inWindow])
    }

    func testManualTempBasalRunningIntoTheLogWindowIsListed() {
        func manualTempBasal(endingAt endDate: Date) -> InsulinDeliveryLogEvent {
            InsulinDeliveryLogEvent(
                id: UUID().uuidString,
                type: .pumpEvent(.basal(.manualTempBasal(endDate: endDate), rate: LoopQuantity(unit: .internationalUnitsPerHour, doubleValue: 1)), nil),
                date: since.addingTimeInterval(.hours(-1))
            )
        }
        let runsIntoWindow = manualTempBasal(endingAt: since.addingTimeInterval(.minutes(30)))
        let endsBeforeWindow = manualTempBasal(endingAt: since.addingTimeInterval(.minutes(-30)))

        XCTAssertEqual(InsulinDeliveryLogViewModel.eventsForLog([runsIntoWindow, endsBeforeWindow], since: since), [runsIntoWindow])
    }

    func testFetchDataOnlyListsEventsFromTheLast24Hours() async {
        // Setting automationHistory on LoopDataManager persists it
        let savedAutomationHistory = UserDefaults.standard.automationHistory
        defer { UserDefaults.standard.automationHistory = savedAutomationHistory }

        let preset = makeOverride(context: .custom, startDate: now.addingTimeInterval(.hours(-25)), duration: .hours(3))
        let suspend = DoseEntry(type: .suspend, startDate: now.addingTimeInterval(.hours(-26)), endDate: now.addingTimeInterval(.hours(-23)), value: 0, unit: .units, decisionId: nil)

        let doseStore = MockDoseStore()
        doseStore.doseHistory = [suspend]
        let settingsProvider = MockSettingsProvider(settings: StoredSettings())
        let loopDataManager = LoopDataManager(
            lastLoopCompleted: now,
            temporaryPresetsManager: TemporaryPresetsManager(settingsProvider: settingsProvider, presetHistory: makeHistory(recording: preset)),
            settingsProvider: settingsProvider,
            doseStore: doseStore,
            glucoseStore: MockGlucoseStore(),
            carbStore: MockCarbStore(),
            crashRecoveryManager: CrashRecoveryManager(alertIssuer: MockAlertIssuer()),
            dosingDecisionStore: MockDosingDecisionStore(),
            trustedTimeOffset: { 0 },
            analyticsServicesManager: nil,
            carbAbsorptionModel: .piecewiseLinear
        )
        loopDataManager.automationHistory = [
            AutomationHistoryEntry(startDate: now.addingTimeInterval(.days(-7)), enabled: true),
            AutomationHistoryEntry(startDate: now.addingTimeInterval(.hours(-2)), enabled: false)
        ]

        let viewModel = InsulinDeliveryLogViewModel(loopDataManager: loopDataManager, pumpManager: MockPumpManager())
        await viewModel.fetchData()

        let events = viewModel.logEventDisplays.compactMap { display -> InsulinDeliveryLogEvent? in
            guard case .event(let event) = display else { return nil }
            return event
        }
        XCTAssertEqual(events.map(\.type), [
            .automation(.off(endDate: nil)),
            .preset(.disabled, icon: nil, name: singleUsePresetName),
            .pumpEvent(.insulin(.resumed), suspend)
        ])
        XCTAssertEqual(events.map(\.date), [now.addingTimeInterval(.hours(-2)), preset.actualEndDate, suspend.endDate])
    }

    func testEventsAreGroupedByDayNewestFirst() {
        let today = Calendar.current.startOfDay(for: now)
        let noon = today.addingTimeInterval(.hours(12))
        func event(at date: Date) -> InsulinDeliveryLogEvent {
            InsulinDeliveryLogEvent(id: UUID().uuidString, type: .automation(.on), date: date)
        }
        let lastNight = event(at: today.addingTimeInterval(-1))
        let midnight = event(at: today)
        let morning = event(at: today.addingTimeInterval(.hours(9)))

        let days = InsulinDeliveryLogViewModel.logDays(from: [lastNight, midnight, morning], now: noon)

        XCTAssertEqual(days.map(\.startOfDay), [today, Calendar.current.date(byAdding: .day, value: -1, to: today)!])
        XCTAssertEqual(days.map { events(in: $0) }, [[morning, midnight], [lastNight]])
    }

    func testTempBasalEndingAfterMidnightIsListedToday() {
        let today = Calendar.current.startOfDay(for: now)
        let lateEvening = today.addingTimeInterval(.hours(23.75))
        let tempBasal = InsulinDeliveryLogEvent(
            id: UUID().uuidString,
            type: .pumpEvent(.basal(.manualTempBasal(endDate: lateEvening.addingTimeInterval(.minutes(30))), rate: LoopQuantity(unit: .internationalUnitsPerHour, doubleValue: 1)), nil),
            date: lateEvening
        )

        let days = InsulinDeliveryLogViewModel.logDays(from: [tempBasal], now: lateEvening)

        XCTAssertEqual(days.map(\.startOfDay), [today])
    }

    private func events(in day: InsulinDeliveryLogViewModel.LogDay) -> [InsulinDeliveryLogEvent] {
        day.displays.compactMap { display in
            guard case .event(let event) = display else { return nil }
            return event
        }
    }
}
