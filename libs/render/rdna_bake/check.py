"""Validate the flight path, atlas packing and ray-query results before publishing."""
from pathlib import Path
import numpy as np

root = Path("build/rdna_bake")
positions = np.fromfile(root / "positions", dtype=np.int64).reshape(2000, 3)
route = []
for deck in range(10):
    for row in (range(10) if deck % 2 == 0 else reversed(range(10))):
        for col in (range(20) if len(route) % 40 == 0 else reversed(range(20))):
            route.append((15 * col, -11 * row, -15 * deck))
np.testing.assert_array_equal(positions, route)

atlas = np.fromfile(root / "light.rgba", dtype=np.uint8).reshape(32, 64, 64, 64, 4)
tiles = atlas.transpose(0, 2, 1, 3, 4).reshape(2048, 64, 64, 4)
assert not tiles[2000:].any()
sun, ao, bounce, planet = tiles[:2000].transpose(3, 0, 1, 2)
for channel, values in zip("RGBA", (sun, ao, bounce, planet)):
    print(f"{channel} byte range {values.min()}..{values.max()}, mean {values.mean():.3f}")
    assert values.max() > values.min()
assert np.all(bounce.max(axis=(1, 2)) > 0)
assert np.all(ao.mean(axis=(1, 2)) > 128)
assert np.any(sun == 0) and np.any((sun > 0) & (sun < 255))
assert planet.max() == 255 and sun.max() == 255

# Independently bound visibility with spheres enclosing the mesh and the sun
# cone. Check only unambiguous rays, including samples across tile boundaries.
direction = np.array([.73, .54, -.43])
direction /= np.linalg.norm(direction)
clear = shadowed = 0
for ship in range(0, 2000, 7):
    for x, y in [(0, 0), (63, 63), (32, 32), (11, 42), (44, 19), (49, 31)]:
        a, b = (np.array([x, y]) - 31.5) * np.array([2, 1]) * np.pi / 64
        n = np.array([np.cos(a)*np.cos(b), np.sin(a)*np.cos(b), np.sin(b)])
        delta = positions - positions[ship] - 1.241*n
        delta = delta[delta @ direction > 0]
        delta = delta[np.linalg.norm(delta, axis=1) > 2]
        miss = np.linalg.norm(np.cross(delta, direction), axis=1)
        spread = .0121*np.linalg.norm(delta, axis=1)
        if np.all(miss - spread > 1.241):
            assert sun[ship, y, x] == 255
            clear += 1
        # A center ray inside the mesh by at least 40% of the cone
        # radius guarantees a substantial fraction of blocked samples.
        if np.any(miss + .4*spread < 1.235):
            assert sun[ship, y, x] < 240
            shadowed += 1
print(f"Verified {clear} clear solar cones and {shadowed} shadowed cones")
assert clear > 0 and shadowed > 0
