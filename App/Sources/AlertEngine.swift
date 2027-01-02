import Foundation
import UIKit
import UserNotifications

/// Evaluates each new reading against the four alerts and decides when to sound.
/// Two rules per alert, both set by the user:
///   • "For More Than": the value must stay out of range this many minutes before
///     the alert fires the first time.
///   • "Repeat": once it has fired, it stays quiet this many minutes before it can
///     fire again (the snooze). 0 means it fires once and waits for the value to
///     come back in range.
/// When an alert fires it plays the sound 5 times with a pause, shows an in-app
/// banner with a Silence button, and posts a notification for the background.
final class AlertEngine: ObservableObject {
    static let shared = AlertEngine()

    struct ActiveAlarm: Equatable { let key: String; let title: String; let value: Int }
    @Published var active: ActiveAlarm?

    private var outOfRangeSince: [String: Date] = [:]
    private var lastFired: [String: Date] = [:]

    private let presenter = NoDataPresenter()
    private static let noDataID = "gluco.noData"

    /// Hand iOS a "no readings" notification set for N minutes after the newest
    /// reading. Every new reading moves it later, so it only fires if they stop,
    /// even when the app is paused.
    func armNoData(after last: Date?, settings: AppSettings) {
        let center = UNUserNotificationCenter.current()
        guard settings.alertsEnabled, settings.noDataOn, settings.inputSource != .off, let last = last else {
            center.removePendingNotificationRequests(withIdentifiers: [Self.noDataID]); return
        }
        let wait = last.addingTimeInterval(Double(settings.noDataMinutes) * 60).timeIntervalSinceNow
        guard wait > 1 else { return }   // already overdue, it has fired
        let content = UNMutableNotificationContent()
        content.title = "No Readings"
        content.body = "Gluco has had no new reading for \(settings.noDataMinutes) minutes."
        content.sound = .default
        center.add(UNNotificationRequest(identifier: Self.noDataID, content: content,
                                         trigger: UNTimeIntervalNotificationTrigger(timeInterval: wait, repeats: false)))
    }

    /// Shows the "no readings" notification even while the app is open. Glucose
    /// alerts keep using the in-app banner there.
    private final class NoDataPresenter: NSObject, UNUserNotificationCenterDelegate {
        func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent n: UNNotification,
                                    withCompletionHandler done: @escaping (UNNotificationPresentationOptions) -> Void) {
            done(n.request.identifier == AlertEngine.noDataID ? [.banner, .sound] : [])
        }
    }

    func requestAuthorization() {
        UNUserNotificationCenter.current().delegate = presenter
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    /// The Silence button: stop the sound, clear the banner, and start this alert's
    /// snooze from the moment it was acknowledged.
    func silence() {
        SoundPlayer.shared.stop()
        if let key = active?.key { lastFired[key] = Date() }
        active = nil
    }

    /// Call on every new reading.
    func evaluate(value: Int, at date: Date, settings: AppSettings) {
        guard settings.alertsEnabled else { return }
        let now = Date()
        // An old reading says nothing about now, so it never sets off an alert.
        guard now.timeIntervalSince(date) < 15 * 60 else { return }

        let isUrgentLow = value <= settings.urgentLow
        let isLow = value <= settings.low && value > settings.urgentLow
        let isUrgentHigh = value >= settings.urgentHigh
        let isHigh = value >= settings.high && value < settings.urgentHigh

        check("urgentLow", active: isUrgentLow, on: settings.urgentLowOn,
              forMin: settings.urgentLowFor, repeatMin: settings.urgentLowRepeat,
              style: settings.urgentLowStyle, sound: settings.urgentLowSound,
              title: "Urgent Low", value: value, now: now)
        check("low", active: isLow, on: settings.lowOn,
              forMin: settings.lowFor, repeatMin: settings.lowRepeat,
              style: settings.lowStyle, sound: settings.lowSound,
              title: "Low", value: value, now: now)
        check("high", active: isHigh, on: settings.highOn,
              forMin: settings.highFor, repeatMin: settings.highRepeat,
              style: settings.highStyle, sound: settings.highSound,
              title: "High", value: value, now: now)
        check("urgentHigh", active: isUrgentHigh, on: settings.urgentHighOn,
              forMin: settings.urgentHighFor, repeatMin: settings.urgentHighRepeat,
              style: settings.urgentHighStyle, sound: settings.urgentHighSound,
              title: "Urgent High", value: value, now: now)
    }

    private func check(_ key: String, active: Bool, on: Bool,
                       forMin: Int, repeatMin: Int,
                       style: String, sound: String,
                       title: String, value: Int, now: Date) {
        guard on, active else {
            outOfRangeSince[key] = nil
            lastFired[key] = nil
            // Value came back in range: clear this alert's banner if it's showing.
            if self.active?.key == key { DispatchQueue.main.async { self.active = nil } }
            return
        }

        let since = outOfRangeSince[key] ?? now
        if outOfRangeSince[key] == nil { outOfRangeSince[key] = now }

        if now.timeIntervalSince(since) < Double(forMin) * 60 { return }

        if let last = lastFired[key] {
            if repeatMin == 0 { return }
            if now.timeIntervalSince(last) < Double(repeatMin) * 60 { return }
        }

        fire(key: key, style: style, sound: sound, title: title, value: value)
        lastFired[key] = now
    }

    private func fire(key: String, style: String, sound: String, title: String, value: Int) {
        let onScreen = UIApplication.shared.applicationState == .active
        if !onScreen {
            // The notification below makes the sound, so the silent switch and
            // Focus decide whether it is heard.
        } else if style == "vibrate" {
            UINotificationFeedbackGenerator().notificationOccurred(.warning)
        } else {
            SoundPlayer.shared.start(sound, times: 5)
        }
        DispatchQueue.main.async {
            self.active = ActiveAlarm(key: key, title: title, value: value)
        }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = "\(value) mg/dL"
        if style != "vibrate" {
            content.sound = UNNotificationSound(named: UNNotificationSoundName(SoundPlayer.notificationFile(for: sound)))
        }
        let req = UNNotificationRequest(identifier: "\(title)-\(Date().timeIntervalSince1970)",
                                        content: content, trigger: nil)
        UNUserNotificationCenter.current().add(req)
    }
}
