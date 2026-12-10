> [!WARNING]
> This project has been archived and is no longer maintained. Try [Mousecape TahoeSupport](https://github.com/AdamWawrzynkowskiGF/Mousecape-TahoeSupport/tree/TahoeSupport) instead! It already supports macOS Tahoe.

# CursorForge

CursorForge is a macOS 26 Tahoe cursor reverse-engineering toy. It imports a PNG and runs repeatable private-API experiments against the current cursor pipeline.

It is not a finished cursor changer. Tahoe still exposes the old Mousecape-style APIs, but several visible cursors now have extra system names and an asset-backed drawing path.

## Run

```sh
swift run CursorForge
```

To verify private symbols without opening the UI:

```sh
swift run CursorForge --check-private-symbols
```

To dump the SkyLight cursor asset table without opening the UI:

```sh
swift run CursorForge --dump-cursor-assets
```

## Current Scope

- Keep a reproducible UI for private cursor API experiments.
- Keep diagnostics easy to copy.
- Avoid overlay/fake-cursor workarounds.
- Avoid writing system directories, disabling SIP, or injecting WindowServer.
- Test the Tahoe Mousecape fork approach: register all known aliases for Arrow and I-Beam instead of only the legacy identifiers.

## Failed Paths

These paths are documented for history only. Their UI buttons and implementation code have been removed.

### CGS / Mousecape-style registry

APIs tested:

- `CGSRegisterCursorWithImages`
- `CGSSetRegisteredCursor`
- `CGSSetSystemDefinedCursor`
- `CGSSetSystemDefinedCursorWithSeed`
- `CGSRemoveRegisteredCursor`
- `CGSCreateRegisteredCursorImage`
- `CoreCursorUnregisterAll`
- `CoreCursorSet`
- `CoreCursorSetAndReturnSeed`

Observed:

- `com.apple.coregraphics.Arrow` cannot be removed: `CGSRemoveRegisteredCursor(...Arrow...)` returns `1000`.
- Registering Arrow returns success, but reading it back still returns the system cursor, usually `28x40` with hotspot `(5, 5)`.
- `com.apple.cursor.13` can be registered and read back as the imported `32x32` image, but `CoreCursorSet(13)` / `CoreCursorSetAndReturnSeed(13)` do not change the current cursor seed.

Conclusion: the registry can accept some data, but Tahoe's visible cursor drawing path does not consume it.

### Single-name Arrow registration

APIs tested:

- `CGSRegisterCursorWithImages`
- `CGSSetRegisteredCursor`
- `CGSSetSystemDefinedCursor`

Observed:

- Registering only `com.apple.coregraphics.Arrow` returns success.
- Readback still reports the Tahoe asset cursor: `28x40`, hotspot `(5, 5)`.
- Community Mousecape testing reports that Tahoe uses multiple Arrow names, including `Arrow`, `ArrowCtx`, and sometimes `ArrowS`.

Current experiment:

- `Selected` and `Arrow Only` now perform an alias sweep for `Arrow`, `ArrowCtx`, `ArrowS`, plus names discovered from `CGSCursorNameForSystemCursor`.
- `I-Beam` also sweeps `IBeam` and `IBeamXOR`.

### SLS registry

APIs tested:

- `SLSRegisterCursorWithImages`
- `SLSRegisterCursorWithImages2`
- `SLSSetRegisteredCursor`
- `SLSSetSystemDefinedCursor`
- `SLSSetSystemDefinedCursorWithSeed`
- `SLSRemoveRegisteredCursor`
- `SLSCreateRegisteredCursorImage`

Observed:

- `SLSRegisterCursorWithImages` behaves like the CGS wrapper.
- `SLSRegisterCursorWithImages2` adds color parameters, but still does not affect the visible cursor.
- Arrow remains protected and reads back as the system cursor.
- Secondary cursors can be registered but do not change the active drawing path.

Conclusion: SLS registry APIs are not a new usable route; they appear to expose the same compatibility layer.

### Raw current cursor data

APIs tested:

- `SLSSetCursorFromPremultipliedDataWithSeed`
- `SLSSetCursorFromData`
- `SLSGetGlobalCursorDataSize`
- `SLSGetRegisteredCursorDataSize` with an empty name
- `SLSHardwareCursorActive`

Observed:

- `SLSSetCursorFromPremultipliedDataWithSeed` returns `0`, but the returned seed is the fill value and `SLSCurrentCursorSeed` does not change.
- `SLSSetCursorFromData` returns `0`, but global cursor data size remains unchanged.
- Empty-name registered data maps to the current system cursor data, not the imported bitmap.
- `SLSHardwareCursorActive` remains `true`.

Conclusion: raw data wrappers do not replace the currently drawn hardware cursor from a normal client.

### Overlay fallback

Overlay mode was prototyped and then removed.

Reasons:

- It hides and redraws rather than modifying the system cursor.
- It loses macOS's official shake-to-locate behavior.
- It adds latency/flicker risk and has poor interactions with Spaces, full-screen apps, recording, and permissions.

Conclusion: not worth keeping for this toy's current goal.

## Next Direction

The two credible directions are:

- Alias sweep, matching the Tahoe Mousecape fork.
- Tahoe's SkyLight `CursorAsset` path.

The asset path lives under SkyLight's Resources directory:

- `SkyLight.framework/Versions/A/Resources/CursorAsset`
- `SkyLight.framework/Versions/A/Resources/CursorAsset_base`

The question is whether there is a user-space override or load hook for this asset pipeline. Directly modifying system resources is out of scope.

## CursorAsset Findings

Both `CursorAsset` and `CursorAsset_base` export a `cursors` table. The runtime layout currently looks like:

```c
struct CursorAssetEntry {
    uint64_t cursorID;
    CursorAssetDescriptor *descriptor;
};

struct CursorAssetDescriptor {
    double pointWidth;
    double pointHeight;
    double hotSpotX;
    double hotSpotY;
    uint64_t frameCount;
    float frameDuration;
    uint64_t representationCount;
    CursorAssetRepresentation *representations[];
};

struct CursorAssetRepresentation {
    uint64_t pixelWidth;
    uint64_t pixelHeight;
    double hotSpotX;
    double hotSpotY;
    uint8_t premultipliedBGRA[];
};
```

Important IDs observed on Tahoe:

- `0`: `17x23` Arrow, hotspot `(4, 4)`.
- `1`: `9x18` I-Beam, hotspot `(4, 9)`.
- `7`: animated wait cursor, `30` frames at about `0.01667s`.
- `100`: `28x40` Arrow, hotspot `(5, 5)`. This matches the Arrow readback we kept seeing after failed single-name registration.
- `101`: `23x22` I-Beam-like cursor, hotspot `(12, 11)`.

This supports the current theory: old registration calls may write a compatibility registry, while the visible Tahoe cursor can still resolve to asset-backed IDs.

## References

- Apple's public `NSCursor` API is app-scoped: https://developer.apple.com/documentation/appkit/nscursor
- Apple Support exposes pointer size/color settings and shake-to-locate, but not arbitrary system cursor artwork: https://support.apple.com/guide/mac-help/mchlp2920/mac
- Mousecape uses private CoreGraphics/CGS APIs and a helper process: https://github.com/alexzielenski/Mousecape
- Mousecape Tahoe issue with alias-sweep fork notes: https://github.com/alexzielenski/Mousecape/issues/261
- Tahoe support discussion and pre-release fork caution: https://github.com/alexzielenski/Mousecape/issues/272
- https://github.com/AdamWawrzynkowskiGF/Mousecape-TahoeSupport
