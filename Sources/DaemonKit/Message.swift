// What the daemon's observer hands its handler: one command, copied out of
// the notification. Apart from Control.swift so the copying is testable
// without a notification center.

import Foundation

public extension DaemonLink {

    /// One command as the daemon receives it.
    struct Message: Sendable, Equatable {
        /// The posted object: the command's wire string (`reload`, `theme:NAME`).
        public let command: String
        /// The `userInfo` values that are strings.
        public let strings: [String: String]
        /// The `userInfo` values that are numbers (an integer arrives as one too).
        public let numbers: [String: Double]

        public init(command: String, strings: [String: String] = [:], numbers: [String: Double] = [:]) {
            self.command = command
            self.strings = strings
            self.numbers = numbers
        }

        /// Copy what a client can send out of a notification, so nothing
        /// non-Sendable crosses into the main actor.
        init(_ note: Notification) {
            var strings: [String: String] = [:]
            var numbers: [String: Double] = [:]
            for (key, value) in note.userInfo ?? [:] {
                guard let key = key as? String else { continue }
                // A number crosses DNC as an NSNumber, which casts to Double
                // whenever the value fits one exactly; an Int that does not
                // fit is taken as the nearest Double.
                if let s = value as? String {
                    strings[key] = s
                } else if let d = value as? Double {
                    numbers[key] = d
                } else if let i = value as? Int {
                    numbers[key] = Double(i)
                }
            }
            self.init(command: note.object as? String ?? "", strings: strings, numbers: numbers)
        }
    }
}
