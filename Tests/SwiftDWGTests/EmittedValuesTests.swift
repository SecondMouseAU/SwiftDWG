import Foundation
import SwiftDXF
import Testing

@testable import SwiftDWG

/// What the DXF text says of a spline's end tangents, a dimension style's rounding, a dimension's
/// style overrides and an entity's line type scale.
///
/// The hand-made records pin the group codes, their place and when a group is left out. The
/// comparisons with AutoCAD's DXF need `DWG_CORPUS`.
@Suite("Tangents, rounding and line type scale in the DXF text")
struct EmittedValuesTests {
    // MARK: Hand-made records

    /// The emitter on the committed drawing, which has the tables a record names.
    static func emitter(_ change: (inout Document) -> Void = { _ in }) throws -> DXFEmitter {
        let store = try ObjectStore(try Container(try Fixtures.data("BLOCKPOINTPARAMETER.dwg")))
        var document = try Document(store: store)
        change(&document)
        return DXFEmitter(document)
    }

    /// An entity's common data with nothing that writes a group but the handle and the layer.
    static func common(handle: UInt64 = 0x99) -> EntityCommon {
        var common = EntityCommon(handle: handle)
        common.lineWeight = 29  // by layer, which is not written
        return common
    }

    /// The record the emitter writes for one entity.
    static func record(_ geometry: EntityGeometry, common: EntityCommon = common()) throws
        -> DXFRecord
    {
        var emitter = try Self.emitter()
        emitter.write(DecodedEntity(common: common, geometry: geometry), space: .model)
        return try #require(DXFGroups.records(text: emitter.writer.text)[common.handle])
    }

    static func fitPointSpline() -> SplineData {
        var spline = SplineData()
        spline.scenario = 2
        spline.methodFlags = 1
        spline.degree = 3
        spline.fitTolerance = 1e-10
        spline.fitPoints = [DXF.Point(0, 0, 0), DXF.Point(4, 3, 0), DXF.Point(9, 1, 0)]
        return spline
    }

    /// What every spline record starts with.
    static let countCodes = [5, 8, 70, 71, 72, 73, 74]
    /// The same for a fit-point spline, which has its fit tolerance after the counts.
    static let fitPointCodes = countCodes + [44]
    static let threeFitPoints = [11, 21, 31, 11, 21, 31, 11, 21, 31]

