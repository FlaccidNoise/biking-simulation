# Courier Bike Proto

A bicycle courier prototype in Godot 4. Each pedal is bound to its own input, so
you alternate left and right to build speed rather than holding one accelerator.

![Godot](https://img.shields.io/badge/Godot-4.x-478cbf) ![GDScript](https://img.shields.io/badge/GDScript-blue)

## Requirements

**Godot 4** — download from <https://godotengine.org/download>. No other
dependencies, no build step.

## Run it

```bash
git clone https://github.com/FlaccidNoise/biking-simulation.git
cd biking-simulation
godot --path . 
```

Or open the folder from the Godot project manager and press F5. The entry scene
is `main.tscn`, set in `project.godot`.

If `godot` is not on your `PATH`:

```bash
# macOS
ln -s /Applications/Godot.app/Contents/MacOS/Godot /usr/local/bin/godot
```

## Controls

Pedalling is two separate inputs — alternate them to move.

| Action | Keyboard | Gamepad |
|---|---|---|
| `pedal_left` | Left arrow | Left trigger |
| `pedal_right` | Right arrow | Right trigger |
| `brake_rear` | Z | Left shoulder |
| `brake_front` | X | Right shoulder |
| `steer_left` / `steer_right` | A / D | Left stick |
| `jump` (hold to preload, release to pop) | Space | A / Cross |
| `restart` | R | Start |

Rebind in Godot under *Project → Project Settings → Input Map*.

## Layout

```
project.godot   engine config, entry scene, input map
main.tscn       entry scene
main.gd         scene setup and camera
bike.gd         bicycle physics and pedal handling
scripts/        supporting scripts
tools/          GLB inspection helpers
assets/         models and textures
```

## Status

Prototype. The traversal feel is the thing being tested: pedal-alternation
drivetrain, dual brakes with weight transfer, suspension travel with landing
compression and rebound, steerable rear-brake slides, track-stand foot dabs,
rider secondary motion, lean cornering, preload jump, ramps and rollers where
speed comes from terrain, crash telegraphs (rumble, red vignette, tire chirp),
and a speed-feel camera. There is no game loop, scoring, or objective yet.

## License

MIT — see [LICENSE](LICENSE).
