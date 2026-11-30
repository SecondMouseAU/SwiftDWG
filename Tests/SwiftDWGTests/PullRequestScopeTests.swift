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

    /// The place `jq` is installed, if it is.
    ///
    /// The `json` mode of the stand-in needs it.
    private static let jq: String? = ["/usr/bin/jq", "/opt/homebrew/bin/jq", "/usr/local/bin/jq"]
        .first { FileManager.default.isExecutableFile(atPath: $0) }

    /// A stand-in for `gh`.
    ///
    /// It records how it was called, then prints what the real one would for a pull request, or
    /// fails as it does. In `json` mode it applies the `--jq` filter it was given to `$STUB_JSON`,
    /// as `gh` does to the API's answer.
    private static let standIn = #"""
        #!/bin/bash
        printf '%s\n' "$@" > "$STUB_ARGS"
        filter=""
        while [ "$#" -gt 0 ]; do
          if [ "$1" = "--jq" ]; then filter="$2"; fi
          shift
        done
        case "$STUB_GH" in
          docs) printf 'README.md\nokf/index.md\n' ;;
          sources) printf 'docs/a.md\nSources/SwiftDWG/Reader.swift\n' ;;
          renamed) printf 'docs/Moved.md\nSources/Old.swift\n' ;;
          unterminated-source) printf 'docs/a.md\nSources/Reader.swift' ;;
          unterminated-package) printf 'Package.resolved' ;;
          json) printf '%s' "$STUB_JSON" | "$JQ" -r "$filter" ;;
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
        /// The arguments the script gave `gh`, one per line.
        let arguments: [String]
    }

    /// Runs the script on an event, with the stand-in `gh` set to `mode`.
    private func run(
        event: String = "pull_request", mode: String, patterns: [String], json: String = ""
    ) -> Outcome? {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("pr-scope-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let output = directory.appendingPathComponent("github-output")
        let recorded = directory.appendingPathComponent("gh-arguments")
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
            "STUB_ARGS": recorded.path,
            "STUB_JSON": json,
            "JQ": Self.jq ?? "",
        ]
        process.standardOutput = Pipe()
        process.standardError = Pipe()
        do { try process.run() } catch {
            Issue.record("cannot run the script: \(error)")
            return nil
        }
        process.waitUntilExit()
        let written = (try? String(contentsOf: output, encoding: .utf8)) ?? ""
        let arguments =
            ((try? String(contentsOf: recorded, encoding: .utf8)) ?? "")
            .split(separator: "\n").map(String.init)
        return Outcome(status: process.terminationStatus, written: written, arguments: arguments)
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

    @Test("a last line without a newline is still read")
    func lastLineWithoutNewline() {
        if let outcome = run(mode: "unterminated-source", patterns: Self.sourceAndTests) {
            #expect(outcome.status == 0)
            #expect(outcome.written == "relevant=true\n", "the last file was dropped")
        }
        if let outcome = run(mode: "unterminated-package", patterns: ["Package.*"]) {
            #expect(outcome.status == 0)
            #expect(outcome.written == "relevant=true\n", "a one-line list was read as empty")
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
            #expect(outcome.arguments.isEmpty, "gh was called on a push")
        }
    }

    @Test("no patterns is a usage error and says nothing")
    func noPatterns() {
        if let outcome = run(mode: "docs", patterns: []) {
            #expect(outcome.status == 2)
            #expect(outcome.written.isEmpty)
        }
    }

    @Test("it asks for every page of the pull request's files, as new and old names")
    func askForTheFiles() {
        guard let outcome = run(mode: "docs", patterns: Self.sourceAndTests) else { return }
        let call = ["api", "repos/owner/repo/pulls/1/files", "--paginate"]
        #expect(Array(outcome.arguments.prefix(3)) == call, "\(outcome.arguments)")
        guard let at = outcome.arguments.firstIndex(of: "--jq"),
            outcome.arguments.indices.contains(at + 1)
        else {
            Issue.record("no --jq filter in \(outcome.arguments)")
            return
        }
        let filter = outcome.arguments[at + 1]
        #expect(filter.contains(".filename"))
        #expect(filter.contains(".previous_filename"))
    }

    @Test(
        "the filter it gives gh reads the new name and the old one of a file",
        .enabled(if: PullRequestScopeTests.jq != nil))
    func filterReadsBothNames() {
        let answer = """
            [{"filename":"docs/Moved.md","previous_filename":"Sources/Old.swift"},\
            {"filename":"README.md"}]
            """
        if let outcome = run(mode: "json", patterns: ["Sources/*"], json: answer) {
            #expect(outcome.written == "relevant=true\n", "the old name was not read")
        }
        if let outcome = run(mode: "json", patterns: ["README.md"], json: answer) {
            #expect(outcome.written == "relevant=true\n", "the new name was not read")
        }
        if let outcome = run(mode: "json", patterns: ["Tests/*"], json: answer) {
            #expect(outcome.written == "relevant=false\n")
        }
    }

    /// The quoted words of a line of a workflow.
    private static func quoted(_ line: Substring) -> [String] {
        line.split(separator: "'", omittingEmptySubsequences: false).enumerated()
            .filter { $0.offset % 2 == 1 }.map { String($0.element) }
    }

    @Test(
        "a workflow's push filter and its scope patterns name the same files",
        arguments: ["tests.yml", "code-style.yml"])
    func filterAndPatternsAgree(workflow: String) throws {
        let url = Self.root.appendingPathComponent(".github/workflows/\(workflow)")
        let lines = try String(contentsOf: url, encoding: .utf8).split(
            separator: "\n", omittingEmptySubsequences: false)

        // The push filter: the quoted list items between `  push:` and `  pull_request:`.
        guard let pushAt = lines.firstIndex(of: "  push:"),
            let requestAt = lines.firstIndex(of: "  pull_request:")
        else {
            Issue.record("\(workflow) has no push and pull_request triggers")
            return
        }
        let push = Set(
            lines[pushAt..<requestAt].filter { $0.hasPrefix("      - '") }
                .flatMap { Self.quoted($0) })

        // The scope step: the quoted words of the lines the call of the script continues over.
        guard let callAt = lines.firstIndex(where: { $0.contains("Scripts/pr-scope.sh \\") })
        else {
            Issue.record("\(workflow) does not call Scripts/pr-scope.sh")
            return
        }
        var scope: Set<String> = []
        var at = callAt
        while at < lines.endIndex {
            scope.formUnion(Self.quoted(lines[at]))
            if !lines[at].hasSuffix("\\") { break }
            at += 1
        }

        // `Sources/**` in a `paths:` filter is `Sources/*` in the shell's glob.
        let normalised = Set(push.map { $0.hasSuffix("/**") ? String($0.dropLast(1)) : $0 })
        #expect(!push.isEmpty && !scope.isEmpty)
        let onlyPush = normalised.subtracting(scope).sorted()
        let onlyScope = scope.subtracting(normalised).sorted()
        #expect(
            normalised == scope,
            "only in the push filter: \(onlyPush); only in the scope patterns: \(onlyScope)")
    }
}
