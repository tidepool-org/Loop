//
//  InAppModalAlertSchedulerTests.swift
//  LoopTests
//
//  Created by Rick Pasetto on 4/15/20.
//  Copyright © 2020 LoopKit Authors. All rights reserved.
//

import LoopKit
import XCTest
@testable import Loop

@MainActor
class InAppModalAlertSchedulerTests: XCTestCase {
    
    class MockAlertAction: UIAlertAction {
        typealias Handler = ((UIAlertAction) -> Void)
        var handler: Handler?
        var mockTitle: String?
        var mockStyle: Style
        convenience init(title: String?, style: Style, handler: Handler?) {
            self.init()
            
            mockTitle = title
            mockStyle = style
            self.handler = handler
        }
        override init() {
            mockStyle = .default
            super.init()
        }
        func callHandler() {
            handler?(self)
        }
    }
    
    class MockAlertManagerResponder: AlertManagerResponder {
        var alertAcknowledgedExectation: XCTestExpectation?
        var identifierAcknowledged: Alert.Identifier?
        func acknowledgeAlert(identifier: Alert.Identifier) {
            identifierAcknowledged = identifier
            alertAcknowledgedExectation?.fulfill()
        }
        func userDidSelectAction(alertIdentifier: LoopKit.Alert.Identifier, actionIdentifier: String) async throws { }
    }
    
    class MockViewController: UIViewController, AlertPresenter {

        var alertPresentedExpectation: XCTestExpectation?
        var alertDismissedExpectation: XCTestExpectation?


        var viewControllerPresented: UIViewController?
        var alertDismissed: UIAlertController?

        func present(_ viewControllerToPresent: UIViewController, animated flag: Bool) async {
            viewControllerPresented = viewControllerToPresent
            alertPresentedExpectation?.fulfill()
        }

        func dismissTopMost(animated: Bool) async { }
        func dismissAlert(_ alertToDismiss: UIAlertController, animated: Bool) async {
            alertDismissed = alertToDismiss
            alertDismissedExpectation?.fulfill()
        }
    }

    // Takes a while to present, like UIKit animating an alert in
    class SlowAlertPresenter: AlertPresenter {
        var presentedTitles: [String?] = []
        var presentationsInProgress = 0
        var maxPresentationsInProgress = 0
        var expectedPresentationCount = 0
        var allPresentedExpectation: XCTestExpectation?

        func present(_ viewControllerToPresent: UIViewController, animated flag: Bool) async {
            presentationsInProgress += 1
            maxPresentationsInProgress = max(maxPresentationsInProgress, presentationsInProgress)
            try? await Task.sleep(for: .milliseconds(50))
            presentationsInProgress -= 1
            presentedTitles.append(viewControllerToPresent.title)
            if presentedTitles.count == expectedPresentationCount {
                allPresentedExpectation?.fulfill()
            }
        }

        func dismissTopMost(animated: Bool) async { }
        func dismissAlert(_ alertToDismiss: UIAlertController, animated: Bool) async { }
    }

    static let managerIdentifier = "managerIdentifier"
    let alertIdentifier = Alert.Identifier(managerIdentifier: managerIdentifier, alertIdentifier: "bar")
    let foregroundContent = Alert.Content(title: "FOREGROUND", body: "foreground", acknowledgeActionButtonLabel: "")
    let backgroundContent = Alert.Content(title: "BACKGROUND", body: "background", acknowledgeActionButtonLabel: "")

    var timerCreatedExepctation: XCTestExpectation?

    var mockTimer: Timer?
    var currentDate = Date()
    var mockTimerTimeInterval: TimeInterval?
    var mockTimerRepeats: Bool?
    var mockAlertManagerResponder: MockAlertManagerResponder!
    var mockViewController: MockViewController!
    var inAppModalAlertScheduler: InAppModalAlertScheduler!
    
