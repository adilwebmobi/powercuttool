# Production Tools

Two features specific to this fork, in SketchUp's menu **Extensions > OpenCutList** (English only).
Their code is in `src/ladb_opencutlist/ruby/production`; the only upstream file changed is `ruby/plugin.rb`.

> OpenCutList's built-in updater installs the upstream version, which does not have these tools.
> Reinstall `dist/ladb_opencutlist.rbz` from this repository afterwards.

## Production Check

Checks the selection, or the whole model, before nesting. Click a row to select the parts; **Export CSV** opens in Excel.

| Status | Problem |
|---|---|
| Error | No material or material type; thickness or section not in the material's standard list; part larger than every sheet (grain direction respected); longer than the stock; duplicate parts at the same place |
| Warning | No edge banding; no sheet size on the material; grain ignored; small part; axes not aligned; not a closed solid; same name for different sizes |

Sheet trimming and saw kerf are not deducted. Collisions, drilling and hardware positions are not checked.

## Place Handles / Remove Handles

Places a handle on every front drawn with the **Smart Build Front Panel** tool, in the selection or in the whole model.
Any other door or drawer front must be selected itself.

- **Side: Automatic** is opposite the hinges when they are inside the door, otherwise right.
- **Gaps** are clear distances from the edges of the front to the handle, not to its screw holes.
- **Outer face: Reversed** if handles land on the inner face.
- Running it again replaces the handles. All is one undo step.
- Handles get the `Handles` hardware material, so the cutlist counts them.
- In a component used several times, every copy gets the handle.
- Your own handle component must be drawn with X (red) along the handle and Z (blue) away from the front.

The built-in D-pulls are generic: 10 mm section, 32 mm projection. No holes are drilled in the fronts.
