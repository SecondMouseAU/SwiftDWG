import Foundation
import SwiftDXF
import Testing

@testable import SwiftDWG

/// What group 70 of a `SPLINE` says of how the spline was made, and the fit tolerance (group 44).
///
/// The hand-made records pin each knot parameterisation. The comparison with AutoCAD's DXF of the
/// ACadSharp samples needs `DWG_CORPUS`, and the one with fit-point splines that AutoCAD's DXF
/// keeps as fit points needs `DWG_SPLINE_PAIRS`.
@Suite("A spline's method flags and fit tolerance in the DXF text")
struct SplineFlagsTests {
    // MARK: Hand-made records

    /// A fit-point spline as R2013 and later store it: the method flags say fit points and that
    /// the knot parameter is in use.
    static func fitPointSpline(knotParameter: Int, methodFlags: Int = 9) -> SplineData {
        var spline = EmittedValuesTests.fitPointSpline()
        spline.methodFlags = methodFlags
        spline.knotParameter = knotParameter
        return spline
    }

    static func flags(_ spline: SplineData) throws -> Int? {
        try EmittedValuesTests.record(.spline(spline)).int(70)
    }

    @Test("a fit-point spline has 1024 and the bit of its knot parameterisation")
    func parameterisations() throws {
        // Chord length, square root and uniform, in the order the file numbers them.
        #expect(try Self.flags(Self.fitPointSpline(knotParameter: 0)) == 1024 + 32 + 8)
        #expect(try Self.flags(Self.fitPointSpline(knotParameter: 1)) == 1024 + 64 + 8)
        #expect(try Self.flags(Self.fitPointSpline(knotParameter: 2)) == 1024 + 128 + 8)
        // A number that names no parameterisation gives no bit.
        #expect(try Self.flags(Self.fitPointSpline(knotParameter: 3)) == 1024 + 8)
        #expect(try Self.flags(Self.fitPointSpline(knotParameter: -1)) == 1024 + 8)
    }

    @Test("a release before R2013 stores no parameterisation, and its fit-point spline is by chord")
    func olderRelease() throws {
        // What the decoder leaves for the fit-point form of R2010 and earlier.
        let spline = EmittedValuesTests.fitPointSpline()
        #expect(spline.methodFlags == 1 && spline.knotParameter == 0)
        #expect(try Self.flags(spline) == 1064)
    }

    @Test("the method bit follows the file's flag, and closed is bit 1 as before")
    func methodAndClosed() throws {
        // Closed is 4 of the method flags, and bit 1 of group 70.
        #expect(try Self.flags(Self.fitPointSpline(knotParameter: 2, methodFlags: 13)) == 1161)
        // Without the fit-point flag there is no 1024.
        #expect(try Self.flags(Self.fitPointSpline(knotParameter: 0, methodFlags: 8)) == 40)
    }

    @Test("a fit-point spline's fit tolerance is group 44, between the counts and the tangents")
    func fitTolerance() throws {
        var spline = Self.fitPointSpline(knotParameter: 0)
        spline.fitTolerance = 1.5
        spline.startTangent = DXF.Point(1, 0, 0)
        let record = try EmittedValuesTests.record(.spline(spline))
        #expect(
            record.groups.map(\.code)
                == [5, 8, 70, 71, 72, 73, 74, 44, 12, 22, 32] + EmittedValuesTests.threeFitPoints)
        #expect(record.double(44) == 1.5)

