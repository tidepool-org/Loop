//
//  SimpleBolusViewModelTests.swift
//  LoopTests
//
//  Created by Pete Schwamb on 10/12/20.
//  Copyright © 2020 LoopKit Authors. All rights reserved.
//

import XCTest
import HealthKit
import LoopKit
import LoopKitUI
import LoopCore
import LoopAlgorithm

@testable import Loop

@MainActor
class SimpleBolusViewModelTests: XCTestCase {
    
    enum MockError: Error {
        case authentication
    }
    
    var addedGlucose: [NewGlucoseSample] = []
    var addedCarbEntry: NewCarbEntry?
    var storedBolusDecision: BolusDosingDecision?
    var enactedBolus: (units: Double, activationType: BolusActivationType)?
    var currentIOB: InsulinValue = SimpleBolusViewModelTests.noIOB
    var currentRecommendation: Double = 0
    var supportedBolusVolumesPerUnit = 20
    var displayGlucosePreference: DisplayGlucosePreference = DisplayGlucosePreference(displayGlucoseUnit: .milligramsPerDeciliter)

    static var noIOB = InsulinValue(startDate: Date(), value: 0)
    static var someIOB = InsulinValue(startDate: Date(), value: 2.4)
    
    override func setUp() {
        addedGlucose = []
        addedCarbEntry = nil
        enactedBolus = nil
        storedBolusDecision = nil
        currentRecommendation = 0
        supportedBolusVolumesPerUnit = 20
    }

    func testFailedAuthenticationShouldNotSaveDataOrBolus() async {
        let viewModel = SimpleBolusViewModel(delegate: self, displayMealEntry: false, displayGlucosePreference: displayGlucosePreference)
        viewModel.setAuthenticationMethdod { description, completion in
            completion(.failure(MockError.authentication))
        }

        viewModel.enteredBolusString = "3"
        
        let _ = await viewModel.saveAndDeliver()

        XCTAssertNil(enactedBolus)
        XCTAssertNil(addedCarbEntry)
        XCTAssert(addedGlucose.isEmpty)
    }
    
    func testIssuingBolus() async {
        let viewModel = SimpleBolusViewModel(delegate: self, displayMealEntry: false, displayGlucosePreference: displayGlucosePreference)
        viewModel.authenticate = { (description, completion) in
            completion(.success)
        }
        
        viewModel.enteredBolusString = "3"
        
        let _ = await viewModel.saveAndDeliver()

        XCTAssertNil(addedCarbEntry)
        XCTAssert(addedGlucose.isEmpty)
        
        XCTAssertEqual(3.0, enactedBolus?.units)

    }
    
    func testMealCarbsAndManualGlucoseWithRecommendation() async {
        let viewModel = SimpleBolusViewModel(delegate: self, displayMealEntry: false, displayGlucosePreference: displayGlucosePreference)
        viewModel.authenticate = { (description, completion) in
            completion(.success)
        }

        currentRecommendation = 2.5

        viewModel.enteredCarbString = "20"
        viewModel.manualGlucoseString = "180"
        
        let _ = await viewModel.saveAndDeliver()

        XCTAssertEqual(20, addedCarbEntry?.quantity.doubleValue(for: .gram))
        XCTAssertEqual(180, addedGlucose.first?.quantity.doubleValue(for: .milligramsPerDeciliter))
        
        XCTAssertEqual(2.5, enactedBolus?.units)
        
        XCTAssertEqual(storedBolusDecision?.manualBolusRecommendation?.recommendation.amount, 2.5)
        XCTAssertEqual(storedBolusDecision?.carbEntry?.quantity, addedCarbEntry?.quantity)
    }
    
