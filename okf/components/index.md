---
type: component
title: Components index
resource: https://github.com/SecondMouseAU/SwiftDWG
tags: [index]
description: Public modules and API surfaces exposed by SwiftDWG.
timestamp: 2026-12-25
---

# Components

- **`SwiftDWG`** (library): reads a DWG into SwiftDXF's `DXF.Drawing`, for R14 to R2018
  (`AC1014` to `AC1032`; R13, `AC1012`, is written and has never run, and the README status table
  says what each release is checked against). Everything public is on the `DWG` namespace:
  - `DWG.read(contentsOf:options:)` and `DWG.read(data:options:)` return the drawing, with
    SwiftDXF's `DXF.ReadOptions` (`Read.swift`).
  - `DWG.dxfText(data:)` returns the DXF text the drawing is read from.
  - `DWG.version(of:)` and `DWG.looksLikeDWG(_:)` tell a DWG, and the release it was saved as
    (`DWG.Version`, `AC1006` to `AC1032`), from its first bytes (`Version.swift`).
  - `DWG.readerVersion` is the package's own release (next item).
  - `DWG.SkippedKind`, `DWG.notDecodedPrefix`, `DWG.unreadablePrefix` and
    `DWG.unreadableTableTypes` name what the reader leaves out (see "Skipped records" under
    Assembly).
  - `DWG.Error` is why a drawing could not be read (see "Errors").
- **Reader version** (`DWG+ReaderVersion.swift`): `DWG.readerVersion`, a plain `major.minor.patch`
  string equal to the release tag, for a consumer to keep beside a drawing as a record of which
  release read it. It cannot know its own tag, so it is set by hand in the change that prepares a
  release, and checked where the tag exists: the `release-version` workflow
  (`.github/workflows/release-version.yml`) runs `Scripts/check-reader-version.sh <tag>` on every
  release tag and fails if the two differ. `ReaderVersionTests` pins the format, runs the script,
  and checks that the constant is never older than the latest tag in the checkout. It may be newer,
  so the pull request that bumps it stays green. The suite also fails unless the README names the
  same release in its Status line, in the `from:` of its Install snippet and in the
  `DWG.readerVersion` comment of its Use block, so the change that sets the constant changes those
  three too. The 0.2.0 tag is from before the constant, so a package resolved at 0.2.0 does not
  have it; 0.3.0 is the first release that does.
- **Bit reader** (`Internal/BitReader.swift`): the bit-coded values a DWG is made of, at any bit
  position (`BB`, `BS`, `BL`, `BLL`, `BD`, `DD`, `MC`, `MS`, handles, text), with a version-aware
  extrusion, thickness and text. Every read that runs past the end throws, never traps.
- **Container** (`Internal/Container.swift`, `Internal/LZ77.swift`): the outer structure of an
  R2004 or later file. It decrypts the header, reads the page map and the section map, and puts a
  named section back together from its compressed pages (`Container.section(_:)`). R13 to R2000 files (`AC1012` to
  `AC1015`) have no pages: the header lists where each section is, and the objects are addressed by
  position in the whole file. R2007 files (`AC1021`) use a different
  page layout: Reed-Solomon interleaving and their own LZ77 (`Internal/LZ77AC21.swift`).
  A value the file declares is checked before it is used: 64-bit addresses, sizes and counts go
  through `uint64AsInt` (refused above 2^62, since `Int(_:)` traps there), a page starts inside its
  section, and the pages of all sections together are limited, so that a corrupt file ends in a
  `DWG.Error` and not in a trap or in memory without end (`ContainerTests`, `CorruptInputTests`).