        // A tolerance of 0 is a value too, and is written; one that is not a number is not.
        spline.fitTolerance = 0
        #expect(try EmittedValuesTests.record(.spline(spline)).double(44) == 0)
        spline.fitTolerance = .nan
        #expect(try EmittedValuesTests.record(.spline(spline)).first(44) == nil)
    }

    @Test("a control-point spline has none of the bits and no group 44, whatever its other fields")
    func controlPointSpline() throws {
        var spline = SplineData()
        spline.degree = 3
        spline.knotParameter = 15
        spline.knots = [0, 0, 0, 0, 1, 1, 1, 1]
        spline.controlPoints = [
            DXF.Point(0, 0, 0), DXF.Point(1, 2, 0), DXF.Point(3, 2, 0), DXF.Point(4, 0, 0),
        ]
        let plain = try EmittedValuesTests.record(.spline(spline))
        #expect(plain.int(70) == 8 && plain.first(44) == nil)

        // The fields of the other form do not reach the record of this one. No sample has a
        // control-point spline with the fit-point flag, so nothing is written for it.
        for (methodFlags, knotParameter) in [(1, 15), (1, 0), (9, 15), (8, 2), (0, 0)] {
            spline.methodFlags = methodFlags
            spline.knotParameter = knotParameter
            spline.fitTolerance = 0.5
            let record = try EmittedValuesTests.record(.spline(spline))
            #expect(record.int(70) == 8, "\(methodFlags) \(knotParameter)")
            #expect(record.groups.map(\.value) == plain.groups.map(\.value))
        }
        spline.methodFlags = 4
        #expect(try Self.flags(spline) == 9)
    }

    // MARK: AutoCAD's DXF

    /// The releases whose sample keeps the second spline as fit points.
    static let fitPointSamples: Set<String> = ["sample_AC1027", "sample_AC1032"]

    @Test(
        "group 70 of every spline equals AutoCAD's, but for a method the older releases do not store",
        .enabled(if: Fixtures.corpus != nil))
    func corpusFlags() throws {
        for name in EmittedValuesTests.allSamples {
            let (ours, theirs) = try EmittedValuesTests.pair(name)
            let mine = EmittedValuesTests.byHandle(ours, sections: ["BLOCKS", "ENTITIES"]).filter {
                $0.value.type == "SPLINE"
            }
            let reference = EmittedValuesTests.byHandle(theirs, sections: ["BLOCKS", "ENTITIES"])
            #expect(
                Set(mine.keys) == Set(reference.filter { $0.value.type == "SPLINE" }.keys),
                "\(name)")
            var equal: [UInt64] = []
            var methodNotStored: [UInt64] = []
            for (handle, record) in mine {
                let other = try #require(reference[handle], "\(name) \(handle)")
                let found = try #require(record.int(70), "\(name) \(handle)")
                let expected = try #require(other.int(70), "\(name) \(handle)")
                if found == expected {
                    equal.append(handle)
                } else {
                    // The one difference: a spline AutoCAD made from fit points, which the file
                    // keeps as control points and knots with nothing that says how it was made.
                    #expect(record.int(74) == 0 && found == expected & 15, "\(name) \(handle)")
                    #expect(expected == 1160, "\(name) \(handle)")
                    methodNotStored.append(handle)
                }
                // AutoCAD's DXF of the samples has no fit points, and so no fit tolerance.
                #expect(other.first(44) == nil && other.int(74) == 0, "\(name) \(handle)")
                #expect((record.first(44) != nil) == (record.int(74) != 0), "\(name) \(handle)")
            }
            if Self.fitPointSamples.contains(name) {
                #expect(equal.sorted() == [0x433, 0x434] && methodNotStored.isEmpty, "\(name)")
                // The fit-point spline is uniform: 1024, 128 and 8.
                #expect(mine[0x434]?.int(70) == 1160 && mine[0x434]?.int(74) == 2, "\(name)")
            } else {
                #expect(equal == [0x433] && methodNotStored == [0x434], "\(name)")
            }
            #expect(mine[0x433]?.int(70) == 8, "\(name)")
        }
    }

    /// A folder of drawings, each with AutoCAD's DXF of it beside it under the same name.
    static var pairs: URL? {
        ProcessInfo.processInfo.environment["DWG_SPLINE_PAIRS"].map { URL(fileURLWithPath: $0) }
    }

    @Test(
        "a fit-point spline's flags, fit tolerance, tangents and fit points equal AutoCAD's",
        .enabled(if: SplineFlagsTests.pairs != nil))
    func pairedFitPointSplines() throws {
        let folder = try #require(Self.pairs)
        let drawings = try FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: nil
        ).filter { $0.pathExtension.lowercased() == "dwg" }
        var compared = 0
        for drawing in drawings.sorted(by: { $0.path < $1.path }) {
            let name = drawing.deletingPathExtension().lastPathComponent
            let export = drawing.deletingPathExtension().appendingPathExtension("dxf")
            guard FileManager.default.fileExists(atPath: export.path) else { continue }
            let mine = EmittedValuesTests.byHandle(
                DXFGroups.sequence(text: try DWG.dxfText(data: try Data(contentsOf: drawing))),
                sections: ["BLOCKS", "ENTITIES"])
            // A DXF older than R2007 is in the drawing's code page, not UTF-8, and AutoCAD on
            // Windows ends a line with a carriage return too. The groups compared are numbers, so
            // a lossy reading of the text does.
            let text = String(decoding: try Data(contentsOf: export), as: UTF8.self)
                .replacingOccurrences(of: "\r\n", with: "\n")
            let reference = EmittedValuesTests.byHandle(
                DXFGroups.sequence(text: text), sections: ["BLOCKS", "ENTITIES"])
            for (handle, record) in mine where record.type == "SPLINE" && record.int(74) != 0 {
                let label = "\(name) \(String(handle, radix: 16))"
                let other = try #require(reference[handle], "\(label)")
                #expect(other.type == "SPLINE", "\(label)")
                #expect(record.int(70) == other.int(70), "\(label)")
                #expect(record.int(74) == other.int(74), "\(label)")
                for code in [44, 12, 22, 32, 13, 23, 33] {
                    #expect(
                        EmittedValuesTests.same(record.first(code), other.first(code)),
                        "\(label) group \(code)")
                }
                #expect(
                    CurveOracle.near(
                        CurveOracle.points(record, 11, 21, 31),
                        CurveOracle.points(other, 11, 21, 31)), "\(label)")
                compared += 1
            }
        }
        #expect(compared > 0)
    }
}