    func testMealCarbsWithUserOverridingRecommendation() async {
        let viewModel = SimpleBolusViewModel(delegate: self, displayMealEntry: false, displayGlucosePreference: displayGlucosePreference)
        viewModel.authenticate = { (description, completion) in
            completion(.success)
        }

        currentRecommendation = 2.5

        // This triggers a recommendation update
        viewModel.enteredCarbString = "20"
        
        XCTAssertEqual("2.5", viewModel.recommendedBolus)
        XCTAssertEqual("2.5", viewModel.enteredBolusString)
        
        viewModel.enteredBolusString = "0.1"

        let _ = await viewModel.saveAndDeliver()

        XCTAssertEqual(20, addedCarbEntry?.quantity.doubleValue(for: .gram))
        
        XCTAssertEqual(0.1, enactedBolus?.units)
        
        XCTAssertEqual(0.1, storedBolusDecision?.manualBolusRequested)
        XCTAssertEqual(2.5, storedBolusDecision?.manualBolusRecommendation?.recommendation.amount)
        XCTAssertEqual(addedCarbEntry?.quantity, storedBolusDecision?.carbEntry?.quantity)
    }

    func testDeleteCarbsRemovesRecommendation() {
        let viewModel = SimpleBolusViewModel(delegate: self, displayMealEntry: false, displayGlucosePreference: displayGlucosePreference)
        viewModel.authenticate = { (description, completion) in
            completion(.success)
        }

        currentRecommendation = 2.5

        viewModel.enteredCarbString = "20"

        XCTAssertEqual("2.5", viewModel.recommendedBolus)
        XCTAssertEqual("2.5", viewModel.enteredBolusString)

        viewModel.enteredCarbString = ""

        XCTAssertEqual("–", viewModel.recommendedBolus)
        XCTAssertEqual("", viewModel.enteredBolusString)
    }

    func testDeleteCurrentGlucoseRemovesRecommendation() {
        let viewModel = SimpleBolusViewModel(delegate: self, displayMealEntry: false, displayGlucosePreference: displayGlucosePreference)
        viewModel.authenticate = { (description, completion) in
            completion(.success)
        }

        currentRecommendation = 3.0

        viewModel.manualGlucoseString = "180"

        XCTAssertEqual("3", viewModel.recommendedBolus)
        XCTAssertEqual("3", viewModel.enteredBolusString)

        viewModel.manualGlucoseString = ""

        XCTAssertEqual("–", viewModel.recommendedBolus)
        XCTAssertEqual("", viewModel.enteredBolusString)
    }

    func testDeleteCurrentGlucoseRemovesActiveInsulin() {
        let viewModel = SimpleBolusViewModel(delegate: self, displayMealEntry: false, displayGlucosePreference: displayGlucosePreference)
        viewModel.authenticate = { (description, completion) in
            completion(.success)
        }

        currentIOB = SimpleBolusViewModelTests.someIOB

        viewModel.manualGlucoseString = "180"

        XCTAssertEqual("2.4", viewModel.activeInsulin)

        viewModel.manualGlucoseString = ""

        XCTAssertNil(viewModel.activeInsulin)
    }

    func testManualGlucoseStringMatchesDisplayGlucoseUnit() {
        // used "260" mg/dL ("14.4" mmol/L) since 14.40 mmol/L -> 259 mg/dL and 14.43 mmol/L -> 260 mg/dL
        let viewModel = SimpleBolusViewModel(delegate: self, displayMealEntry: false, displayGlucosePreference: displayGlucosePreference)
        XCTAssertEqual(viewModel.manualGlucoseString, "")
        viewModel.manualGlucoseString = "260"
        XCTAssertEqual(viewModel.manualGlucoseString, "260")
        self.displayGlucosePreference.unitDidChange(to: .millimolesPerLiter)
        XCTAssertEqual(viewModel.manualGlucoseString, "14.4")
        self.displayGlucosePreference.unitDidChange(to: .milligramsPerDeciliter)
        XCTAssertEqual(viewModel.manualGlucoseString, "260")
        self.displayGlucosePreference.unitDidChange(to: .millimolesPerLiter)
        XCTAssertEqual(viewModel.manualGlucoseString, "14.4")

        viewModel.manualGlucoseString = "14.0"
        XCTAssertEqual(viewModel.manualGlucoseString, "14.0")
        viewModel.manualGlucoseString = "14.4"
        XCTAssertEqual(viewModel.manualGlucoseString, "14.4")
        self.displayGlucosePreference.unitDidChange(to: .milligramsPerDeciliter)
        XCTAssertEqual(viewModel.manualGlucoseString, "259")
    }
    
