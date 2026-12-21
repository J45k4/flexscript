"""Pack a section of the Flexscript simulation into a standalone HTML viewer."""
from pathlib import Path
import json
import numpy as np

root = Path("build/native-film")
nodes = np.fromfile(root / "hull.bin", dtype="<i8")[1728:].reshape(391, 1728, 5)
edges = np.fromfile(root / "edges.bin", dtype="<i8").reshape(14640, 3)
section = np.flatnonzero(abs(nodes[0, :, 2]) < 200000)
indices = np.full(1728, -1)
indices[section] = np.arange(len(section))
pairs = indices[edges[:, :2]]
pick = (pairs >= 0).all(axis=1)
times = edges[:, 2]
data = dict(
    outer=int((section < 864).sum()),
    edges=np.column_stack((pairs[pick], times[pick])).tolist(),
    failures=[int(((times >= 0) & (times <= t)).sum()) for t in range(0, 3901, 10)],
    frames=(nodes[:, section, :2] // 1000).reshape(391, -1).tolist(),
)
template = Path(__file__).with_suffix(".html").read_text()
out = Path("build/droplet/structure/section.html")
out.parent.mkdir(parents=True, exist_ok=True)
out.write_text(template.replace("/*DATA*/", json.dumps(data, separators=(",", ":"))))