- **Header variables** (`Internal/HeaderReader.swift`, `Internal/HeaderReader+Dimensions.swift`,
  `Internal/HeaderVariables.swift`, `Internal/CodePage.swift`): reads the `AcDb:Header` section into a
  `HeaderVariables`, with the system variables under the names DXF gives them (`$INSUNITS`,
  `$EXTMIN`, `$DIMSCALE`) and the handles of the table control objects, the dictionaries and the
  current styles under ACadSharp's names (`BLOCK_CONTROL_OBJECT`, `CLAYER`, ...). From R2007 the
  text and the handles are read from their own streams. What is checked, and against what:
  - `AC1015`, `AC1018`, `AC1021`, `AC1024`, `AC1027`, `AC1032` against AutoCAD's own DXF export of
    the same drawing: every variable both have is equal, except the few the two saves cannot agree
    on (the next handle and the times a save moves on, a GUID that is new at each save, and true
    colours, which DXF writes as the nearest palette index).
  - `AC1014` has no DXF export, so it is compared with the `AC1015` one: the drawing's own state is
    equal, and the differences (a viewport count, a block name's case, the times) are named in
    the tests. It keeps the local creation and save times, `$TDCREATE` and `$TDUPDATE`, where R2000
    and later keep universal time.
  - For every release the handles the header names are looked up in the file's own object stream and
    must be objects of the right kind, which is the only check of R14's and R2000's two viewport
    entity header handles, as DXF does not write them.
  - R13 (`AC1012`) shares the R14 code and has no sample file, so it has never run.
- **Errors** (`Errors.swift`): `DWG.Error` (`notADWG`, `unsupportedVersion`, `truncated`,
  `invalid`).
- **Classes and object map** (`Internal/Classes.swift`, `Internal/ObjectMap.swift`): the file's
  custom classes by number, and the offset of every object by handle. `ObjectStore` ties them to
  the objects section and decodes an object on request. An R14 file keeps its lightweight
  polylines and hatches as classes, with no fixed type code, so an object whose type is the number
  of a class named `LWPOLYLINE` or `HATCH` is read as that fixed type, with the same decoder
  (`Internal/ObjectType+Classes.swift`, after ACadSharp's `readUnlistedType`). One that then cannot
  be read is counted as `UNREADABLE_LWPOLYLINE` or `UNREADABLE_HATCH`.
- **Object reader** (`Objects/ObjectReader.swift`, `Objects/EntityCommon.swift`): an object's three
  runs of bits (data, strings from R2007, handles), the data every object starts with, and the
  common part of every entity (layer, colour, line type, owner). `Objects/Geometry.swift` decodes
  `LINE`, `CIRCLE`, `ARC` and `POINT`.
- **TEXT, MTEXT, INSERT, MINSERT** (`Objects/Text.swift`, `Objects/Insert.swift`,
  `Objects/TextSupport.swift`): `TextData`, `MTextData` and `InsertData` in the file's own terms
  (radians, OCS, handles for the text style, block record, attributes and SEQEND). The insert
  keeps the handles assembly needs. `TextSupport.swift` holds the CMC colour read and the count
  check. Checked against AutoCAD's DXF in `TextTests.swift` and `InsertTests.swift`, and with
  constructed objects (`TextSupportTests.swift`) for the R13 to R2000 and R2007 layouts the
  container cannot read yet.
- **ATTRIB and ATTDEF** (`Objects/Attributes.swift`, `Assembly/DXFEmitter+Attributes.swift`):
  `AttributeData` is a `TextData` plus the tag, prompt (ATTDEF), flags, field length, position
  lock (R2007), version byte (R2010) and, from R2018, the attribute type and the MTEXT a
  multi-line attribute embeds. The embedded MTEXT is read from its entity mode on, with its
  entity properties read and dropped (`readEntityMode(into:)`, `readEntityProperties(into:)` in
  `EntityCommon.swift`, `readMTextFields()` in `Text.swift`), as ACadSharp's
  `readCommonAttData` does. An ATTDEF is an entity of its block. An ATTRIB is owned by its
  INSERT and is in no block's list of entities, in any release (checked on every sample), so it
  is written only with its INSERT: the INSERT record gets group 66, the attributes follow, then
  the SEQEND with its own layer. Before R2004 the INSERT names the first and the last attribute
  and each names its neighbours, which `EntityChain` walks as it does for a block, so a damaged
  attribute in the middle does not lose the ones after it. An attribute that cannot be read is
  written as `UNREADABLE_ATTRIB` and the INSERT is still written; a definition that cannot be read
  is `UNREADABLE_ATTDEF`. An ATTRIB that is reached as a block's own entity is not written there,
  which no sample does. Compared with AutoCAD's DXF in `AttributeTests` group for group (needs
  `DWG_CORPUS`: the committed drawings have no attribute), with constructed objects for every
  release in `AttributeSupportTests`.
- **Curves, polylines and surfaces** (`Objects/Curves.swift`, `Objects/Polylines.swift`,
  `Objects/Surfaces.swift`, `Objects/CurvesSupport.swift`): `ELLIPSE`, `SPLINE`, `LWPOLYLINE`, 2D
  and 3D `POLYLINE` with their `VERTEX` and `SEQEND`, `SOLID`, `TRACE` and `3DFACE`, in the file's
  own terms. A polyline carries the handles of its vertices and its `SEQEND`, for assembly. Compared
  with AutoCAD's DXF in `CurvesTests`, `PolylinesTests` and `SurfacesTests`; polyface and mesh
  polylines are not decoded yet. R14's lightweight polylines keep the handles of the R2000 sample,
  and are compared with its DXF by handle in `ClassEntityTests`. A spline is one of two forms:
  control points and knots, or fit points with a tangent for each end (`SplineData.startTangent`,
  `endTangent`; all zeros when not set). Only the fit-point form holds tangents. The emitter writes
  them as groups 12 and 13 after the counts, each only when it is not zero
  (`Tests/SwiftDWGTests/EmittedValuesTests.swift`). AutoCAD's DXF of the samples has no fit-point
  spline (it writes the R2013 and R2018 one as the control points it works out), so the values are
  checked through those control points, which are a third of each tangent in from the ends, and
  the place of the groups and the omission of a zero tangent follow ACadSharp's DXF writer, not an
  AutoCAD export. Group 70 of the fit-point form says how the spline was made
  (`DXFEmitter.splineFlags`, #32): 1024 when the file's method flags say fit points, and 32, 64 or
  128 for a knot parameter of 0 (chord length), 1 (square root) or 2 (uniform). R2013 and later
  store both; for an earlier release the decoder leaves the fit-point flag and chord length, which
  is what AutoCAD's DXF of an R2000 drawing has (1064). The same form has group 44, the fit
  tolerance, after the counts and before the tangents. The control-point form has neither, since
  no sample shows a file that says how such a spline was made: AutoCAD's DXF of the R2000 to R2010
  samples has 1160 for a spline those files keep as control points, and the text has 8, which
  `SplineFlagsTests` pins. That suite compares group 70 of every spline of the samples with
  AutoCAD's DXF (`DWG_CORPUS`), and the flags, fit tolerance, tangents and fit points of fit-point
  splines with AutoCAD's DXF of any drawing in the folder `DWG_SPLINE_PAIRS` names (a `.dwg` with
  its `.dxf` beside it). The square-root bit and a closed fit-point spline are in no sample. The
  knot and control-point tolerances (groups 42 and 43) are not written.
- **DXF writer** (`Internal/DXFWriter.swift`): writes group codes and values as ASCII DXF. A drawing
  read from a DWG is handed to SwiftDXF as DXF text, so that it goes through the same code as one
  that came from a DXF (extrusions, block references, paper space, identities).
- **Dimensions, leaders and hatches** (`Objects/Dimensions.swift`, `Objects/Leader.swift`,
  `Objects/Hatch.swift`, `Objects/DimensionsSupport.swift`): `DIMENSION` of all seven kinds
  (`DimensionData`: definition points, text, rotations, the measurement, the type code as DXF
  group 70 composes it, the style and anonymous block handles), `LEADER` and `HATCH` (boundary
  paths of polylines and of line, arc, ellipse and spline edges, pattern lines, seed points,
  gradient). Compared with AutoCAD's DXF on R2004 to R2018 in `DimensionsTests`, `LeaderTests` and
  `HatchTests`; `DimensionsSupportTests` builds objects no sample has. The R2000 and R2007 paths
  are checked against a file only through the whole drawing (`DrawingOracleTests`), not field by
  field, with one exception: the hatch layout before R2004, which R14 and R2000 share, is compared
  field by field with the R2000 sample's DXF through R14's hatches, by handle, in
  `ClassEntityTests`. The pattern lines of the DXF text are compared with AutoCAD's on R14 to R2018
  in `HatchTests`.
- **TOLERANCE and WIPEOUT** (`Objects/Tolerance.swift`, `Objects/Wipeout.swift`,
  `Assembly/DXFEmitter+Tolerance.swift`, `Assembly/DXFEmitter+Wipeout.swift`): `ToleranceData` (the
  frame text of group 1, insertion point, direction, extrusion, dimension style handle; R13 and R14
  keep three more values that DXF has no group for, which are skipped) and `WipeoutData` (class
  version, insertion point, U and V vectors, image size, display flags, clipping state, brightness,
  contrast, fade, the clip mode from R2010, the clip boundary type and its vertices, and the handles
  of the image definition and its reactor). A WIPEOUT has no fixed type code: the file defines a
  class of that name and its objects carry the class number, which `ObjectType.fixedCode(of:)`
  turns into `ObjectType.wipeout`, a code of this reader's own that no file can hold. The emitter
  leaves a tolerance's direction (11) and extrusion (210) out when they are the usual ones, as
  AutoCAD does, and writes a polygonal clip boundary closed (the first vertex repeated and counted
  in group 91), as AutoCAD does. Compared with AutoCAD's DXF by handle, group by group, on R2000 to
  R2018 (three tolerances and one wipeout in each sample) in `ToleranceTests` and `WipeoutTests`,
  and on the R14 sample against the R2000 DXF, which keeps their handles. Objects built by hand
  cover every release, including the R2007 string stream and the clip mode of R2010 and later.
  No sample has a tolerance with a direction or extrusion that is not the usual, or a wipeout with a
  rectangular clip boundary, so those are checked only against objects built by hand.
- **Table records** (`Objects/TableRecords.swift`, `Objects/Tables*.swift`): the symbol tables and
  what hangs off them, read by `ObjectStore.tableRecord(_:)`: the control object of each table (its
  entry handles), block records, layers, line types, text styles, dimension styles (every variable
  the file stores), application names, dictionaries, layouts with their plot settings, and the
  `BLOCK` and `ENDBLK` entities. Handles stay numbers; naming them is left to the code that builds
  the drawing. `Tables*.swift` also holds the colour reader that table entries use. Of a dimension
  style's variables the DXF text has five, each only when it is not the default, as AutoCAD writes
  a `DIMSTYLE` record: the postfix (group 3), the rounding (45), the zero suppression (78), the
  linear scale (144) and the decimal places (271). The others are decoded and not written.
- **Oracle tests** (`Tests/SwiftDWGTests/EntityOracleTests.swift`): decoded entities against the ones in
  AutoCAD's own DXF export, by handle.
- **Table oracle tests** (`Tests/SwiftDWGTests/TableOracleTests.swift`): the same comparison for
  the table records, by handle, field by field. Objects that only one of the two files of a sample
  has are counted, and the entries among them are paired by name.
- **Assembly** (`Assembly/Document.swift`, `Assembly/DXFEmitter.swift`,
  `Assembly/DXFEmitter+Entities.swift`, `Assembly/DXFEmitter+Skipped.swift`, `Read.swift`): `DWG.read(contentsOf:)` loads the header, the tables and the blocks into a
  `Document`, resolves every handle to the name a DXF uses, writes the DXF text with AutoCAD's own
  group codes, and hands it to SwiftDXF. `DWG.dxfText(data:)` returns that text. The comparison with
  AutoCAD's DXF is in `Tests/SwiftDWGTests/DrawingOracleTests.swift`. A table control object that
  cannot be read throws. A table record or block that cannot be read is kept in
  `Document.lostRecords`, and an entity, an object that cannot be opened or a polyline with a
  vertex that cannot be read is written as it is found: each as an `UNREADABLE_<type>` record, so
  SwiftDXF counts it (`Tests/SwiftDWGTests/DamagedFileTests.swift`). An entity of a type no decoder
  is written for is counted too, as `NOT_DECODED_<type>`: see the next item.
  - **Names of anonymous blocks** (`Assembly/Document+AnonymousBlockNames.swift`): a block's name
    is its BLOCK entity's when that has one, and its record's otherwise. AutoCAD writes the whole
    name of an anonymous block in the BLOCK entity (`*D12`); the record has only `*` and the type
    letter. Some R2000 files that AutoCAD did not write state `*D` in the BLOCK entity too, for
    every dimension block (their spaces are `*MODEL_SPACE` and `*PAPER_SPACE`, in capitals), so
    every `DIMENSION` named one block (#28). `Document.numberBareAnonymousBlocks()`, run at the
    end of `loadBlocks()`, gives each block whose name is `*` and one letter the letter and a
    number: counted from 1 for each letter, in the order of `Document.blocks` (the block control
    object's entries, which is the order the blocks are written in), passing over a number that
    would make a name another block has, compared without case. It sets `Block.name` and
    `blockNames[handle]`, which is where the `BLOCK` record (groups 2 and 3) and group 2 of
    `INSERT` and `DIMENSION` take the name from, so they agree. The model space, the paper spaces
    and a name that has a number are not touched, so a file AutoCAD wrote gives the same text as
    before. The DXF text has no `BLOCK_RECORD` table, so there is no record there to rename. No
    drawing that may be committed has such names, so `AnonymousBlockNameTests` puts a BLOCK
    entity that states only `*U` in place of the two anonymous blocks' own in
    `BLOCKPOINTPARAMETER.dwg`, and does the same to every anonymous block of the R2000 sample
    (needs `DWG_CORPUS`), then checks that each `INSERT` and `DIMENSION` names the block it
    names in the drawing as written.
  - **Skipped records** (`SkippedKind.swift`, `Assembly/DXFEmitter+Skipped.swift`): the public
    `DWG.SkippedKind` is the one place the names of what the reader leaves out are made and taken
    apart: `NOT_DECODED_<type>` (`DWG.notDecodedPrefix`) for an entity of a type no decoder reads,
    `UNREADABLE_<type>` (`DWG.unreadablePrefix`) for damage, `UNREADABLE_OBJECT`, and
    `UNREADABLE_<table>` for a lost table record (`DWG.unreadableTableTypes`: `LAYER`, `LTYPE`,
    `STYLE`, `DIMSTYLE`, `BLOCK_RECORD`). The emitter writes every marker through
    `DXFEmitter.writeSkipped`, which takes a `DWG.SkippedKind`, and a consumer classifies a key of
    `DXF.Drawing.skipped` with `DWG.SkippedKind(typeName:)`, so the two cannot drift. The public
    surface of `SkippedKind` is its four cases, `Table` (the five table names, as raw values),
    `typeName` (the key a kind is counted under), `init?(typeName:)` and `isUnreadable` (`false` for
    `.notDecoded` only). All of it, and the three statics, is new in 0.3.0. In 0.2.0 an entity the
    reader does not decode was counted under its own type name (`VIEWPORT`), with no layer, so
    0.3.0 changes the keys a consumer sees: a lookup of `"VIEWPORT"` finds nothing and the key is
    `NOT_DECODED_VIEWPORT`, on the entity's layer, in `skipped`, `skippedByLayer` and, for an entity
    in paper space, `paperSpace` (SwiftDXF tallies it there by the record's type). 0.2.0 also left
    a proxy entity and an object of no entity type in a block's list of entities out without a
    count; they are now `NOT_DECODED_ACAD_PROXY_ENTITY` and `UNREADABLE_OBJECT`. A marker is
    never named as a type SwiftDXF models: an empty `TOLERANCE` or `WIPEOUT` record is read by
    SwiftDXF as an entity with nothing in it, so what is not decoded gets its own name. Which
    types are not decoded is `ObjectType.typeName(_:classes:)` (`Internal/ObjectType+Names.swift`):
    a type that gets a decoder moves to `ObjectType.decodedTypeName(_:)` and is then no longer
    counted. A marker carries the entity's layer (group 8), read by
    `ObjectReader.readEntityCommon(into:)` without decoding the entity, so SwiftDXF's
    `skippedByLayer` counts it where AutoCAD's DXF does. `readEntityCommon(into:)` keeps what it
    read when a field fails, so an entity that fails part way is counted on its layer if that was
    read; with no layer read, the marker has none. Checked against AutoCAD's DXF for the six
    samples with one, handle by handle, and by SwiftDXF's `skippedByLayer` for the entities of
    types that SwiftDXF skips (`Tests/SwiftDWGTests/SkippedRecordTests.swift`); hand-built objects
    reach the failures after the layer and before it.
  - **The entities of a block before R2004** (`Assembly/EntityChain.swift`,
    `Assembly/EntityChain+Store.swift`): `AC1012` to `AC1015` blocks name their first and last
    entity and each entity names its neighbours, so `EntityChain.entities` walks the links
    forward from the first, and back from the last if that does not reach it. It reads each
    entity only as far as the links (`readEntityCommonThroughLinks`), so a damaged field after
    them does not break the walk. An entity that cannot be read stays in the list, and is
    counted. If the two walks do not meet (two or more breaks), the objects of the file that are
    entities of the block (owner by entity mode: 0 the owner handle, 1 the paper space, 2 the
    model space) and were not found are put between them, in handle order; an unreadable entity
    between two other breaks names no owner that can be read, so it is not found. The logic is a
    pure function over closures, tested in `EntityChainTests` with made-up chains, and in
    `EntityChainRecoveryTests` on `sample_AC1015` (needs `DWG_CORPUS`). The entity type names the
    scan and the emitter share are in `Internal/ObjectType+Names.swift`.
- **Header of the DXF text** (`Assembly/HeaderLayout.swift`, `Assembly/DXFEmitter+Header.swift`,
  `Internal/TemplateSection.swift`, `Internal/ObjectStore+Names.swift`): `writeHeader()` writes every
  variable `HeaderReader` decodes that AutoCAD's own DXF has, with its group codes and in its order.
  `HeaderLayout.entries` is that order, read off AutoCAD's DXF of the corpus drawings; a variable
  is written when the release stores it. A variable DXF gives as a name (`$CLAYER`, `$DIMSTYLE`,
  `$CMLSTYLE`, `$DIMBLK`, the UCS names) is resolved from its handle through the tables in
  `Document`, the multiline style dictionary, and the UCS table entry. `$MEASUREMENT` is read from
  the `AcDb:Template` section, where the DWG keeps it, and `$DWGCODEPAGE` from the file header. The
  variables decoded and not written, and the ones AutoCAD's DXF has that the DWG header does not,
  are listed with their reasons in the README and in `HeaderTextTests`, which compares the text
  with AutoCAD's DXF of 17 drawings by name, group codes, order and value, and fails if a decoded
  variable is neither written nor listed. The text has 196 variables for the sample drawing as
  R2000, 207 as R2004, 246 as R2007, 247 as R2010 and 248 as R2013 or R2018 (`HeaderTextTests`
  pins them); 0.2.0 wrote at most eight, so from 0.3.0 `DWG.read` also sets SwiftDXF's
  `headerVariables`, `codePage`, `measurement`, `currentDimensionStyleName`, `dimensionScale`,
  `linearUnitFormat` and `linearUnitPrecision` (SwiftDXF 0.6.0 or later), and the angle units of
  `dimensionDefaults` (SwiftDXF 0.7.0 or later), which were empty; the file's code page is named,
  so SwiftDXF reads `%%nnn` through it. `HeaderDrawingTests` checks those properties of what
  `DWG.read` returns for the committed drawing, against AutoCAD's DXF of it.
- **Colour and extended data** (`Internal/ColorIndex.swift`, `Internal/ExtendedData.swift`): the
  AutoCAD palette, used for the nearest index of a layer's true colour, and the decoder for the
  extended data an entity carries, which holds a dimension's style overrides. They are written
  with the entity's other extended data, as AutoCAD's DXF has them (the `ACAD` application, the
  name `DSTYLE`, then between braces a `1070` with a variable's group code and its value), so an
  override of the rounding is a `1070` of 45 and a `1040`. `EmittedValuesTests` compares them
  with AutoCAD's DXF on R2000 to R2018, and the line type scale of every entity (group 48, which
  `writeCommon` leaves out when it is 1) with AutoCAD's.
