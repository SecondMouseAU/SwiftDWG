import Foundation
import Testing

/// `Scripts/pr-scope.sh`, which the `tests` and `code-style` workflows run to decide whether a pull
/// request needs their real job.
///
/// Both workflows are required checks on `main`, and a real job that is skipped counts as passed,
/// so what matters most is that nothing but a complete, successful read of the pull request's file
/// list can say "nothing to check". A stand-in `gh` takes the place of the real one.
@Suite("Pull request scope")
struct PullRequestScopeTests {
    private static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    private static let script = root.appendingPathComponent("Scripts/pr-scope.sh").path

    private static let sourceAndTests = ["Sources/*", "Tests/*"]

    /// A `gh` that prints what the real one would for a pull request, or fails as it does.
    private static let standIn = #"""
        #!/bin/bash
        case "$STUB_GH" in
          docs) printf 'README.md\nokf/index.md\n' ;;
          sources) printf 'docs/a.md\nSources/SwiftDWG/Reader.swift\n' ;;
          renamed) printf 'docs/Moved.md\nSources/Old.swift\n' ;;
          empty) ;;
          fail) exit 1 ;;
          partial) printf 'docs/a.md\n'; exit 1 ;;
          many) i=0; while [ "$i" -lt 3000 ]; do echo "docs/$i.md"; i=$((i + 1)); done ;;
          *) exit 99 ;;
        esac
        """#

    /// What a run of the script did.
    private struct Outcome {
        let status: Int32
        /// What the script appended to `$GITHUB_OUTPUT`.
        let written: String
    }

    /// Runs the script on an event, with the stand-in `gh` set to `mode`.
    private func run(
        event: String = "pull_request", mode: String, patterns: [String]
    ) -> Outcome? {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("pr-scope-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let output = directory.appendingPathComponent("github-output")
        let stub = directory.appendingPathComponent("gh")
        do {
            try FileManager.default.createDirectory(
                at: directory, withIntermediateDirectories: true)
            try Self.standIn.write(to: stub, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes(
                [.posixPermissions: 0o755], ofItemAtPath: stub.path)
            try Data().write(to: output)
        } catch {
            Issue.record("cannot set up the stand-in gh: \(error)")
            return nil
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/bash")
        process.arguments = [Self.script] + patterns
        process.environment = [
            "PATH": "\(directory.path):/usr/bin:/bin",
            "GITHUB_EVENT_NAME": event,
            "GITHUB_REPOSITORY": "owner/repo",
            "GITHUB_OUTPUT": output.path,
            "PR_NUMBER": "1",
            "STUB_GH": mode,
        ]
        process.standardOutput = Pipe()
        process.standardError = Pipe()
        do { try process.run() } catch {
            Issue.record("cannot run the script: \(error)")
            return nil
        }
        process.waitUntilExit()
        let written = (try? String(contentsOf: output, encoding: .utf8)) ?? ""
        return Outcome(status: process.terminationStatus, written: written)
    }

    @Test("the workflows run the script by its path, so it must be executable")
    func scriptIsExecutable() {
        #expect(FileManager.default.isExecutableFile(atPath: Self.script))
    }

    @Test("a pull request that changes only docs is not relevant")
    func docsOnly() {
        if let outcome = run(mode: "docs", patterns: Self.sourceAndTests) {
            #expect(outcome.status == 0)
            #expect(outcome.written == "relevant=false\n")
        }
    }

    @Test("a pull request that changes a source file is relevant")
    func sourceChange() {
        if let outcome = run(mode: "sources", patterns: Self.sourceAndTests) {
            #expect(outcome.status == 0)
            #expect(outcome.written == "relevant=true\n")
        }
    }

    @Test("a file moved out of Sources is relevant, though its new name is not")
    func renamedOutOfSources() {
        if let outcome = run(mode: "renamed", patterns: Self.sourceAndTests) {
            #expect(outcome.status == 0)
            #expect(outcome.written == "relevant=true\n")
        }
    }

    @Test("a file a pattern names makes the pull request relevant")
    func namedFile() {
        if let outcome = run(mode: "docs", patterns: Self.sourceAndTests + ["README.md"]) {
            #expect(outcome.status == 0)
            #expect(outcome.written == "relevant=true\n")
        }
    }

    @Test("a pull request with no changed files is not relevant")
    func noFiles() {
        if let outcome = run(mode: "empty", patterns: Self.sourceAndTests) {
            #expect(outcome.status == 0)
            #expect(outcome.written == "relevant=false\n")
        }
    }

    @Test("a file list cut at GitHub's limit cannot show that nothing changed")
    func fileListAtTheLimit() {
        if let outcome = run(mode: "many", patterns: Self.sourceAndTests) {
            #expect(outcome.status == 0)
            #expect(outcome.written == "relevant=true\n")
        }
    }

    @Test("a failed or cut-short file list fails the script and says nothing")
    func failuresFailClosed() {
        for mode in ["fail", "partial"] {
            if let outcome = run(mode: mode, patterns: Self.sourceAndTests) {
                #expect(outcome.status != 0, "gh failed (\(mode)), so the script must fail")
                #expect(outcome.written.isEmpty, "gh failed (\(mode)), so nothing may be written")
            }
        }
    }

    @Test("a push is relevant without asking GitHub anything")
    func push() {
        if let outcome = run(event: "push", mode: "fail", patterns: Self.sourceAndTests) {
            #expect(outcome.status == 0)
            #expect(outcome.written == "relevant=true\n")
        }
    }

    @Test("no patterns is a usage error and says nothing")
    func noPatterns() {
        if let outcome = run(mode: "docs", patterns: []) {
            #expect(outcome.status == 2)
            #expect(outcome.written.isEmpty)
        }
    }
}
