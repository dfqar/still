# Generic external light control

The ambient foundation accepts visual state. Sound analysis, feature extraction,
frequency organization, beat detection and the mapping from those results to
light belong to adapters. There are no named audio channels in this API.

Frost accepts one atomic snapshot for its three existing light sources:

| Value | Meaning / accepted range |
| --- | --- |
| `color` | Three sRGB components, clamped to 0…1 |
| `gain` | Per-light intensity multiplier, 0…4; neutral 1 |
| `offset` | XY displacement from the manual position, −2…2; neutral 0 |
| `scale` | Width/height multipliers, 0.05…4; neutral 1 |
| `rotationDegrees` | Rotation offset from the manual angle, −360…360 |
| `brightness` | Global brightness multiplier, 0…4; neutral 1 |

Offsets use normalized viewport coordinates. These overrides never change the
manual rig, selected preset or saved user state. Manual brightness zero still
produces black. Releasing the input restores the current manual palette and
neutral multipliers. Legacy palette/energy input remains supported; the most
recent input style takes control, so the two styles do not accumulate.

## Smoothing in code

`AmbientSmoothing` in Rust and `configureAmbientSmoothing` in Swift expose four
response times, in seconds:

| Setting | Controls | App default |
| --- | --- | ---: |
| `colorSeconds` | Palette transitions | 0.85 |
| `attackSeconds` | Increasing light gains / global brightness / legacy energy | 0.85 |
| `releaseSeconds` | Decreasing light gains / global brightness / legacy energy | 0.85 |
| `transformSeconds` | Position, scale and rotation | 0.85 |

Zero disables smoothing for that property; finite values from 0 to 60 seconds
are accepted. Values are exponential time constants, independent of display
cadence. Settings reject invalid input atomically, retain the current visual
state when changed and apply on subsequent frames. These settings are transient
and do not enter presets or saved state. They are deliberately absent from the
UI. Manual scene slider smoothing remains unchanged.

For example, an adapter can retain a calm palette but make changes in light
intensity respond quickly:

```swift
engine.configureAmbientSmoothing(
    colorSeconds: 0.85,
    attackSeconds: 0.008,
    releaseSeconds: 0.18,
    transformSeconds: 0.05
)

engine.updateAmbient(lights: [
    AmbientLightInput(color: (0.15, 0.55, 1.0), gain: 1.4),
    AmbientLightInput(color: (1.0, 0.25, 0.1), gain: 0.7,
                      offset: (0.08, 0), scale: (1.2, 0.9)),
    AmbientLightInput(color: (0.6, 0.2, 1.0), gain: 1.1,
                      rotationDegrees: 12)
], brightness: 0.9)

// On detach, return to the normal app response and manual rig.
engine.configureAmbientSmoothing()
engine.updateAmbient(lights: nil)
```

The numbers in a snapshot have no prescribed sound meaning. The adapter may
derive them from a detected event, an analyzed envelope, a timeline, or a
different data source. It can set smoothing to zero if it already shapes those
values itself.

## Delivery and compatibility

Swift keeps one latest snapshot and one latest smoothing configuration under
the frame lock. It consumes settings before the snapshot at a render boundary.
Producer traffic cannot build an unbounded render queue. This is a **state
stream**, not a raw-audio or event queue: intermediate snapshots may be replaced.
Adapters own timing/synchronization and must turn short events into visual
envelopes held across render frames. Pausing rendering does not queue an event
history; only the latest state survives.

For direct Rust use, the types are `AmbientControlFrame`, `AmbientLightControl`
and `AmbientSmoothing`, with `Scene::set_ambient_controls` and
`Scene::set_ambient_smoothing`. The engine forwards these to active/outgoing
scenes and reapplies them when scenes are created. Only Frost consumes them.

The additive C ABI v2 entry points are:

```c
still_engine_ambient_controls_update(engine, &frame);
still_engine_ambient_smoothing_set(engine, &settings);
```

`StillAmbientControlFrame` and `StillAmbientSmoothing` include version/size
headers. Null control input releases overrides; null smoothing resets defaults.
Non-finite input and wrong headers reject the entire update. Finite visual
values are clamped to the ranges above. The older `StillAmbientFrame` layout,
`still_engine_ambient_update`, manual descriptors and state schema v3 remain
compatible. C callers retain the engine's existing serial ownership contract.

## Transient scene modulation