    override func setUp() async throws {
        mockAlertManagerResponder = MockAlertManagerResponder()
        mockViewController = MockViewController()

        let newTimerFunc: InAppModalAlertScheduler.TimerFactoryFunction = { timeInterval, repeats, block in
            let timer = Timer(timeInterval: timeInterval, repeats: repeats) { _ in block?() }
            self.mockTimer = timer
            self.mockTimerTimeInterval = timeInterval
            self.mockTimerRepeats = repeats
            self.timerCreatedExepctation?.fulfill()
            return timer
        }
        inAppModalAlertScheduler = InAppModalAlertScheduler(alertPresenter: mockViewController,
                                                            alertManagerResponder: mockAlertManagerResponder,
                                                            newActionFunc: MockAlertAction.init,
                                                            newTimerFunc: newTimerFunc,
                                                            now: { self.currentDate })
    }
    
    func testIssueImmediateAlert() {
        let alert = Alert(identifier: alertIdentifier, foregroundContent: foregroundContent, backgroundContent: backgroundContent, trigger: .immediate)
        inAppModalAlertScheduler.scheduleAlert(alert)
        
        waitOnMain()
        let alertController = mockViewController.viewControllerPresented as? UIAlertController
        XCTAssertNotNil(alertController)
        XCTAssertEqual("FOREGROUND", alertController?.title)
    }
    
    func testIssueImmediateAlertWithSound() {
        let soundName = "soundName"
        let alert = Alert(identifier: alertIdentifier,
                          foregroundContent: foregroundContent,
                          backgroundContent: backgroundContent,
                          trigger: .immediate,
                          sound: .sound(name: soundName))
        inAppModalAlertScheduler.scheduleAlert(alert)
        
        waitOnMain()
        let alertController = mockViewController.viewControllerPresented as? UIAlertController
        XCTAssertNotNil(alertController)
        XCTAssertEqual("FOREGROUND", alertController?.title)
    }
    
    func testIssueImmediateAlertWithVibrate() {
        let alert = Alert(identifier: alertIdentifier,
                          foregroundContent: foregroundContent,
                          backgroundContent: backgroundContent,
                          trigger: .immediate,
                          sound: .vibrate)
        inAppModalAlertScheduler.scheduleAlert(alert)
        
        waitOnMain()
        let alertController = mockViewController.viewControllerPresented as? UIAlertController
        XCTAssertNotNil(alertController)
        XCTAssertEqual("FOREGROUND", alertController?.title)
    }

    @MainActor
    func testRemoveImmediateAlert() async {
        mockViewController.alertPresentedExpectation = expectation(description: "alert presented")
        let alert = Alert(identifier: alertIdentifier, foregroundContent: foregroundContent, backgroundContent: backgroundContent, trigger: .immediate)
        inAppModalAlertScheduler.scheduleAlert(alert)

        await fulfillment(of: [mockViewController.alertPresentedExpectation!])
        let alertControllerPresented = mockViewController.viewControllerPresented as? UIAlertController
        XCTAssertNotNil(alertControllerPresented)

        mockViewController.alertDismissedExpectation = expectation(description: "alert dismissed")

        await inAppModalAlertScheduler.removePresentedAlert(identifier: alert.identifier)

        await fulfillment(of: [mockViewController.alertDismissedExpectation!])
        let alertDimissed = mockViewController.alertDismissed
        XCTAssertNotNil(alertDimissed)
    }
    
    func testIssueImmediateAlertTwiceOnlyOneShows() {
        let alert = Alert(identifier: alertIdentifier, foregroundContent: foregroundContent, backgroundContent: backgroundContent, trigger:
            .immediate)
        inAppModalAlertScheduler.scheduleAlert(alert)
        
        waitOnMain()
        mockViewController.viewControllerPresented = nil
        inAppModalAlertScheduler.scheduleAlert(alert)
        XCTAssertNil(mockViewController.viewControllerPresented)
    }
    
    private func immediateAlert(named name: String) -> Alert {
        let content = Alert.Content(title: name, body: name, acknowledgeActionButtonLabel: "")
        return Alert(identifier: Alert.Identifier(managerIdentifier: Self.managerIdentifier, alertIdentifier: name), foregroundContent: content, backgroundContent: content, trigger: .immediate)
    }

