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
final class AlertEngine {
    static let shared = AlertEngine()

    private var outOfRangeSince: [String: Date] = [:]
    private var lastFired: [String: Date] = [:]

    func requestAuthorization() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    /// Call on every new reading.
    func evaluate(value: Int, at date: Date, settings: AppSettings) {
        guard settings.alertsEnabled else { return }
        let now = Date()

        // Order matters: urgent conditions own the value so the plain low/high
        // don't double-fire when it's actually urgent.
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
        // Not in this condition (or alert off): reset so the sustained timer starts
        // fresh next time, and allow it to fire again once it comes back.
        guard on, active else {
            outOfRangeSince[key] = nil
            lastFired[key] = nil
            return
        }

        // Mark when the out-of-range stretch began.
        let since = outOfRangeSince[key] ?? now
        if outOfRangeSince[key] == nil { outOfRangeSince[key] = now }

        // Hasn't been out of range long enough yet.
        if now.timeIntervalSince(since) < Double(forMin) * 60 { return }

        // Still snoozed from the last time it fired.
        if let last = lastFired[key] {
            if repeatMin == 0 { return }                                  // fire once only
            if now.timeIntervalSince(last) < Double(repeatMin) * 60 { return }
        }

        fire(style: style, sound: sound, title: title, value: value)
        lastFired[key] = now
    }

    private func fire(style: String, sound: String, title: String, value: Int) {
        if style == "vibrate" {
            UINotificationFeedbackGenerator().notificationOccurred(.warning)
        } else {
            SoundPlayer.play(sound)
        }
        // Also post a banner so it shows when the app is in the background.
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = "\(value) mg/dL"
        if style != "vibrate" {
            content.sound = .default
        }
        let req = UNNotificationRequest(identifier: "\(title)-\(Date().timeIntervalSince1970)",
                                        content: content, trigger: nil)
        UNUserNotificationCenter.current().add(req)
    }
}