`SceneModulation` is a separate overlay for Drift, Frost, and Liquid Glass. The scene catalog
JSON reports `supportsModulation` for each scene. A host supplies a finite,
nonnegative `time_seconds` on its own timeline and three finite controls,
`motion`, `turbulence`, and `light`, clamped to 0…1. Drift uses them for temporary
changes to speed, flow, and light. Frost uses them for changes to the three
light gains, capped at 18%, 14%, and 22%, plus a bounded brightness boost.
The Frost light positions drift independently on display time and
stay fixed at Motion = 0. The overlay is independent of the palette and is
excluded from presets and saved state.

Send `StillModulationFrame` with ABI version 2, its current size, and zero in
the reserved field to `still_engine_modulation_update`. Pass null to clear the
input. Frost uses `releaseSeconds` to fade out the last rendered boost during
continuous animation. The Swift controller keeps only the latest overlay and
checks its caller-supplied expiration before rendering. Direct ABI callers own
the lifetime of their overlay and must clear it when it expires. The metrics
JSON exposes the accepted input as `modulation` and the input used by the latest
presentation of a supported scene as `last_presented_modulation`.

Use `still_engine_frame_tick_animated` for continuous rendering and
`still_engine_frame_tick` for a single paint. Frost starts with the current
palette on its first frame. The first animated frame after resume preserves the
previously rendered palette, then interpolates toward the latest input on
subsequent ticks. A resumed single paint applies the latest palette immediately.
Both functions use ABI v2 and the same bounded display clock.
Scene crossfades advance with display time. Drive a scene switch with continuous
ticks to complete its transition.

## Liquid Glass in Auvra

Select scene ID `liquid` and send `StillModulationFrame` snapshots through
`still_engine_modulation_update`. Auvra chooses the audio features and shapes
their attack and release. A null snapshot clears the response at the next paint.

| Channel | Visible response |
| --- | --- |
| `motion` | Widens the trajectories of moving lights and drops |
| `turbulence` | Swells and bends the drops and excites outward-moving waves |
| `light` | Increases the intensity of the light sources |

Every object has a saved response depth from 0 to 1, exposed as
`liquid.drop1.response` through `liquid.drop8.response` and
`liquid.light1.response` through `liquid.light8.response`. At zero, that object
follows its manual animation. Travel sets its positional excursion. Animation
speed multiplies the scene tempo, and setting either to zero holds the phase.

Liquid Glass uses a fixed overhead orthographic view. Positions use viewport
fractions measured from the top left. Sizes use fractions
of the shorter viewport dimension. Counts activate the first 1…8 drop slots
and 0…8 light slots. Hidden slots retain their settings. The parameter catalog
includes the complete rig, and a user preset saves it with the response depths.

In **Drops → Spray**, each drop can release a fan of droplets lit by
the scene's active lamps. Violet Resonance shows the effect. Each slot
has its own controls, with `N` ranging from 1 to 8.

| Parameter | Range | Effect |
| --- | --- | --- |
| `liquid.dropN.spray` | 0…1 | Amount of spray, up to 32 droplets per burst. Defaults to zero in older presets |
| `liquid.dropN.direction` | −180…180 | Launch angle in degrees clockwise from the right |
| `liquid.dropN.fan` | 0…360 | Angular spread in degrees around the launch angle |
| `liquid.dropN.range` | 0.02…1.5 | Flight distance scale in short-side units |
| `liquid.dropN.bead` | 0.002…0.04 | Droplet radius scale in short-side units |
| `liquid.dropN.delay` | −180…180 | Phase in degrees relative to the short wave packet. Positive values delay the burst |

Animation speed and Tempo govern flight time. Turbulence increases the
amount and reach according to the drop's Audio response. The light channel
changes the highlights through the lamps' own response settings.

In the Still editor, **Drops → Edge waves** controls the crests travelling
along the film from each drop. Replace `N` with the slot number from 1 to 8.

