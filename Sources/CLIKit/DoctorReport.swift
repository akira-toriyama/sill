// The `config --doctor` health report: one list of checks, one layout, one
// JSON shape, one exit rule — perch and wand printed the same lines by hand.

import Foundation

public extension CLIKit {

    /// A list of health checks, rendered as aligned text or as JSON.
    ///
    ///     perch doctor
    ///       ✓  Accessibility   granted
    ///       ✗  Daemon          not running — start with `perch`
    ///       ·  macOS           26.1
    ///
    /// Exits `DoctorReport.failureExitCode` (1) when any check failed, else 0;
    /// `info` lines never fail the report.
    struct DoctorReport: Sendable, Equatable {

        /// The exit code of a report with a failed check.
        public static let failureExitCode: Int32 = 1

        public struct Check: Sendable, Equatable {
            public enum Status: String, Sendable, Codable {
                case pass, fail, info
            }
            public var label: String
            public var status: Status
            public var detail: String

            public init(_ label: String, _ status: Status, _ detail: String) {
                self.label = label
                self.status = status
                self.detail = detail
            }

            /// `pass` when `ok`, else `fail` — the common "is it there?" check.
            public static func verdict(_ ok: Bool, _ label: String, _ detail: String) -> Check {
                Check(label, ok ? .pass : .fail, detail)
            }
            /// A fact for the report that never fails it.
            public static func info(_ label: String, _ detail: String) -> Check {
                Check(label, .info, detail)
            }
        }

        /// The heading line (`perch doctor`).
        public var title: String
        public var checks: [Check]

        public init(_ title: String, _ checks: [Check] = []) {
            self.title = title
            self.checks = checks
        }

        /// True when no check failed.
        public var passed: Bool { !checks.contains { $0.status == .fail } }

        public var exitCode: Int32 { passed ? ExitCode.ok : Self.failureExitCode }

        /// The title, then one line per check: a mark, the label padded to the
        /// longest label, the detail. A multi-line detail continues under
        /// itself.
        public var text: String {
            let width = (checks.map(\.label.count).max() ?? 0) + 2
            var lines = [title]
            for c in checks {
                let mark: String = switch c.status {
                case .pass: "✓"
                case .fail: "✗"
                case .info: "·"
                }
                let head = "  \(mark)  " + c.label + String(repeating: " ", count: width - c.label.count)
                let parts = c.detail.split(separator: "\n", omittingEmptySubsequences: false)
                lines.append(head + (parts.first.map(String.init) ?? ""))
                let pad = String(repeating: " ", count: head.count)
                lines += parts.dropFirst().map { pad + $0 }
            }
            return lines.joined(separator: "\n")
        }

        /// `{"checks":[{"detail","label","status"}…],"ok":Bool,"title"}`,
        /// pretty-printed with sorted keys, for `--json`.
        public var json: String {
            struct Wire: Encodable {
                let title: String
                let ok: Bool
                let checks: [WireCheck]
            }
            struct WireCheck: Encodable {
                let label: String
                let status: Check.Status
                let detail: String
            }
            let wire = Wire(title: title, ok: passed,
                            checks: checks.map { WireCheck(label: $0.label, status: $0.status, detail: $0.detail) })
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            // Strings, a Bool and a String-backed enum cannot fail to encode.
            let data = try! encoder.encode(wire)
            return String(decoding: data, as: UTF8.self)
        }

        /// The report as a command result: `text` (or `json`) on stdout, and
        /// `exitCode`.
        public func outcome(json asJSON: Bool = false) -> Outcome {
            Outcome(exitCode: exitCode, stdout: (asJSON ? json : text) + "\n")
        }
    }
}