    func testAlertsIssuedTogetherArePresentedOneAtATime() async {
        let presenter = SlowAlertPresenter()
        presenter.expectedPresentationCount = 3
        presenter.allPresentedExpectation = expectation(description: "all alerts presented")
        let scheduler = InAppModalAlertScheduler(alertPresenter: presenter, alertManagerResponder: mockAlertManagerResponder, newActionFunc: MockAlertAction.init)

        for name in ["first", "second", "third"] {
            scheduler.scheduleAlert(immediateAlert(named: name))
        }

        await fulfillment(of: [presenter.allPresentedExpectation!], timeout: 2)
        XCTAssertEqual(["first", "second", "third"], presenter.presentedTitles)
        XCTAssertEqual(1, presenter.maxPresentationsInProgress)
    }

    func testAlertRetractedWhileWaitingToPresentIsNotPresented() async {
        let presenter = SlowAlertPresenter()
        presenter.expectedPresentationCount = 2
        presenter.allPresentedExpectation = expectation(description: "remaining alerts presented")
        let scheduler = InAppModalAlertScheduler(alertPresenter: presenter, alertManagerResponder: mockAlertManagerResponder, newActionFunc: MockAlertAction.init)

        for name in ["first", "second", "third"] {
            scheduler.scheduleAlert(immediateAlert(named: name))
        }
        await scheduler.unscheduleAlert(identifier: immediateAlert(named: "second").identifier)

        await fulfillment(of: [presenter.allPresentedExpectation!], timeout: 2)
        XCTAssertEqual(["first", "third"], presenter.presentedTitles)
    }

    func testIssueImmediateAlertWithoutForegroundContentDoesNothing() {
        let alert = Alert(identifier: alertIdentifier, foregroundContent: nil, backgroundContent: backgroundContent, trigger: .immediate)
        inAppModalAlertScheduler.scheduleAlert(alert)
        
        waitOnMain()
        XCTAssertNil(mockViewController.viewControllerPresented)
    }
    
    func testIssueImmediateAlertAcknowledgement() {
        let alert = Alert(identifier: alertIdentifier, foregroundContent: foregroundContent, backgroundContent: backgroundContent, trigger: .immediate)
        inAppModalAlertScheduler.scheduleAlert(alert)
        waitOnMain()
        let action = (mockViewController.viewControllerPresented as? UIAlertController)?.actions[0] as? MockAlertAction
        XCTAssertNotNil(action)
        mockAlertManagerResponder.alertAcknowledgedExectation = expectation(description: "alert acknowledged")
        XCTAssertNil(mockAlertManagerResponder.identifierAcknowledged)
        action?.callHandler()
        wait(for: [mockAlertManagerResponder.alertAcknowledgedExectation!])
        XCTAssertEqual(alertIdentifier, mockAlertManagerResponder.identifierAcknowledged)
    }
    
    func testIssueDelayedAlert() {
        let alert = Alert(identifier: alertIdentifier, foregroundContent: foregroundContent, backgroundContent: backgroundContent, trigger: .delayed(interval: 0.1))
        inAppModalAlertScheduler.scheduleAlert(alert)
        
        waitOnMain()
        // Timer should be created but won't fire yet
        XCTAssertNil(mockViewController.viewControllerPresented)
        XCTAssertNotNil(mockTimer)
        XCTAssertEqual(0.1, mockTimerTimeInterval)
        XCTAssert(mockTimerRepeats == false)
        mockTimer?.fire()
        
        waitOnMain()
        let alertController = mockViewController.viewControllerPresented as? UIAlertController
        XCTAssertNotNil(alertController)
        XCTAssertEqual("FOREGROUND", alertController?.title)
    }
    