| Parameter | Range | Effect |
| --- | --- | --- |
| `liquid.dropN.wake` | 0…1 | Strength of the waves radiating from this contact line |
| `liquid.dropN.spacing` | 0.055…0.38 | Distance between crests in short-side units |
| `liquid.dropN.propagation` | −3…3 | Speed relative to the drop animation. Negative values reverse the wave, zero holds its phase |
| `liquid.dropN.pulse` | 0…1 | Groups edge waves into stronger bursts with quiet intervals between them |
| `liquid.dropN.group` | 0…2 | Pulse speed relative to the original envelope. At 0, crests pass through a stationary envelope |
| `liquid.dropN.phase` | −180…180 | Phase offset of the envelope in degrees. Positive values advance the pulse along the outward path |
| `liquid.dropN.immersion` | 0…1 | Submerges the drop. At 1 it launches waves across the continuous film with no raised edge |
| `liquid.dropN.reach` | 0.1…2 | Decay distance of submerged waves in short-side units. At this distance the amplitude falls to about 37% |
| `liquid.dropN.diagonal` | 0.6…1.65 | Stretches one diagonal and compresses the other, preserving the area of the base shape |
| `liquid.grain` | 0…1 | Amount of illuminated plate texture seen through the moving film |
| `liquid.mirror` | 0…1 | Strength of the reflection through the drop from the plate below |
| `liquid.dispersion` | 0…1 | Color separation of the reflection through the film. Requires Plate reflection above zero |
| `liquid.lightN.height` | 0.2…2 | Relative distance to the lamp plane. Higher lamps produce larger shifts in the reflection for a given surface slope |
| `liquid.lightN.sections` | 1…16 | Rounded number of sections along the strip. Each section shares the lamp color and motion |
| `liquid.lightN.gap` | 0…0.9 | Fraction of each section masked between panels. A zero gap joins the panels |
| `liquid.lightN.flag` | 0…1 | Shields the plate from stray light and keeps the reflected beam distinct |

Each drop integrates the wave and pulse phases separately. Changing Pulse
speed preserves the current position of the envelope. Wave speed still
stops or reverses both together. For a clear example in Silver Current,
set Wave pulses to 1 and Pulse speed to 0 on a submerged drop. Adjust
Pulse phase to place the strongest ripples where they catch the light.
Older presets use Pulse speed 1 and Pulse phase 0.

Changing wave speed leaves the shape and trajectory
of the drop intact. To hold the outline while the waves move, set Shape motion
and Travel to zero, leave Animation speed and Tempo above zero, and adjust
Wave speed. Turbulence increases the wave strength according to that drop's
Audio response. Earlier user presets use 1 for diagonal stretch and lamp
height. Wave strength, wave pulses, spill control, plate reflection and
plate texture default to zero when absent. Plate dispersion defaults to zero.
Higher values trace red, green and blue separately through the liquid on the
way to the plate and back. Flat areas keep the colors aligned. Existing drops start above the
film with immersion 0 and reach 0.7. Existing lamps start with one section.
Under **Lights → Light shaping**, raise Lamp sections to at least 2 to see
the Section gap (initially 0.23). Lower Diffusion to sharpen the panels.
In Silver Current, four submerged drops drive the same film. Adjust Film
relief to change its depth and Wave reach to extend each travelling front.

The transient wave envelope propagates across the film at 0.42 short-side units
per second. The renderer retains about one second of envelope history. Wave
packets blends continuous ripples with short bursts followed by a broader swell.
Diffuser opening controls the central aperture of a diffuse source.
Split beam (`liquid.light1.split` through `liquid.light8.split`) opens a gap
along each strip light. At zero the beam is continuous. Both its reflection
and its footprint on the plate follow the gap. Pinhole
highlights (`liquid.light1.pinholes` through `liquid.light8.pinholes`) blend
a continuous reflection into a cluster of small glints that follow the lamp.

Under **Lights → Lamp & movement**, Oval aperture (`liquid.lightN.oval`,
0…1) rounds the ends of the strip and evens out its illumination. The same
shape appears in the reflection, the refracted image and the light on the plate.
Crosswise travel (`liquid.lightN.sweep`, −0.25…0.25) moves the source along
its short axis in addition to the slower Travel path. The magnitude sets the
excursion in short-side units. Negating the value mirrors the motion.
The motion channel increases both excursions according to Audio response.
Both new controls default to zero in older presets.

## Historical verification from October 2026

The build/test gate includes 53 tests, real Metal preset/quality/resize checks,
native Release compilation and strict signature/artifact checks. Added tests
cover fast attack with slow release, disabled smoothing, 60/120 Hz response
equivalence, input bounds, atomic rejection and exclusion from saved state.
Development-only Metal fixtures exercise zero external brightness and release
back to the untouched manual rig. A separate generic-control render matches an
equivalent manual rig byte for byte, including color, gain, offset, scale,
rotation and global brightness. All four default preset images also match
the preceding Frost output byte for byte at that revision. Local evidence was written to
`build/ambient-controls-2026-10-22/`; older runtime measurements remain tied to
their original binaries in [ambient-foundation.md](ambient-foundation.md).

The local package is Still 2.2, build 5, with a matching arm64 dSYM and verified
ad-hoc signature. Package identity is recorded in `artifact-audit.json`; the
build log, final Clippy log, source manifest and fixture comparisons are stored
in the same evidence folder. The earlier lifecycle limitations remain open;
this code-only API extension does not claim a new full native lifecycle or soak.