    func testGlucoseEntryWarnings() {
        let viewModel = SimpleBolusViewModel(delegate: self, displayMealEntry: false, displayGlucosePreference: displayGlucosePreference)

        currentRecommendation = 2
        viewModel.manualGlucoseString = "180"
        XCTAssertNil(viewModel.activeNotice)
        XCTAssert(viewModel.bolusRecommended)
        
        currentRecommendation = 0
        viewModel.manualGlucoseString = "72"
        XCTAssertEqual(viewModel.activeNotice, .glucoseBelowSuspendThreshold)
        XCTAssert(!viewModel.bolusRecommended)
        XCTAssert(!viewModel.actionButtonDisabled)

        viewModel.manualGlucoseString = "69"
        XCTAssertEqual(viewModel.activeNotice, .glucoseBelowRecommendationLimit)
        viewModel.manualGlucoseString = "54"
        XCTAssertEqual(viewModel.activeNotice, .glucoseBelowRecommendationLimit)
        viewModel.manualGlucoseString = "800"
        XCTAssertEqual(viewModel.activeNotice, .glucoseOutOfAllowedInputRange)
        XCTAssert(viewModel.actionButtonDisabled)
        viewModel.manualGlucoseString = "9"
        XCTAssertEqual(viewModel.activeNotice, .glucoseOutOfAllowedInputRange)
        XCTAssert(viewModel.actionButtonDisabled)

        viewModel.manualGlucoseString = ""
        viewModel.enteredCarbString = "400"
        XCTAssertEqual(viewModel.activeNotice, .carbohydrateEntryTooLarge)
        XCTAssert(viewModel.actionButtonDisabled)
    }
    
    func testGlucoseEntryWarningsForMealBolus() {
        let viewModel = SimpleBolusViewModel(delegate: self, displayMealEntry: true, displayGlucosePreference: displayGlucosePreference)
        viewModel.manualGlucoseString = "69"
        viewModel.enteredCarbString = "25"
        XCTAssertEqual(viewModel.activeNotice, .glucoseWarning)
    }
    
    func testOutOfBoundsGlucoseShowsNoRecommendation() {
        let viewModel = SimpleBolusViewModel(delegate: self, displayMealEntry: true, displayGlucosePreference: displayGlucosePreference)
        viewModel.manualGlucoseString = "699"
        XCTAssert(!viewModel.bolusRecommended)
    }
    
    func testOutOfBoundsCarbsShowsNoRecommendation() {
        let viewModel = SimpleBolusViewModel(delegate: self, displayMealEntry: true, displayGlucosePreference: displayGlucosePreference)
        viewModel.enteredCarbString = "400"
        XCTAssert(!viewModel.bolusRecommended)
    }
    
    func testMaxBolusWarnings() {
        let viewModel = SimpleBolusViewModel(delegate: self, displayMealEntry: false, displayGlucosePreference: displayGlucosePreference)
        viewModel.enteredBolusString = "20"
        XCTAssertEqual(viewModel.activeNotice, .maxBolusExceeded)
        
        currentRecommendation = 20
        viewModel.manualGlucoseString = "250"
        viewModel.enteredCarbString = "150"
        XCTAssertEqual(viewModel.recommendedBolus, "20")
        XCTAssertEqual(viewModel.enteredBolusString, "3")
        XCTAssertEqual(viewModel.activeNotice, .recommendationExceedsMaxBolus)
    }

    func testRecommendationShowsPumpDeliveryResolution() {
        let viewModel = SimpleBolusViewModel(delegate: self, displayMealEntry: false, displayGlucosePreference: displayGlucosePreference)
        supportedBolusVolumesPerUnit = 100

        currentRecommendation = 1.21
        viewModel.manualGlucoseString = "250"

        XCTAssertEqual("1.21", viewModel.recommendedBolus)
        XCTAssertEqual("1.21", viewModel.enteredBolusString)
    }

