import Foundation
import Testing

@testable import SwiftDWG

/// The names of anonymous blocks that the file names only `*` and a letter (issue 28).
///
/// AutoCAD writes the whole name (`*D12`) in the BLOCK entity. Some R2000 files of other programs
/// write `*D` there for every dimension block, so each `DIMENSION` named the same block. No drawing
/// with a licence that allows committing it does that, so these tests take a committed AutoCAD
/// drawing with two anonymous blocks (`*U3` and `*U4`) and put a BLOCK entity that states only
/// `*U` in place of each one's own, which is what those files hold.
@Suite("Names of anonymous blocks")
struct AnonymousBlockNameTests {
    /// The two anonymous block records of `BLOCKPOINTPARAMETER.dwg`, in the file's order.
    static let first: UInt64 = 0x282
    static let second: UInt64 = 0x29C

    static func intactStore() throws -> ObjectStore {
        try ObjectStore(try Container(try Fixtures.data("BLOCKPOINTPARAMETER.dwg")))
    }

    /// `whole` with the BLOCK entity of each of these block records stating the name given.
    static func store(
        naming names: [UInt64: String], in whole: ObjectStore
    ) throws -> ObjectStore {
        var objects = whole.objects
        var map = whole.map
        for (record, name) in names.sorted(by: { $0.key < $1.key }) {
            guard case .blockHeader(let header)? = try whole.tableRecord(record) else {
                Issue.record("\(record) is not a block record")
                continue
            }
            var entity = SyntheticObject(
                version: whole.container.version, type: ObjectType.block, entityMode: 0,
                owner: record)
            entity.string(name)
            map[header.blockEntity] = objects.count
            objects += entity.bytes()
        }
        return ObjectStore(
            container: whole.container, classes: whole.classes, map: map, objects: objects,
            textEncoding: whole.textEncoding)
    }

    /// What a DXF text says of its blocks and of the records that name one.
    struct Naming {
        /// The handles of the entities of each block, by the block's name.
        var contents: [String: [UInt64]] = [:]
        /// How many BLOCK records have each name.
        var count: [String: Int] = [:]
        /// The block each `INSERT` and `DIMENSION` names in group 2, by the entity's handle.
        var named: [UInt64: String] = [:]

        init(text: String) {
            var open: String?
            for item in DXFGroups.sequence(text: text) {
                let record = item.record
                if item.section == "BLOCKS" {
                    if record.type == "BLOCK" {
                        let name = record.first(2) ?? ""
                        open = name
                        count[name, default: 0] += 1
                        contents[name, default: []] += []
                        continue
                    }
                    if record.type == "ENDBLK" {
                        open = nil
                        continue
                    }
                    if let open, let handle = record.handle {
                        contents[open, default: []].append(handle)
                    }
                }
                if record.type == "INSERT" || record.type == "DIMENSION", let handle = record.handle
                {
                    named[handle] = record.first(2) ?? ""
                }
            }
        }

        /// The entities of the block this entity names, or `nil` when it names none or the name
        /// is that of more than one block.
        func contents(namedBy handle: UInt64) -> [UInt64]? {
            guard let name = named[handle], count[name] == 1 else { return nil }
            return contents[name]
        }
    }

    static func text(of store: ObjectStore) throws -> String {
        var emitter = DXFEmitter(try Document(store: store))
        return emitter.text()
    }

    @Test("a name is bare when it is an asterisk and one letter")
    func bareNames() {
        for name in ["*D", "*U", "*X", "*T", "*E", "*A", "*d"] {
            #expect(Document.isBareAnonymousName(name), "\(name)")
        }
        for name in [
            "*D1", "*U12", "*", "D", "*1", "**", "*Model_Space", "*Paper_Space", "*DD", "",
        ] {
            #expect(!Document.isBareAnonymousName(name), "\(name)")
        }
    }

