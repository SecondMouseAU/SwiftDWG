extension Document {
    /// Whether a block name is `*` and one letter with no number, such as `*D` or `*U`.
    ///
    /// That is how a block record writes the name of an anonymous block, and it is the name of
    /// every block of its type, so it does not say which block is meant. `*Model_Space` and
    /// `*Paper_Space` are longer and are never one.
    static func isBareAnonymousName(_ name: String) -> Bool {
        let scalars = Array(name.unicodeScalars)
        guard scalars.count == 2, scalars[0] == "*", scalars[1].isASCII else { return false }
        return scalars[1].properties.isAlphabetic
    }

    /// Gives each block that the file names only `*` and a letter a name of its own.
    ///
    /// AutoCAD writes the whole name of an anonymous block (`*D12`) in its BLOCK entity. Some
    /// other programs write `*D` there too, for every dimension block of the drawing, and a BLOCK
    /// entity that cannot be read leaves only the record's name, which is as short. A `DIMENSION`
    /// or an `INSERT` names its block in group 2, so with one name for all of them it names none.
    ///
    /// Each such block gets the letter and a number, as AutoCAD's own DXF export names them:
    /// `*D1`, `*D2` and so on, counted from 1 for each letter, in the order the blocks are in
    /// (the order of the block control object, which is the order they are written in). A number
    /// that would make a name another block of the drawing has, whatever its case, is passed
    /// over. The new name is in `blocks` and in `blockNames`, so every record that names the
    /// block names it the same way. A block whose name has a number already, the model space and
    /// the paper spaces are left as they are.
    mutating func numberBareAnonymousBlocks() {
        var taken = Set(blocks.map { $0.name.uppercased() })
        var last: [String: Int] = [:]
        for index in blocks.indices {
            let block = blocks[index]
            guard Self.isBareAnonymousName(block.name), block.handle != modelSpace,
                block.handle != paperSpace
            else { continue }
            var number = last[block.name.uppercased(), default: 0] + 1
            while taken.contains("\(block.name)\(number)".uppercased()) { number += 1 }
            last[block.name.uppercased()] = number
            let name = "\(block.name)\(number)"
            taken.insert(name.uppercased())
            blocks[index].name = name
            blockNames[block.handle] = name
        }
    }
}
