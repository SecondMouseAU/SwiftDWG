# Test fixtures

Only drawings with a licence that allows committing them are here. Larger ones are read from a
local checkout of ACadSharp's `samples/` folder when the environment variable `DWG_CORPUS` points
at it, and the tests that need them skip when it does not.

| File | Version | From | Licence |
|---|---|---|---|
| `empty.dwg` | AC1032 | ACadSharp `samples/sample_base/empty.dwg`, at commit `5b01af2`, unmodified | MIT (ACadSharp, see `NOTICE.md`) |
| `BLOCKPOINTPARAMETER.dwg` and `.dxf` | AC1032 | ACadSharp `samples/dynamic-blocks/`, same commit, unmodified | MIT (ACadSharp, see `NOTICE.md`) |

ACadSharp's `samples/sample_base/save_samples.lsp` is the AutoCAD script that saved the `sample_*`
drawings and their DXF exports from one drawing, so the DXF beside each is AutoCAD's own export of
the same drawing. That is what the larger corpus is compared with.

`BLOCKPOINTPARAMETER.dxf` is AutoCAD's own export of the drawing, which `EntityOracleTests` compares the
decoded entities with (by handle, coordinates exactly). The four larger `sample_AC10xx.dwg` files and
their `_ascii.dxf` exports, from the same folder, get the same comparison when `DWG_CORPUS` points at
`samples/`: 154 entities each, with no difference.

`ClassEntityTests` also reads one drawing that is not in ACadSharp's samples, when a copy of it is
in the `DWG_CORPUS` folder: `FD-0123_ﾀ550形550-551.dwg`, an R14 railway vehicle drawing from the
maintainer's own collection. It is third-party and is not committed. It has no DXF export, so its
lightweight polylines and hatches are compared with what acadrust 0.6.8 reads from it.

`AttributeTests` compares the ATTRIB and ATTDEF records, and the SEQEND of each INSERT, of the same
files with the same DXF exports group for group, and the R14 sample with the R2000 export by handle.
Every sample holds four attributes on two inserts and five definitions in two blocks, and R2018 a
multi-line attribute and definition. No committed drawing has an attribute, so those tests need
`DWG_CORPUS`.

`TableOracleTests` compares the table records, control objects, dictionaries and layouts of the same
files with the same DXF exports, by handle. AutoCAD creates some objects when it saves (round-trip
dictionaries and the like) and numbers them differently in the DWG and the DXF, so a few objects
exist under a handle in only one of the two files. The test pins how many, and pairs the table
entries among them by name.

`ToleranceTests` and `WipeoutTests` compare the TOLERANCE and WIPEOUT records of `DWG.dxfText` with
the same DXF exports, group by group: the three tolerances and the one wipeout of each of the six
`sample_AC10xx.dwg` files from R2000 to R2018, and, for the R14 file, the ones in the R2000 DXF.
The committed fixtures hold neither type.

`EmittedValuesTests` compares, for the six `sample_AC10xx.dwg` files from R2000 to R2018 and the
same DXF exports: the line type scale of every entity (group 48, which one point of the drawing
has), group 45 of the six dimension styles (none has it, in either file), the style overrides of
the three dimensions that have them, group for group, and the tangents of the one spline that R2013
and R2018 keep as fit points, through the control points AutoCAD's DXF has for it. No sample has a
dimension style that rounds, and AutoCAD's DXF of the samples has no spline with fit points, so
group 45 with a value and groups 12 and 13 are checked on records made by hand.

`SplineFlagsTests` compares group 70 of the two splines of each of the same six samples with the
same DXF exports. The second spline was made from two fit points with uniform knots, and AutoCAD's
DXF has 1160 for it in every release. R2013 and R2018 keep it as fit points with its
parameterisation, and the text has 1160; R2000 to R2010 keep it as control points and knots with
nothing that says how it was made, and the text has 8, which the test pins as the one difference.
AutoCAD's DXF of the samples has no fit points, so it has no group 44 either. The suite's last test
needs a second folder, named by `DWG_SPLINE_PAIRS`: any drawings, each with AutoCAD's DXF of it
beside it under the same name (`x.dwg`, `x.dxf`), of which every spline that the DWG keeps as fit
points is compared with the DXF's record for group 70, the fit tolerance (group 44), the tangents
and the fit points. It was run on `example_2000` and `example_2018` of LibreDWG's test data (two
chord-length splines each, flags 1064, fit tolerances 1e-10 and 1.0), whose DXF files state
AutoCAD's own header and hold the control points AutoCAD works out. Those drawings are not
committed, and nothing of LibreDWG's source was read.

`AnonymousBlockNameTests` reads `BLOCKPOINTPARAMETER.dwg` with the BLOCK entity of each of its two
anonymous blocks (`*U3`, `*U4`) replaced, in memory, by one that states only `*U`, which is what
some R2000 files of other programs hold for every dimension block. The file on disk is not changed.
With `DWG_CORPUS` it does the same to every anonymous block of `sample_AC1015.dwg`, which has
dimensions. The drawings the fault was found in are third-party and are not committed.
