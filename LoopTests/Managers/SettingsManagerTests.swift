//
//  SettingsManager.swift
//  LoopTests
//
//  Created by Pete Schwamb on 12/1/23.
//  Copyright © 2023 LoopKit Authors. All rights reserved.
//

import XCTest
import LoopKit
@testable import Loop

@MainActor
final class SettingsManagerTests: XCTestCase {


    func testChangingMaxBasalUpdatesLoopData() async {

        let persistenceController = PersistenceController.mock()

        let settingsManager = SettingsManager(cacheStore: persistenceController, expireAfter: .days(1), alertMuter: AlertMuter())

        let exp = expectation(description: #function)
        let observer = NotificationCenter.default.addObserver(forName: .LoopDataUpdated, object: nil, queue: nil) { _ in
            exp.fulfill()
        }

        settingsManager.mutateLoopSettings { $0.maximumBasalRatePerHour = 2.0 }

        await fulfillment(of: [exp], timeout: 1.0)
        NotificationCenter.default.removeObserver(observer)
    }

    // MARK: - Custom preset limit

    private func makeSettingsManager(overridePresets: [TemporaryPreset]) -> SettingsManager {
        let settingsManager = SettingsManager(cacheStore: PersistenceController.mock(), expireAfter: .days(1), alertMuter: AlertMuter())
        settingsManager.mutateLoopSettings { $0.overridePresets = overridePresets }
        return settingsManager
    }

    private func makeCustomPresets(count: Int) -> [TemporaryPreset] {
        (0..<count).map { index in
            TemporaryPreset(
                symbol: .emoji("🏃"),
                name: "Preset \(index)",
                settings: TemporaryPresetSettings(targetRange: nil, insulinNeedsScaleFactor: 0.8),
                duration: .finite(.hours(1))
            )
        }
    }

    func testCreatingPresetUpToTheLimit() {
        let presets = makeCustomPresets(count: 24)
        let settingsManager = makeSettingsManager(overridePresets: Array(presets.dropLast()))
        XCTAssertFalse(settingsManager.isCustomPresetLimitReached)

        settingsManager.createPreset(presets.last!)

        XCTAssertEqual(settingsManager.settings.overridePresets, presets)
        XCTAssertTrue(settingsManager.isCustomPresetLimitReached)
    }

    func testCreatingPresetBeyondTheLimitIsRefused() {
        let presets = makeCustomPresets(count: 25)
        let savedPresets = Array(presets.dropLast())
        let settingsManager = makeSettingsManager(overridePresets: savedPresets)

        settingsManager.createPreset(presets.last!)

        XCTAssertEqual(settingsManager.settings.overridePresets, savedPresets)
    }

    func testEditedActivityPresetsDoNotCountTowardsTheLimit() {
        let activityPresets = ActivityPreset.ActivityType.allCases.map(\.completeDefaultPreset)
        let settingsManager = makeSettingsManager(overridePresets: activityPresets + makeCustomPresets(count: 23))
        XCTAssertFalse(settingsManager.isCustomPresetLimitReached)

        settingsManager.createPreset(makeCustomPresets(count: 1)[0])

        XCTAssertTrue(settingsManager.isCustomPresetLimitReached)
    }

    func testDeletingPresetAtTheLimitAllowsCreatingAnother() {
        let presets = makeCustomPresets(count: 24)
        let settingsManager = makeSettingsManager(overridePresets: presets)
        XCTAssertTrue(settingsManager.isCustomPresetLimitReached)

        settingsManager.deletePreset(.custom(presets[0]))

        XCTAssertFalse(settingsManager.isCustomPresetLimitReached)
    }
}
