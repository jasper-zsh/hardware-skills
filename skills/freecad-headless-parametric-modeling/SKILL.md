---
name: freecad-headless-parametric-modeling
description: Use when creating, modifying, or exporting parametric 3D-printable
  CAD models via headless FreeCAD (freecadcmd), including PartDesign/Spreadsheet
  builds, geometry and STL mesh auditing, overhang checks, and visual preview
  verification.
metadata:
  todEvolution:
    managed: true
    skillId: 2bfc6950-b741-4b7d-8acf-5c060c281206
---

# Headless FreeCAD Parametric 3D-Printable Modeling

Use this procedure when building, updating, auditing, and exporting parametric 3D-printable models with headless FreeCAD (`freecadcmd`).

## 1. Headless `freecadcmd` Execution

- Run scripts with macOS FreeCAD CLI: `/Applications/FreeCAD.app/Contents/Resources/bin/freecadcmd <script.py>`.
- In `freecadcmd`, `__file__` is not defined and `__name__` equals the script module stem (not `"__main__"`):
  - Resolve script-relative directories with a fallback when `"__file__" not in globals()`.
  - Guard execution with `if __name__ in ("__main__", "<script_stem>"):` so the script does not exit silently without running.
- `freecadcmd` exits with status `0` even when a script raises an unhandled Python exception (`Exception while processing file: ...` on stderr), so shell `&&` chains can silently continue against stale outputs during rebuilds. Delete a sentinel output written only on full success (e.g., `rm -f out/verification_report.json`) before invoking `freecadcmd`, and gate downstream steps with `test -f out/verification_report.json`.

## 2. Parametric `Spreadsheet` & `PartDesign` Authoring

- Drive key dimensions and derived geometry from a `Spreadsheet::Sheet` (e.g., `Params`) with aliases on value cells, bound to sketches and features via `Params.<Alias>` expressions.
- When reading or modifying parameters in Python, resolve cells via `sheet.getCellFromAlias(alias)` rather than hardcoded coordinates (e.g., `"B14"`).
- **Sketcher constraint hygiene** (every sketch must end `FullyConstrained == True` and `State == ['Up-to-date']`):
  - For a line tangent to a circle where a radial line through the circle center already meets the tangency point, constrain `PointOnObject` (endpoint on circle) + `Perpendicular` (tangent line to radial line) instead of stacking `Tangent` + `PointOnObject` + radial constraints.
  - Do not add `Vertical` or `Horizontal` to a segment whose endpoints already carry a `Symmetric` constraint across the perpendicular axis.
- **FreeCAD 1.1+ feature chaining**:
  - Use `SideType = "Symmetric"` instead of deprecated `Midplane = True` on `PartDesign::Pocket` / `Pad`.
  - After `PartDesign::PolarPattern` (or other transformation features), explicitly set `body.Tip = pattern`, set `next_feature.BaseFeature = pattern` on the subsequent feature, and then update `body.Tip = next_feature`. Omitting this can silently attach downstream features to the pre-pattern feature and drop patterned instances while keeping a valid single solid.
- **Wall-proportional embeds & untwisted loft junctions**: Drive embedded feature boundaries (rib roots, lug inner arcs, loft entry sections) as fractions of the wall-thickness parameter (e.g., `0.35–0.75 * wall` / mid-wall) rather than fixed millimeter offsets so thinning walls never pierces the inner cavity. When a `Ruled` additive loft enters a curved wall with a compressed radial depth, scale its width flare (`base_width - crest_width`) proportionally to radial depth to match the adjacent full-height section's flank slope; keeping the entry flanks near-coplanar with the main section avoids warped ruled surfaces and degenerate sliver triangles that cause STL self-intersections.
- **Printability**: Export printable parts oriented directly on the `Z = 0` print bed; avoid self-designed sacrificial membranes or breakaway webs, and keep non-bed overhangs `<= 45°` where feasible.

## 3. Automated Geometry & Parametric Verification

- Check every `Sketcher::SketchObject`: `solve() == 0`, `FullyConstrained == True`, and `State == ['Up-to-date']`.
- Check `body.Shape`: `isValid()`, `isClosed()`, and `len(body.Shape.Solids) == 1`.
- **Measure true dimensions by slicing, not `BoundBox`**: OCCT `shape.BoundBox` on curved/revolved surfaces can return a loose NURBS control-point box. Slice with `shape.slice(App.Vector(0, 0, 1), z)` and discretize edges (`e.discretize(...)`) to verify critical outer/inner envelopes and section areas.
- **Probe functional features with `shape.isInside(pt, 0.01, True)`**:
  - Derive probe coordinates from `Params` aliases rather than hardcoded Z/radial constants so checks stay valid when wall or flange dimensions change.
  - Verify every expected instance of any `PolarPattern`/pattern exists in the final `body.Shape`.
  - Verify bores, through-holes, and mating clearances have zero unintended solid intrusions.
- **Parametric rebuild test**: Temporarily change representative `Params` aliases via `getCellFromAlias`, call `doc.recompute()`, verify solid validity and sliced target dimensions (computing expected targets from `Params`), then restore original expressions and recompute before saving.

## 4. Export, Readback & Mesh/Overhang Audit

- Save native `.FCStd` and remove any `.FCBak` backup files left in the deliverable folder.
- Export `.step`, read it back with `Part.read(step_path)`, and verify `isValid()`, `len(Solids) == 1`, and minimal volume difference (`< 1.0 mm³`).
- Tessellate and export `.stl` via `MeshPart.meshFromShape(Shape=shape, LinearDeflection=0.05, AngularDeflection=math.radians(3.0), Relative=False)`.
- Read back `.stl` with `Mesh.Mesh(stl_path)` and verify:
  - `isSolid() == True` (watertight)
  - `hasNonManifolds() == False`
  - `hasSelfIntersections() == False` (if true, locate intersecting facets via `getSelfIntersections()` and fix grazing intersections)
  - `countNonUniformOrientedFacets() == 0`
- Audit overhangs on all downward-facing STL facets (`Normal[2] < -1e-4`) above the bed (`max(z) > 0.15 mm`): compute angle from vertical `degrees(asin(-nz))`, recording the maximum overhang angle and count of facets exceeding `45°`.

## 5. Visual Preview Verification & Delivery Boundaries

- Render multi-view shaded previews from the exported `.stl` (use orientation, `Z = 0` print orientation, side elevation, detail view) plus an axial half-section and/or key 2D cross-section, and inspect the rendered images before finalizing. Visual inspection catches dropped pattern features or misoriented cuts that numeric validity checks alone can miss.
- Document key verified dimensions, print orientation, overhang audit, and explicitly note validation limits: valid CAD geometry, parametric rebuilds, and watertight meshes do not replace physical test-fitting, material/chemical compatibility, or real-world strength/flow tests.