    func testEnteredBolusIsRoundedToSupportedVolumeBeforeAuthentication() async {
        let viewModel = SimpleBolusViewModel(delegate: self, displayMealEntry: false, displayGlucosePreference: displayGlucosePreference)
        var authenticationMessage: String?
        viewModel.authenticate = { (description, completion) in
            authenticationMessage = description
            completion(.success)
        }

        currentRecommendation = 1.2
        viewModel.enteredCarbString = "12"
        viewModel.enteredBolusString = "1.234"

        let _ = await viewModel.saveAndDeliver()

        XCTAssertEqual("Authenticate to Bolus 1.2 Units", authenticationMessage)
        XCTAssertEqual(1.2, enactedBolus?.units)
        XCTAssertEqual(.manualRecommendationAccepted, enactedBolus?.activationType)
        XCTAssertEqual(1.2, storedBolusDecision?.manualBolusRequested)
        XCTAssertEqual(1.2, storedBolusDecision?.manualBolusRecommendation?.recommendation.amount)
    }

    func testBolusBelowSmallestSupportedVolumeIsNotDelivered() async {
        let viewModel = SimpleBolusViewModel(delegate: self, displayMealEntry: false, displayGlucosePreference: displayGlucosePreference)
        var didAuthenticate = false
        viewModel.authenticate = { (description, completion) in
            didAuthenticate = true
            completion(.success)
        }

        viewModel.enteredBolusString = "0.03"

        let saved = await viewModel.saveAndDeliver()

        XCTAssertFalse(saved)
        XCTAssertFalse(didAuthenticate)
        XCTAssertNil(enactedBolus)
        XCTAssertEqual(.bolusTooSmall, viewModel.activeAlert)
    }
}

extension SimpleBolusViewModelTests: SimpleBolusViewModelDelegate {
    func saveGlucose(sample: LoopKit.NewGlucoseSample) async throws -> StoredGlucoseSample {
        addedGlucose.append(sample)
        return sample.asStoredGlucoseSample
    }

    func addCarbEntry(_ carbEntry: NewCarbEntry, replacing replacingEntry: StoredCarbEntry?) async throws -> StoredCarbEntry {
        addedCarbEntry = carbEntry
        let storedCarbEntry = StoredCarbEntry(
            startDate: carbEntry.startDate,
            quantity: carbEntry.quantity,
            uuid: UUID(),
            provenanceIdentifier: UUID().uuidString,
            syncIdentifier: UUID().uuidString,
            syncVersion: 1,
            foodType: carbEntry.foodType,
            absorptionTime: carbEntry.absorptionTime,
            createdByCurrentApp: true,
            userCreatedDate: Date(),
            userUpdatedDate: nil)
        return storedCarbEntry
    }

    func storeManualBolusDosingDecision(_ bolusDosingDecision: BolusDosingDecision, withDate date: Date) async {
        storedBolusDecision = bolusDosingDecision
    }


    func enactBolus(units: Double, decisionId: UUID?, activationType: BolusActivationType) async throws {
        enactedBolus = (units: units, activationType: activationType)
    }


    func insulinOnBoard(at date: Date) async -> InsulinValue? {
        return currentIOB
    }


    func computeSimpleBolusRecommendation(at date: Date, mealCarbs: LoopQuantity?, manualGlucose: LoopQuantity?) -> BolusDosingDecision? {
        var decision = BolusDosingDecision(for: .simpleBolus)
        decision.manualBolusRecommendation = ManualBolusRecommendationWithDate(recommendation: ManualBolusRecommendation(amount: currentRecommendation, notice: .none),
                                                                               date: date)
        decision.insulinOnBoard = currentIOB
        return decision
    }

    // Like PumpManager.roundToSupportedBolusVolume: the largest supported volume that doesn't exceed units
    func roundBolusVolume(units: Double) -> Double {
        let supportedBolusVolumes = (1...(30 * supportedBolusVolumesPerUnit)).map { Double($0) / Double(supportedBolusVolumesPerUnit) }
        return supportedBolusVolumes.last(where: { $0 <= units }) ?? 0
    }


    var maximumBolus: Double? {
        return 3.0
    }
    
    var suspendThreshold: LoopQuantity? {
        return LoopQuantity(unit: .milligramsPerDeciliter, doubleValue: 80)
    }
}
