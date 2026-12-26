# Restoration fixtures

These are eight **128 × 128** crops of the sample images distributed with
[scikit-image 0.24.0](https://github.com/scikit-image/scikit-image/tree/v0.24.0/skimage/data).
The original PNGs matched the upstream
[SHA-256 registry](https://github.com/scikit-image/scikit-image/blob/v0.24.0/skimage/data/_registry.py).
The authorship and public-domain statements below come from the
[upstream data descriptions](https://github.com/scikit-image/scikit-image/blob/v0.24.0/skimage/data/_fetchers.py).
[CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/) is a public-domain dedication.

| Split | Original PNG | Top left (x, y) | Source and terms |
| --- | --- | --- | --- |
| Train | [camera](https://raw.githubusercontent.com/scikit-image/scikit-image/v0.24.0/skimage/data/camera.png) | 200, 100 | Lav Varshney, CC0 |
| Train | [coffee](https://raw.githubusercontent.com/scikit-image/scikit-image/v0.24.0/skimage/data/coffee.png) | 288, 160 | Rachel Michetti, courtesy of Pikolo Espresso Bar, CC0 |
| Train | [brick](https://raw.githubusercontent.com/scikit-image/scikit-image/v0.24.0/skimage/data/brick.png) | 192, 192 | CC0Textures, Bricks25, CC0 |
| Train | [grass](https://raw.githubusercontent.com/scikit-image/scikit-image/v0.24.0/skimage/data/grass.png) | 64, 288 | linolafett, Grass 01, CC0 |
| Evaluate | [astronaut](https://raw.githubusercontent.com/scikit-image/scikit-image/v0.24.0/skimage/data/astronaut.png) | 158, 54 | NASA Great Images, Eileen Collins, public domain |
| Evaluate | [chelsea](https://raw.githubusercontent.com/scikit-image/scikit-image/v0.24.0/skimage/data/chelsea.png) | 104, 58 | Stefan van der Walt, CC0 |
| Evaluate | [gravel](https://raw.githubusercontent.com/scikit-image/scikit-image/v0.24.0/skimage/data/gravel.png) | 190, 158 | CC0Textures, Gravel04, CC0 |
| Evaluate | [text](https://raw.githubusercontent.com/scikit-image/scikit-image/v0.24.0/skimage/data/text.png) | 160, 24 | Wikipedia [Corner.png](https://en.wikipedia.org/wiki/File:Corner.png), public domain |

Coordinates are zero-based. The native Flexscript PNG decoder expanded gray
samples to equal RGB values. Each rectangle was copied at its original
resolution and encoded as opaque RGBA8 PNG with the native encoder. No
resizing, filtering or generated noise is baked into the crops. Training
and evaluation run offline from these files.

See the [restoration guide](../../../libs/image/restore.md) for reproduction
commands and the separately generated procedural inputs.
