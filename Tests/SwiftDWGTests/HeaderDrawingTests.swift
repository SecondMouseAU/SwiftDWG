import Foundation
import SwiftDXF
import Testing

@testable import SwiftDWG

/// What `DWG.read` sets on the `DXF.Drawing` from the DWG's header, for the committed drawing,
/// beside what SwiftDXF reads from AutoCAD's own DXF export of it.
///
/// SwiftDWG builds with SwiftDXF releases that do not have these properties (`Package.swift`), and
/// a test that wrote `drawing.codePage` would not compile with those, so they are read by name with
/// `Mirror`. Each is expected from the SwiftDXF release that added it, the one the README states,
/// and expected to be absent before it. A run resolves the newest SwiftDXF, so the second half is
/// checked only when an older one is resolved (`swift package resolve SwiftDXF --version 0.6.0`).
@Suite("Header properties of the drawing")
struct HeaderDrawingTests {
    /// A property of the drawing, with the value AutoCAD's DXF of the committed drawing gives it.
    struct Property: Sendable, CustomTestStringConvertible {
        /// The stored properties to follow from the drawing.
        var path: [String]
        var value: String
        /// The first SwiftDXF release that has it.
        var since: String
        var testDescription: String { path.joined(separator: ".") }
    }

    /// The values are the ones in `BLOCKPOINTPARAMETER.dxf`: `$DWGCODEPAGE`, `$MEASUREMENT`,
    /// `$DIMSTYLE`, `$DIMSCALE`, `$LUNITS`, `$LUPREC`, `$DIMAUNIT` and `$DIMADEC`.
    static let properties = [
        Property(path: ["codePage", "number"], value: "1252", since: "0.6.0"),
        Property(path: ["measurement"], value: "0", since: "0.6.0"),
        Property(path: ["currentDimensionStyleName"], value: "Standard", since: "0.6.0"),
        Property(path: ["dimensionScale"], value: "1.0", since: "0.6.0"),
        Property(path: ["linearUnitFormat"], value: "2", since: "0.6.0"),
        Property(path: ["linearUnitPrecision"], value: "4", since: "0.6.0"),
        Property(path: ["dimensionDefaults", "angleUnitCode"], value: "0", since: "0.7.0"),
        Property(path: ["dimensionDefaults", "angleDecimalPlaces"], value: "0", since: "0.7.0"),
    ]

    /// What is at the end of a path of stored properties.
    enum Found: Equatable {
        /// A type on the way has no property of that name.
        case absent
        /// A `nil` is on the way, or at the end.
        case unset
        case value(String)
    }

    private static func find(_ path: [String], in subject: Any) -> Found {
        let mirror = Mirror(reflecting: subject)
        if mirror.displayStyle == .optional {
            guard let wrapped = mirror.children.first?.value else { return .unset }
            return find(path, in: wrapped)
        }
        guard let name = path.first else { return .value(String(describing: subject)) }
        guard let child = mirror.children.first(where: { $0.label == name }) else { return .absent }
        return find(Array(path.dropFirst()), in: child.value)
    }

    /// Whether the SwiftDXF this build resolved is `release` or later.
    ///
    /// It is read from `Package.resolved`. With no release to read there (a branch, a revision or a
    /// local copy of SwiftDXF) it is taken to be a later one, so that a property it lacks fails.
    private static func swiftDXF(isAtLeast release: String) -> Bool {
        struct Resolved: Decodable {
            struct Pin: Decodable {
                struct State: Decodable { var version: String? }
                var identity: String
                var state: State
            }
            var pins: [Pin]
        }
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Package.resolved")
        guard let data = try? Data(contentsOf: url),
            let resolved = try? JSONDecoder().decode(Resolved.self, from: data),
            let version = resolved.pins.first(where: { $0.identity == "swiftdxf" })?.state.version,
            let have = ReleaseNumber(version), let wanted = ReleaseNumber(release)
        else { return true }
        return have >= wanted
    }

    private static func drawings() throws -> (ours: DXF.Drawing, theirs: DXF.Drawing) {
        let ours = try DWG.read(
            contentsOf: Fixtures.directory.appendingPathComponent("BLOCKPOINTPARAMETER.dwg"))
        let theirs = try DXF.read(
            contentsOf: Fixtures.directory.appendingPathComponent("BLOCKPOINTPARAMETER.dxf"))
        return (ours, theirs)
    }

    @Test("DWG.read sets it to what AutoCAD's DXF of the drawing gives", arguments: properties)
    func setFromTheHeader(property: Property) throws {
        let (ours, theirs) = try Self.drawings()
        let expected: Found =
            Self.swiftDXF(isAtLeast: property.since) ? .value(property.value) : .absent
        #expect(Self.find(property.path, in: theirs) == expected, "AutoCAD's DXF")
        #expect(Self.find(property.path, in: ours) == expected, "DWG.read")
    }

    /// `headerVariables` as the DXF groups of each name, or `nil` when the SwiftDXF has no such
    /// property.
    private static func headerGroups(_ drawing: DXF.Drawing) -> [String: [DXFReference.Tag]]? {
        let property = Mirror(reflecting: drawing).children.first { $0.label == "headerVariables" }
        return (property?.value as? [String: Any])?.mapValues { variable in
            let values = Mirror(reflecting: variable).children.first { $0.label == "values" }
            return (values?.value as? [Any] ?? []).compactMap { value in
                guard case .value(let code) = find(["code"], in: value), let code = Int(code),
                    case .value(let text) = find(["text"], in: value)
                else { return nil }
                return DXFReference.Tag(code: code, value: text)
            }
        }
    }

    @Test("headerVariables has each variable of AutoCAD's DXF that the DWG holds, with its value")
    func headerVariables() throws {
        let (ours, theirs) = try Self.drawings()
        let mine = Self.headerGroups(ours)
        guard Self.swiftDXF(isAtLeast: "0.6.0") else {
            #expect(mine == nil)
            return
        }
        guard let mine, let other = Self.headerGroups(theirs) else {
            Issue.record("a drawing has no headerVariables")
            return
        }
        // What AutoCAD's DXF has and SwiftDWG does not write is listed in `HeaderTextTests`, and
        // this drawing has null handles for the two it may default.
        let expected = Set(other.keys)
            .subtracting(HeaderTextTests.notInTheHeaderSection.keys)
            .subtracting(HeaderTextTests.defaultedPointers)
        #expect(expected.count == 246)
        let missing = expected.subtracting(mine.keys).sorted()
        let extra = Set(mine.keys).subtracting(expected).sorted()
        #expect(Set(mine.keys) == expected, "missing: \(missing); extra: \(extra)")

        // The values, with the allowances of `HeaderTextTests`: the DXF is of another save.
        let decoded = try HeaderInput(Fixtures.data("BLOCKPOINTPARAMETER.dwg")).read()
        for name in expected.sorted() {
            guard let read = mine[name], let wanted = other[name] else { continue }
            #expect(!read.isEmpty, "\(name): no value")
            let outcome = HeaderTextTests.compare(
                name, ours: read, theirs: wanted, decoded: decoded)
            if case .differs(let how) = outcome,
                !HeaderTextTests.editedBetweenSaves.contains(name)
            {
                Issue.record("\(name): \(how)")
            }
        }
    }
}