    @Test("the drawing as AutoCAD wrote it keeps the names its BLOCK entities give")
    func fullNamesKept() throws {
        let document = try Document(store: try Self.intactStore())
        #expect(document.blockNames[Self.first] == "*U3")
        #expect(document.blockNames[Self.second] == "*U4")
        #expect(document.blockNames[document.modelSpace] == "*Model_Space")
        #expect(document.blockNames[document.paperSpace] == "*Paper_Space")
    }

    @Test("two blocks whose BLOCK entities both say *U get a name each, in the file's order")
    func bareNamesNumbered() throws {
        let whole = try Self.intactStore()
        let bare = try Self.store(naming: [Self.first: "*U", Self.second: "*U"], in: whole)
        let document = try Document(store: bare)
        #expect(document.blockNames[Self.first] == "*U1")
        #expect(document.blockNames[Self.second] == "*U2")
        #expect(document.blocks.map(\.name).filter { $0.hasPrefix("*U") } == ["*U1", "*U2"])
        // The spaces have names that start with an asterisk too, and keep them.
        #expect(document.blockNames[document.modelSpace] == "*Model_Space")
        #expect(document.blockNames[document.paperSpace] == "*Paper_Space")
        #expect(document.lostRecords.isEmpty)

        let intact = Naming(text: try Self.text(of: whole))
        let found = Naming(text: try Self.text(of: bare))
        #expect(found.count.values.allSatisfy { $0 == 1 }, "\(found.count)")
        #expect(found.count["*U"] == nil)
        // Every INSERT names one block, and it is the block it names in the drawing as written.
        #expect(!intact.named.isEmpty)
        #expect(Set(found.named.keys) == Set(intact.named.keys))
        for handle in intact.named.keys.sorted() {
            let expected = intact.contents(namedBy: handle)
            #expect(expected?.isEmpty == false, "\(handle)")
            #expect(found.contents(namedBy: handle) == expected, "\(handle)")
        }
        #expect(Set(found.named.values).count == Set(intact.named.values).count)
    }

    @Test("the BLOCK record and both of its name groups carry the new name")
    func blockRecordGroups() throws {
        let whole = try Self.intactStore()
        let bare = try Self.store(naming: [Self.first: "*U", Self.second: "*U"], in: whole)
        // But for the names, the text is the one the drawing as written gives.
        let expected = try Self.text(of: whole)
            .replacingOccurrences(of: "\n*U3\n", with: "\n*U1\n")
            .replacingOccurrences(of: "\n*U4\n", with: "\n*U2\n")
        let found = try Self.text(of: bare)
        #expect(found == expected)
        let blocks = DXFGroups.sequence(text: found).map(\.record).filter { $0.type == "BLOCK" }
        for name in ["*U1", "*U2"] {
            let block = blocks.filter { $0.first(2) == name }
            #expect(block.count == 1, "\(name)")
            #expect(block.first?.first(3) == name)
        }
    }

    @Test("two dimensions drawn by two bare blocks name a block each, which holds its own entities")
    func dimensionsNameTheirOwnBlocks() throws {
        let whole = try Self.intactStore()
        let bare = try Self.store(naming: [Self.first: "*U", Self.second: "*U"], in: whole)
        let document = try Document(store: bare)
        var emitter = DXFEmitter(document)
        for (handle, block) in [(UInt64(0x9001), Self.first), (UInt64(0x9002), Self.second)] {
            var dimension = DimensionData(kind: .linear, typeFlags: 32)
            dimension.block = block
            emitter.write(
                DecodedEntity(
                    common: EntityCommon(handle: handle), geometry: .dimension(dimension)),
                space: .model)
        }
        let dimensions = DXFGroups.records(text: emitter.writer.text)
        let one = try #require(dimensions[0x9001]?.first(2))
        let two = try #require(dimensions[0x9002]?.first(2))
        #expect(one != two)
        #expect(one == "*U1" && two == "*U2")

        // The block each name is given to holds the entities of the record the dimension points at.
        let naming = Naming(text: try Self.text(of: bare))
        for (name, record) in [(one, Self.first), (two, Self.second)] {
            let entities = document.blocks.first { $0.handle == record }?.entities
            #expect(entities?.isEmpty == false)
            #expect(naming.count[name] == 1)
            #expect(naming.contents[name] == entities, "\(name)")
        }
        #expect(naming.contents[one] != naming.contents[two])
    }