    func testIssueDelayedAlertTwiceOnlyOneWorks() {
        let alert = Alert(identifier: alertIdentifier, foregroundContent: foregroundContent, backgroundContent: backgroundContent, trigger: .delayed(interval: 0.1))
        inAppModalAlertScheduler.scheduleAlert(alert)
        
        waitOnMain()
        guard let firstTimer = mockTimer else { XCTFail(); return }
        mockTimer = nil
        // This should not schedule another timer
        inAppModalAlertScheduler.scheduleAlert(alert)
        
        waitOnMain()
        XCTAssertNil(mockTimer)
        XCTAssertNil(mockViewController.viewControllerPresented)
        firstTimer.fire()
        
        waitOnMain()
        XCTAssertNil(mockTimer)
        XCTAssertNotNil(mockViewController.viewControllerPresented)
    }
    
    func testDelayedAlertPastDueIsShownWhenAppBecomesActive() {
        let alert = Alert(identifier: alertIdentifier, foregroundContent: foregroundContent, backgroundContent: backgroundContent, trigger: .delayed(interval: .minutes(5)))
        inAppModalAlertScheduler.scheduleAlert(alert)

        waitOnMain()
        XCTAssertNil(mockViewController.viewControllerPresented)

        // The device slept through the delay, so the timer hasn't fired yet
        currentDate = currentDate.addingTimeInterval(.minutes(5))
        inAppModalAlertScheduler.showDueAlerts()

        waitOnMain()
        let alertController = mockViewController.viewControllerPresented as? UIAlertController
        XCTAssertEqual("FOREGROUND", alertController?.title)
        XCTAssert(mockTimer?.isValid == false)
    }

    func testDelayedAlertNotYetDueIsNotShownWhenAppBecomesActive() {
        let alert = Alert(identifier: alertIdentifier, foregroundContent: foregroundContent, backgroundContent: backgroundContent, trigger: .delayed(interval: .minutes(5)))
        inAppModalAlertScheduler.scheduleAlert(alert)

        waitOnMain()
        currentDate = currentDate.addingTimeInterval(.minutes(4))
        inAppModalAlertScheduler.showDueAlerts()

        waitOnMain()
        XCTAssertNil(mockViewController.viewControllerPresented)
        XCTAssert(mockTimer?.isValid == true)
    }

    func testIssueDelayedAlertWithoutForegroundContentDoesNothing() {
        let alert = Alert(identifier: alertIdentifier, foregroundContent: nil, backgroundContent: backgroundContent, trigger: .delayed(interval: 0.1))
        inAppModalAlertScheduler.scheduleAlert(alert)
        
        waitOnMain()
        XCTAssertNil(mockViewController.viewControllerPresented)
    }
    
    func testRetractAlert() async {

        timerCreatedExepctation = expectation(description: "Timer created")

        let alert = Alert(identifier: alertIdentifier, foregroundContent: foregroundContent, backgroundContent: backgroundContent, trigger: .delayed(interval: 0.1))
        inAppModalAlertScheduler.scheduleAlert(alert)

        await fulfillment(of: [timerCreatedExepctation!])
        XCTAssert(mockTimer?.isValid == true)

        await inAppModalAlertScheduler.unscheduleAlert(identifier: alert.identifier)
        XCTAssert(mockTimer?.isValid == false)
    }
    
    func testIssueRepeatingAlert() {
        let alert = Alert(identifier: alertIdentifier, foregroundContent: foregroundContent, backgroundContent: backgroundContent, trigger: .repeating(repeatInterval: 0.1))
        inAppModalAlertScheduler.scheduleAlert(alert)
        
        waitOnMain()
        // Timer should be created but won't fire yet
        XCTAssertNil(mockViewController.viewControllerPresented)
        XCTAssertNotNil(mockTimer)
        XCTAssertEqual(0.1, mockTimerTimeInterval)
        XCTAssert(mockTimerRepeats == true)
        mockTimer?.fire()
        
        waitOnMain()
        let alertController = mockViewController.viewControllerPresented as? UIAlertController
        XCTAssertNotNil(alertController)
        XCTAssertEqual("FOREGROUND", alertController?.title)
    }
}