    @Test("a fit-point spline's tangents are groups 12 and 13, after the counts")
    func splineTangents() throws {
        var spline = Self.fitPointSpline()
        spline.startTangent = DXF.Point(1.5, -2.25, 0.5)
        spline.endTangent = DXF.Point(-0.125, 3, 0)
        let record = try Self.record(.spline(spline))
        #expect(record.type == "SPLINE")
        #expect(
            record.groups.map(\.code)
                == Self.fitPointCodes + [12, 22, 32, 13, 23, 33] + Self.threeFitPoints)
        if let start = record.point(12, 22, 32) {
            #expect(start.x == 1.5 && start.y == -2.25 && start.z == 0.5)
        }
        if let end = record.point(13, 23, 33) {
            #expect(end.x == -0.125 && end.y == 3 && end.z == 0)
        }
        // 1024 for the fit-point method, 32 for knots by chord length, 8 as before.
        #expect(record.int(70) == 1064 && record.int(74) == 3)
    }

    @Test("a tangent that is all zeros is not written, so a spline with none is as it was")
    func splineWithoutTangents() throws {
        let none = try Self.record(.spline(Self.fitPointSpline()))
        #expect(none.groups.map(\.code) == Self.fitPointCodes + Self.threeFitPoints)

        var startOnly = Self.fitPointSpline()
        startOnly.startTangent = DXF.Point(0, 0, 2)
        let first = try Self.record(.spline(startOnly))
        #expect(
            first.groups.map(\.code) == Self.fitPointCodes + [12, 22, 32] + Self.threeFitPoints)

        var notANumber = Self.fitPointSpline()
        notANumber.startTangent = DXF.Point(1, .nan, 0)
        notANumber.endTangent = DXF.Point(.infinity, 0, 0)
        let damaged = try Self.record(.spline(notANumber))
        #expect(damaged.groups.map(\.code) == Self.fitPointCodes + Self.threeFitPoints)

        var endOnly = Self.fitPointSpline()
        endOnly.endTangent = DXF.Point(0, -1, 0)
        let last = try Self.record(.spline(endOnly))
        #expect(
            last.groups.map(\.code) == Self.fitPointCodes + [13, 23, 33] + Self.threeFitPoints)
    }

    @Test("a control-point spline has no tangents, and its flags and groups are as they were")
    func controlPointSpline() throws {
        var spline = SplineData()
        spline.degree = 1
        spline.isRational = true
        spline.isPeriodic = true
        spline.isClosedFlag = true
        spline.knotTolerance = 1e-9
        spline.controlPointTolerance = 1e-10
        spline.knots = [0, 0, 1, 1]
        spline.controlPoints = [DXF.Point(0, 0, 0), DXF.Point(5, 5, 0)]
        spline.weights = [1, 2]
        let record = try Self.record(.spline(spline))
        #expect(
            record.groups.map(\.code)
                == Self.countCodes + [40, 40, 40, 40, 41, 41, 10, 20, 30, 10, 20, 30])
        #expect(record.int(70) == 15)
        // The tolerances are not written, as before.
        #expect(record.first(42) == nil && record.first(43) == nil && record.first(44) == nil)
    }

    /// The `DIMSTYLE` records of the whole text, in order.
    static func dimensionStyles(_ emitter: DXFEmitter) -> [DXFRecord] {
        var emitter = emitter
        return DXFGroups.sequence(text: emitter.text()).filter {
            $0.section == "TABLES" && $0.record.type == "DIMSTYLE"
        }.map(\.record)
    }

    @Test("a dimension style's rounding is group 45, after the postfix and before the rest")
    func dimensionStyleRounding() throws {
        let emitter = try Self.emitter { document in
            for index in document.dimensionStyles.indices {
                document.dimensionStyles[index].data.postfix = "mm"
                document.dimensionStyles[index].data.rounding = 0.25
                document.dimensionStyles[index].data.zeroSuppression = 8
                document.dimensionStyles[index].data.linearScale = 2
                document.dimensionStyles[index].data.decimals = 2
            }
        }
        let styles = Self.dimensionStyles(emitter)
        #expect(!styles.isEmpty)
        for style in styles {
            #expect(style.groups.map(\.code) == [105, 2, 70, 3, 45, 78, 144, 271])
            #expect(style.double(45) == 0.25)
        }
    }

    @Test("a rounding of 0 is not written, so a style without one is as it was")
    func dimensionStyleWithoutRounding() throws {
        let plain = Self.dimensionStyles(try Self.emitter())
        #expect(!plain.isEmpty)
        #expect(plain.allSatisfy { $0.first(45) == nil })

        let zero = Self.dimensionStyles(
            try Self.emitter { document in
                for index in document.dimensionStyles.indices {
                    document.dimensionStyles[index].data.rounding = 0
                }
            })
        #expect(zero.map { $0.groups.map(\.value) } == plain.map { $0.groups.map(\.value) })

        // With a rounding, the record differs by that one group.
        let rounded = Self.dimensionStyles(
            try Self.emitter { document in
                for index in document.dimensionStyles.indices {
                    document.dimensionStyles[index].data.rounding = 0.5
                }
            })
        #expect(rounded.count == plain.count)
        for (with, without) in zip(rounded, plain) {
            #expect(with.all(45) == ["0.5"])
            #expect(
                with.groups.filter { $0.code != 45 }.map(\.value) == without.groups.map(\.value))
        }
    }

    @Test("a line type scale that is not 1 is group 48, and 1 is not written")
    func lineTypeScale() throws {
        let line = EntityGeometry.line(
            start: DXF.Point(0, 0, 0), end: DXF.Point(1, 0, 0), thickness: 0,
            extrusion: DXF.Point(0, 0, 1))
        var scaled = Self.common()
        scaled.lineTypeScale = 0.5
        scaled.lineTypeFlags = 1
        scaled.color = .index(3)
        scaled.isInvisible = true
        let record = try Self.record(line, common: scaled)
        #expect(record.groups.map(\.code) == [5, 8, 6, 62, 48, 60, 10, 20, 30, 11, 21, 31])
        #expect(record.double(48) == 0.5)

        let usual = try Self.record(line)
        #expect(usual.groups.map(\.code) == [5, 8, 10, 20, 30, 11, 21, 31])
    }

    /// One application's extended data as a release from R2007 stores it: a name, an opening brace,
    /// a variable's group code with a real value, and the closing brace.
    static func styleOverride(code: Int, value: Double) -> [UInt8] {
        var bytes: [UInt8] = [0]
        let name = Array("DSTYLE".utf16)
        bytes += [UInt8(name.count), 0]
        for unit in name { bytes += [UInt8(unit & 0xFF), UInt8(unit >> 8)] }
        bytes += [2, 0]
        bytes += [70, UInt8(code & 0xFF), UInt8(code >> 8)]
        bytes += [40] + withUnsafeBytes(of: value.bitPattern.littleEndian) { Array($0) }
        bytes += [2, 1]
        return bytes
    }

    @Test("a dimension's own rounding is written with its other style overrides")
    func dimensionRoundingOverride() throws {
        let emitter = try Self.emitter()
        let store = emitter.store
        let application = try #require(
            try store.handles.first { handle in
                guard let reader = try store.reader(for: handle),
                    reader.type == ObjectType.appID,
                    case .appID(let data)? = try? store.tableRecord(handle)
                else { return false }
                return data.entry.name == "ACAD"
            })
        var common = Self.common()
        common.extendedData = [
            ObjectReader.ExtendedData(
                application: application, bytes: Self.styleOverride(code: 45, value: 0.125))
        ]
        let record = try Self.record(
            .line(
                start: DXF.Point(0, 0, 0), end: DXF.Point(1, 0, 0), thickness: 0,
                extrusion: DXF.Point(0, 0, 1)), common: common)
        let tail = record.groups.drop { $0.code != 1001 }
        #expect(tail.map(\.code) == [1001, 1000, 1002, 1070, 1040, 1002])
        #expect(tail.map(\.value) == ["ACAD", "DSTYLE", "{", "45", "0.125", "}"])
    }

    // MARK: AutoCAD's DXF

    /// The text of one corpus drawing and AutoCAD's DXF of it, as records in order.
    static func pair(_ name: String, dxf: String? = nil) throws -> (
        ours: [DXFSectionRecord], theirs: [DXFSectionRecord]
    ) {
        let corpus = try #require(Fixtures.corpus)
        let data = try Data(contentsOf: corpus.appendingPathComponent("\(name).dwg"))
        return (
            DXFGroups.sequence(text: try DWG.dxfText(data: data)),
            try DXFGroups.sequence(
                in: corpus.appendingPathComponent("\(dxf ?? name)_ascii.dxf"))
        )
    }

    static func byHandle(_ records: [DXFSectionRecord], sections: Set<String>) -> [UInt64:
        DXFRecord]
    {
        var out: [UInt64: DXFRecord] = [:]
        for item in records where sections.contains(item.section) {
            if let handle = item.record.handle { out[handle] = item.record }
        }
        return out
    }

    static func same(_ a: String?, _ b: String?) -> Bool {
        if a == b { return true }
        guard let a, let b, let x = Double(a), let y = Double(b) else { return false }
        return abs(x - y) <= 1e-9 * max(1, abs(x), abs(y))
    }

    static let allSamples = Fixtures.corpusNamesOther + Fixtures.corpusNames

    @Test(
        "every entity's line type scale equals AutoCAD's group 48, on R2000 to R2018",
        .enabled(if: Fixtures.corpus != nil))
    func corpusLineTypeScale() throws {
        for name in Self.allSamples {
            let (ours, theirs) = try Self.pair(name)
            let mine = Self.byHandle(ours, sections: ["BLOCKS", "ENTITIES"])
            let reference = Self.byHandle(theirs, sections: ["BLOCKS", "ENTITIES"])
            var compared = 0
            var scaled = 0
            for (handle, record) in mine {
                guard let other = reference[handle], other.type == record.type else { continue }
                // The scale is among AutoCAD's common groups, before the entity's own subclass.
                let expected = other.subclass("AcDbEntity").first(48)
                let found = record.groups.prefix { $0.code != 10 }.first { $0.code == 48 }?.value
                #expect(Self.same(found, expected), "\(name) \(String(handle, radix: 16))")
                compared += 1
                if expected != nil { scaled += 1 }
            }
            #expect(compared > 200, "\(name)")
            // One point of the drawing has a scale of 2.
            #expect(scaled == 1, "\(name)")
        }
    }

    @Test(
        "the dimension styles have group 45 where AutoCAD's have it, with its value",
        .enabled(if: Fixtures.corpus != nil))
    func corpusDimensionStyleRounding() throws {
        for name in Self.allSamples {
            let (ours, theirs) = try Self.pair(name)
            let mine = Self.byHandle(ours, sections: ["TABLES"]).filter {
                $0.value.type == "DIMSTYLE"
            }
            let reference = Self.byHandle(theirs, sections: ["TABLES"]).filter {
                $0.value.type == "DIMSTYLE"
            }
            #expect(mine.count == 6 && Set(mine.keys) == Set(reference.keys), "\(name)")
            for (handle, record) in mine {
                let other = reference[handle]?.subclass("AcDbDimStyleTableRecord")
                // No style of the samples rounds, and AutoCAD writes no group 45 for them.
                #expect(Self.same(record.first(45), other?.first(45)), "\(name) \(handle)")
                #expect(record.first(45) == nil, "\(name) \(handle)")
            }
        }
    }

    /// The style overrides among a record's extended data: the application name, `DSTYLE` and
    /// what is between the braces that follow, or nothing when the record has none.
    ///
    /// The R2000 sample keeps other data of AutoCAD's own on three dimensions, which AutoCAD's
    /// DXF leaves out and the text has, so the whole of the extended data is not compared.
    static func styleOverrides(_ record: DXFRecord) -> [DXFGroup] {
        let groups = record.groups
        guard
            let name = groups.firstIndex(where: { $0.code == 1000 && $0.value == "DSTYLE" }),
            name > 0, groups[name - 1].code == 1001,
            let end = groups[name...].firstIndex(where: { $0.code == 1002 && $0.value == "}" })
        else { return [] }
        return Array(groups[(name - 1)...end])
    }

    @Test(
        "a dimension's style overrides equal AutoCAD's extended data, group for group",
        .enabled(if: Fixtures.corpus != nil))
    func corpusDimensionOverrides() throws {
        for name in Self.allSamples {
            let (ours, theirs) = try Self.pair(name)
            let mine = Self.byHandle(ours, sections: ["BLOCKS", "ENTITIES"])
            let reference = Self.byHandle(theirs, sections: ["BLOCKS", "ENTITIES"])
            var withOverrides = 0
            for (handle, other) in reference where other.type == "DIMENSION" {
                let expected = Self.styleOverrides(other)
                let record = try #require(mine[handle], "\(name) \(handle)")
                let found = Self.styleOverrides(record)
                #expect(found.map(\.code) == expected.map(\.code), "\(name) \(handle)")
                for (a, b) in zip(found, expected) {
                    #expect(Self.same(a.value, b.value), "\(name) \(handle) group \(a.code)")
                }
                if !expected.isEmpty { withOverrides += 1 }
            }
            #expect(withOverrides == 3, "\(name)")
        }
    }

    @Test(
        "a spline's tangents are written for a fit-point spline only, and fit AutoCAD's control points",
        .enabled(if: Fixtures.corpus != nil))
    func corpusSplineTangents() throws {
        for name in Self.allSamples {
            let (ours, theirs) = try Self.pair(name)
            let mine = Self.byHandle(ours, sections: ["ENTITIES"]).filter {
                $0.value.type == "SPLINE"
            }
            let reference = Self.byHandle(theirs, sections: ["ENTITIES"])
            #expect(mine.count == 2, "\(name)")
            var withTangents = 0
            for (handle, record) in mine {
                let other = try #require(reference[handle], "\(name) \(handle)")
                // The bits above 8 say how the spline was made: `SplineFlagsTests` compares them.
                #expect(
                    (record.int(70) ?? 0) & 15 == (other.int(70) ?? 0) & 15, "\(name) \(handle)")
                #expect(record.first(71) == other.first(71), "\(name) \(handle)")
                let fits = CurveOracle.points(record, 11, 21, 31)
                guard !fits.isEmpty else {
                    #expect(record.first(12) == nil && record.first(13) == nil, "\(name)")
                    #expect(record.first(72) == other.first(72), "\(name) \(handle)")
                    #expect(record.first(73) == other.first(73), "\(name) \(handle)")
                    continue
                }
                // AutoCAD's DXF has the control points of the cubic through the two fit points:
                // one Bezier segment, whose inner control points are a third of each tangent in
                // from the ends.
                let start = try #require(CurveOracle.point(record, 12, 22, 32), "\(name)")
                let end = try #require(CurveOracle.point(record, 13, 23, 33), "\(name)")
                let controls = CurveOracle.points(other, 10, 20, 30)
                #expect(fits.count == 2 && controls.count == 4, "\(name) \(handle)")
                guard fits.count == 2, controls.count == 4 else { continue }
                let inner = [
                    DXF.Point(
                        fits[0].x + start.x / 3, fits[0].y + start.y / 3, fits[0].z + start.z / 3),
                    DXF.Point(fits[1].x - end.x / 3, fits[1].y - end.y / 3, fits[1].z - end.z / 3),
                ]
                #expect(
                    CurveOracle.near(controls, [fits[0], inner[0], inner[1], fits[1]]),
                    "\(name) \(handle)")
                // The tangents come after the counts and before the fit points.
                let codes = record.groups.map(\.code)
                #expect(
                    codes.drop { $0 != 74 }.dropFirst().prefix(7) == [44, 12, 22, 32, 13, 23, 33],
                    "\(name) \(handle)")
                withTangents += 1
            }
            // From R2013 the second spline of the drawing is kept as its fit points.
            #expect(
                withTangents == (name == "sample_AC1027" || name == "sample_AC1032" ? 1 : 0),
                "\(name)")
        }
    }
}