    @Test("a number another block has is passed over, whatever the case of its name")
    func collision() throws {
        let whole = try Self.intactStore()
        // The first block is really `*U1`; the second states only `*U`.
        let real = try Document(
            store: try Self.store(naming: [Self.first: "*U1", Self.second: "*U"], in: whole))
        #expect(real.blockNames[Self.first] == "*U1")
        #expect(real.blockNames[Self.second] == "*U2")
        // The same with the named block after the bare one in the file.
        let after = try Document(
            store: try Self.store(naming: [Self.first: "*U", Self.second: "*U1"], in: whole))
        #expect(after.blockNames[Self.first] == "*U2")
        #expect(after.blockNames[Self.second] == "*U1")
        let lower = try Document(
            store: try Self.store(naming: [Self.first: "*u1", Self.second: "*U"], in: whole))
        #expect(lower.blockNames[Self.first] == "*u1")
        #expect(lower.blockNames[Self.second] == "*U2")
        // Each letter is counted on its own.
        let letters = try Document(
            store: try Self.store(naming: [Self.first: "*D", Self.second: "*U"], in: whole))
        #expect(letters.blockNames[Self.first] == "*D1")
        #expect(letters.blockNames[Self.second] == "*U1")

        let naming = Naming(
            text: try Self.text(
                of: try Self.store(naming: [Self.first: "*U1", Self.second: "*U"], in: whole)))
        #expect(naming.count.values.allSatisfy { $0 == 1 }, "\(naming.count)")
    }

    @Test("a BLOCK entity that cannot be read leaves the record's bare name, which is numbered")
    func unreadableBlockEntity() throws {
        let whole = try Self.intactStore()
        var entities: [UInt64] = []
        for record in [Self.first, Self.second] {
            if case .blockHeader(let header)? = try whole.tableRecord(record) {
                entities.append(header.blockEntity)
            }
        }
        #expect(entities.count == 2)
        let document = try Document(store: DamagedFileTests.remove(entities, from: whole))
        #expect(document.blockNames[Self.first] == "*U1")
        #expect(document.blockNames[Self.second] == "*U2")
    }

    @Test(
        "every dimension of the R2000 sample names its own block when the file states only *D",
        .enabled(if: Fixtures.corpus != nil))
    func corpusDimensions() throws {
        let corpus = try #require(Fixtures.corpus)
        let data = [UInt8](
            try Data(contentsOf: corpus.appendingPathComponent("sample_AC1015.dwg")))
        let whole = try ObjectStore(try Container(data))
        let document = try Document(store: whole)
        // Every anonymous block's BLOCK entity is cut down to what its record says.
        var names: [UInt64: String] = [:]
        for block in document.blocks
        where block.record.isAnonymous && Document.isBareAnonymousName(block.record.entry.name) {
            names[block.handle] = block.record.entry.name
        }
        #expect(names.values.filter { $0 == "*D" }.count > 1)
        let bare = try Self.store(naming: names, in: whole)

        let intact = Naming(text: try Self.text(of: whole))
        let found = Naming(text: try Self.text(of: bare))
        #expect(found.count.values.allSatisfy { $0 == 1 }, "\(found.count.filter { $0.value > 1 })")
        #expect(Set(found.named.keys) == Set(intact.named.keys))
        var dimensions = 0
        for handle in intact.named.keys.sorted() {
            guard let expected = intact.contents(namedBy: handle) else { continue }
            #expect(found.contents(namedBy: handle) == expected, "\(handle)")
            if intact.named[handle]?.hasPrefix("*D") == true { dimensions += 1 }
        }
        #expect(dimensions > 1)
    }
}
