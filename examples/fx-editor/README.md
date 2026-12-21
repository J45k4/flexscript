# Particle studio

Build from the repository root with a current native Linux x86-64 compiler.
The default GUI backend needs SDL2, SDL2_ttf, Fontconfig and a sans-serif font.

```sh
build/flexscript-head examples/fx-editor/main.flex -o build/fx-editor
build/fx-editor fountain.fxpa
```

Omit the path to use `effect.fxpa` in the current directory. An existing asset
loads on startup. The window title shows the file that **Save** (S) overwrites.
**Load** (L) reverts to disk. **Fire** and **Explosion** replace the entire
in-memory effect. Save any edits you want to keep before loading, choosing a
preset or closing with Escape. There is no undo or automatic save.

- Drag the view to orbit and scroll to zoom. The preview projects the shared
  simulation onto the canvas with translucent square particles. It shows up to
  4,096 live particles and omits GPU materials, depth sorting and post-processing.
- Use **+ Add** to layer emitters and the arrows to select one. Use **Emission** for spawning and timing, or **Lifetime** for size,
  opacity, drag and wobble. Select **Birth**, **Mid** or **End** and then a
  swatch to edit the gradient. A flat gradient follows changes to Birth. Zero duration means continuous emission.
- Drag the timeline to pause and seek. The colored bar shows the selected
  emission interval. Space toggles playback, R rewinds and **Restart** rewinds
  and plays. The loop lasts at least five seconds and extends to include each
  emitter's delay, finite duration and lifetime.

Run `examples/fx-editor/test.sh` from the repository root. Set `FLEX_COMPILER`
to override `build/flexscript-head`. The test uses SDL's dummy video driver, checks rendered
particle pixels, drives the editor controls, previews both presets and verifies
a two-emitter save/load round trip in a temporary directory.
