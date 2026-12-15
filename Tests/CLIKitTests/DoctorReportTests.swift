// DoctorReport: the `config --doctor` layout perch and wand printed by hand
// (perch 5ee1220 Main.swift:398-404, wand d684162 Commands+Diagnostics.swift:17-19),
// its exit rule, and its JSON.

import Foundation
import XCTest
@testable import CLIKit

final class DoctorReportTests: XCTestCase {

    let report = CLIKit.DoctorReport("perch doctor", [
        .info("macOS", "26.1"),
        .verdict(true, "Accessibility", "granted"),
        .verdict(false, "Daemon", "not running — start with `perch`\nthen run the check again"),
        .info("  screen 0", "0,0 1440×900 (main)"),
    ])

    func testTextAlignsLabelsAndContinuesMultiLineDetails() {
        XCTAssertEqual(report.text, """
        perch doctor
          ·  macOS          26.1
          ✓  Accessibility  granted
          ✗  Daemon         not running — start with `perch`
                            then run the check again
          ·    screen 0     0,0 1440×900 (main)
        """)
    }

    func testAFailedCheckFailsTheReportAndInfoNeverDoes() {
        XCTAssertFalse(report.passed)
        XCTAssertEqual(report.exitCode, 1)
        XCTAssertEqual(CLIKit.DoctorReport.failureExitCode, 1)

        let fine = CLIKit.DoctorReport("wand doctor", [.verdict(true, "Config", "ok"), .info("Rules", "0")])
        XCTAssertTrue(fine.passed)
        XCTAssertEqual(fine.exitCode, 0)
        XCTAssertTrue(CLIKit.DoctorReport("empty").passed)
    }

    func testOutcomeCarriesTheTextOrTheJSONAndTheExitCode() {
        XCTAssertEqual(report.outcome(), CLIKit.Outcome(exitCode: 1, stdout: report.text + "\n"))
        XCTAssertEqual(report.outcome(json: true), CLIKit.Outcome(exitCode: 1, stdout: report.json + "\n"))
    }

    func testJSONCarriesEveryCheckAndTheVerdict() throws {
        struct Wire: Decodable, Equatable {
            struct Check: Decodable, Equatable { let label, status, detail: String }
            let title: String
            let ok: Bool
            let checks: [Check]
        }
        let wire = try JSONDecoder().decode(Wire.self, from: Data(report.json.utf8))
        XCTAssertEqual(wire, Wire(title: "perch doctor", ok: false, checks: [
            .init(label: "macOS", status: "info", detail: "26.1"),
            .init(label: "Accessibility", status: "pass", detail: "granted"),
            .init(label: "Daemon", status: "fail", detail: "not running — start with `perch`\nthen run the check again"),
            .init(label: "  screen 0", status: "info", detail: "0,0 1440×900 (main)"),
        ]))
        // Sorted keys: the order a diff of two reports can rely on.
        let keys = report.json.split(separator: "\n").compactMap { line -> String? in
            guard line.hasPrefix("  \"") else { return nil }
            return String(line.dropFirst(3).prefix { $0 != "\"" })
        }
        XCTAssertEqual(keys, ["checks", "ok", "title"])
    }
}
