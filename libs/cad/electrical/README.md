# Electrical review in Flexscript

A design can be a Flexscript function. Build the schematic and the board as
in-memory JSON trees, check them, then write the files you need. The checks
run headlessly and have no dependency on a GUI, Node.js or KiCad.

## Try a complete board

[The four-layer adapter](../../../examples/pcb-review.flex) builds two headers,
a 3.3 V supply trace and a ground plane. From the Flexscript checkout with
`build/core` built, run the following.

```sh
export FLEXSCRIPT_LIB="$PWD/libs"
out=$(mktemp -d)
build/core --native-pipeline direct examples/pcb-review.flex -o "$out/adapter"
"$out/adapter" check
"$out/adapter" fault
```

`check` exits 0. The source declares a 300 mA load and a 1,200 mW system
budget. The computed load is 990 mW. `fault` deliberately exits 1. It raises
the supply to 5 V and reduces trace width from 0.40 to 0.18 mm. Look for
`overvoltage` and `system_power_budget` in `erc.issues`, then
`minimum_track_width`, `current_density` and `voltage_drop` in `issues`.
The material and current limits in this example are exercise inputs.
Choose values from the actual parts and fabrication process for a new design.

### Review an existing design

The same program accepts JSON PCB inputs, electrical netlists, JSON
documents with an `electrical` section and binary PCAD v1 documents. Use
`review` with the file path. For example, check the two-board sensor with
a required harness connection.

```sh
"$out/adapter" review libs/cad/tests/fixtures/sensor-continuity.pcad
```

This command writes one JSON report to standard output. It exits 0 for
a clean review, 1 for warnings or violations, and 2 for a top-level input
error. The file reader accepts inputs smaller than 32 MiB. The optional
[`cad/pcad-read.flex`](../pcad-read.flex) reader validates the binary
container and decodes the document tree. Cached meshes are ignored.

## Entry points

Import `cad/electrical/review.flex` for the combined checks. A smaller
program can use `erc.flex` or `check.flex` from the same directory.

| Call | What it checks |
| --- | --- |
| `electrical_erc(electrical)` or `pcad_erc(document)` | Logical pin assignments, net drivers, declared ratings, sheet wiring and bus membership |
| `pcb_check(source)` | Physical copper, routing and placement. If `source.electrical` exists, also runs ERC, binds net classes and compares pins with pads |
| `pcb_parity(source, electrical)` | Independently authored PCB and schematic assignments, references, values and footprints |
| `pcb_design_check(source, electrical)` | Checks the supplied board against a separate schematic, including its classes and load data |
| `pcad_electrical_check(document)` | Checks the whole electrical section, per-board placements, projected copper, board parity and any authored `required_traces` |
| `pcb_netlist(source)` | Extracts physical pad numbers, net names and footprint references |
| `pcb_copper_links(source)` | Finds a spanning forest of touching copper for continuity analysis, including accidental contacts |

The public checks leave the input trees intact. Inspect `error` first.
Malformed geometry and resource limits can prevent a check from completing.
For a completed board review, `status` is `checks_passed`, `warnings` or
`violations`. An open circuit also increments `connections_needed`. See
`unrouted[].pad_groups` for each connected group of pads. DRC findings
carry `kind`, `severity`, `a` and `b`. Measured width and clearance
violations provide `actual` and `limit` in micrometres. Clearance is
rounded down to the largest whole micrometre of free space. Overlaps
report a zero gap. Track and via IDs use zero-based input indices.

ERC and parity use `passed`, `warnings` or `errors` with `errorCount`,
`warningCount` and a list of issues keyed by `code`. Read the nested
`erc` and `parity` reports as well as the board's `issues`. ERC includes
`componentCount`, `pinCount`, `directionalPinCount`, `ratedPinCount` and
`powerNetCount`. A passive-only design can pass with zero directional pins
and no voltage data. Treat these counts as coverage information.

For assemblies, inspect `placement`, `boards[].parity`, `boards[].drc`,
any `boards[].error` and the optional `continuity`. A purchased module
without a layout reports `unavailable` and raises the overall status to at
least `warnings`. Projection derives pad nets from logical pins. To detect
drift in a separately maintained board, supply that board directly to
`pcb_design_check`.

## Schematic inputs

An electrical section contains `components` and `nets` arrays. Use stable
`id` values. Components also have unique `reference` strings and `pins`.
Each pin has an `id`, optional `number` and `name`, and a `role`. A net
has an `id`, a unique `name` and `endpoints` containing `component_id`
and `pin_id`. An exact pin ID wins. A unique pin number or name also
resolves. Duplicates, dangling endpoints, a pin on two nets and a wired
no-connect are errors. Empty nets, single-pin nets and unused pins issue
warnings. Mark intentional unused pins with `no_connect: true`.

- Pin roles are `input`, `output`, `power_in`, `power_out`, `passive`,
  `bidirectional`, `tri_state`, `open_collector`, `open_drain`,
  `open_emitter`, `unspecified` and `no_connect`.
- Push-pull and power output conflicts are errors. A floating signal
  input is an error. Undriven power inputs and missing pull resistors are
  warnings. Declare external sources with `externally_driven` or
  `externally_powered` and bias with `pull_up` or `pull_down` on the net.
  These declarations are explicit assumptions about the circuit.
- Override the symmetric pin matrix with `pin_conflicts` records such as
  `{"a":"output","b":"tri_state","severity":"error"}`. Supported severities
  are `error`, `warning` and `ignore`.
- Optional `sheets` contain `placements`, two-ended `connections`, `labels`
  and `notes`. A child names its `parent_id` and publishes `ports` with
  `name` and `net_id`. Parent `sheet_pins` name the child `sheet_id` and
  match each port by name and net. Local labels share a sheet scope.
  `scope: "global"` shares a label across sheets.
- Declare `buses` on the design or a sheet with `id`, ordered `net_ids`
  and optional `alias`. Each `bus_entries` record names its `bus_id`
  and `net_id`. An alias must keep the same ordered membership.
- Reusable components and modules go through the existing PCAD resolver.
  Bound component pins inherit missing roles and ratings from the pinned
  library revision. Library pad mappings follow each instance's pin IDs.
  Use `board_id` to enforce board ownership or `exclude_from_board` for
  schematic-only components. Harness-only components can be unplaced.

### Ratings and budgets

Use integer millivolts, milliamps and milliwatts. Declare `voltage_mv`
on the rail or its driver, `min_mv` and `max_mv` on constrained pins or
nets, and `current_ma` on loads. A net-level `current_ma` can include
extra load. It must cover the sum of pin loads. A partial set of
power-input loads triggers a warning unless the net declares a total.
Driver limits apply to the entire declared load. Declare `max_current_ma` or `max_power_mw`
on pins or nets. The system `power_budget_mw` uses the sum of declared
net operating points, rounded up per net. Count each load once when
modelling converters, supply and return paths.

The weakest declared `voh_mv` and `vol_mv` guarantees are compared with
receivers' `vih_mv` and `vil_mv`. Unknown values needed by a requested
check generate warnings. The checker cannot infer a missing datasheet,
unmodelled loads, enable timing or current sharing from wire geometry.
See [ERC tests](../tests/electrical-erc.flex) for fault cases.

## PCB inputs

Use `units: "mm"`, a `board` object, an array of net name strings in
`nets`, and placed `components`. Optional `tracks`, `vias`, `zones` and
`net_rules` are siblings of `board`. PCB records refer to names, while
schematic endpoints and linked PCAD routes refer to stable IDs.

- `board.size` is `[width,height]`. Board thickness defaults to 1.6 mm and
  `board.clearance` to 0.25 mm. Use an optional polygon `outline` and
  `holes` with `at` and `diameter`. The coordinate system is in millimetres
  with positive Y upwards. Dimensions are compiled to integer micrometres.
  `quantized_dimensions` records sub-micrometre rounding. Odd micrometre
  track widths retain their declared width and use a conservative radius.
- `board.layers` accepts even counts from 2 through 32 and defaults to 2.
  `copperLayerCount` is the PCAD spelling. In order, a four-layer board uses
  `F.Cu`, `In1.Cu`, `In2.Cu` and `B.Cu`. Optional `layer_depths` increase
  from zero through the board thickness. A `stackup` alternates copper
  and dielectric records with `thickness`. Outer surfaces and internal
  copper midpoints set the default via depths. Without either input
  the checker spaces copper layers evenly.
- A placement needs `ref`, `value`, `footprint`, `at` and `pins`. It can
  specify `side` (`front` or `back`), `rotation` in 90° steps, a local
  `reference_offset` and `courtyard`. Back placement mirrors the local X
  coordinate before rotation. `pins` maps one-based physical slots to net
  names or JSON null. `pad_pins` maps those slots to logical pin IDs.
- Use `landPattern` for explicit footprints. Include `footprint`, `min`,
  `max`, optional `height` and `pads`. Each pad has a string `number`, local
  `at`, `size` and `shape` (`circle`, `oval` or `rect`). Add `drill` for
  round holes or `drillXY` for slots. An empty number denotes an unplated
  hole and needs a null pad net. Tied pads can repeat a physical number
  if their nets agree. See [the mixed connector](../tests/pcb-patterns.flex).
- Tracks use `net`, `layer`, `start`, `end` and `width`. Vias use `net`,
  `at`, `diameter`, `drill` and optional `layers` in front-to-back order.
  For example, `["F.Cu","In1.Cu"]` on a four-layer board is blind.
  The span determines `through`, `blind` or `buried`. An outer-to-adjacent
  blind span can explicitly set `type: "micro"`. Via drill and diameter
  and round mounting-hole diameters use multiples of 0.002 mm.
- `board.keepouts` specify `min` and `max` XY pairs, optional `layer`,
  `clearance` and `excludeRef`. Choose `kind` from `component`, `track`,
  `via`, `pad`, `zone`, `copper` or `all`. Rectangular `courtyard` bounds
  accept `[left,bottom,right,top]` or `min` and `max`. The body provides
  a fallback envelope. Use `allowOverlap` or `allowOverhang` only for
  intentional exceptions.
- `board.texts` specify `text` and `at` with optional `layer`, `size`,
  `thickness`, `rotation` and `align`. Silkscreen checks operate on text
  envelopes. Glyph shapes and stroke details can produce different results
  in an external editor.
- `board.registrationChecks` compare `refA` and `refB` against
  `expectedDeltaMm` and a per-axis `toleranceMm`, default 0.05 mm.

### Fabrication profiles

Pass the manufacturer's limits in `board.rules`. The values below are
defaults and configurable inputs, with lengths in millimetres unless the
field carries a unit. Unsupported rule keys fail validation.

| Area | Settings |
| --- | --- |
| Tracks | `minimum_width` (0.20), `maximum_width`, `min_segment_length`, `max_segment_length`, `angle_step` (0, 45 or 90), `check_dangling` (true) |
| Holes | `min_drill` (0.15), `max_drill`, `min_annular_ring` (0.15), `min_hole_spacing`, `min_hole_to_copper`, `max_aspect_ratio` |
| Vias | `min_via_diameter`, `max_via_diameter`, `min_microvia_drill`, `min_microvia_diameter`, `max_vias`, `allow_blind`, `allow_buried`, `allow_microvias`, `allow_via_in_pad`, `require_centered_vias` |
| Board | `max_width_mm`, `max_height_mm`, `min_edge_clearance`, `min_drill_edge`, `forbidden_layers`, `layer_rules` |
| Assembly | `check_courtyards` (true), `courtyard_clearance`, `mask_expansion`, `min_mask_web`, `tent_vias` (true), `check_silkscreen` (true), `silk_clearance`, `min_text_height`, `min_text_thickness` |
| Fill and pairs | `min_thermal_spokes` (2), `remove_islands` (false), `max_diff_skew` (0.50) |
| Material | `copper_um`, `plating_um`, `resistivity_nohm_m`, `max_current_density_a_mm2` |

The board clearance is a floor for unlike-net copper. Shared-layer
clearance uses the larger applicable rule. Each `layer_rules` entry names
a `layer` and may supply `minimum_width`, `maximum_width`, `clearance`,
`copper_um`, `reference_height`, `plane_spacing`, `dielectric_milli` or
`delay_ps_per_mm`. Layer restrictions apply to traces, filled planes and
via endpoints. A plated barrel traverses every intermediate copper layer.

Assign a schematic net's `class_id` to an entry in `net_classes` with
`id`, `name`, `minimum_width` and `clearance`. The PCB's `net_rules`
array names each `net` and can tighten those limits. Minimums take the
larger value, maximums take the smaller one and `allowed_layers` takes
the intersection. Explicit per-net signal model inputs override defaults.

In addition to width and clearance, net rules support `maximum_width`,
`min_length`, `max_length`, `min_vias`, `max_vias`, `allowed_layers`,
`min_drill`, `min_annular_ring`, `min_via_diameter`, `max_via_diameter`
and the engineering settings below. See
[profile tests](../tests/pcb-fabrication.flex) and
[multilayer tests](../tests/pcb-multilayer.flex).

### Copper pours and thermal relief

Each zone has an `id`, `net`, `layer` and polygon `outline`, with optional
`priority` and `thermal`. A thermal needs `gap` and `spoke_width` of at
least one grid cell. Spoke width must be a whole multiple of the grid.
The checker separates islands, connects touching native copper and
reports disconnected pours and insufficient spokes. Set `remove_islands`
to discard isolated copper, then inspect the connectivity report.

Choose `board.zone_grid` from 0.05, 0.10, 0.25 or 0.50 mm. The default is
0.50 mm for two-layer boards and 0.10 mm for multilayer boards when that
fits the cell budget. Narrow necks and fine reliefs can disappear on a
coarse grid. Inspect `zone_grid_um` and rerun at a finer resolution
before relying on marginal connections. [Zone tests](../tests/pcb-zones.flex)
exercise polygon resolution, islands, obstacles, thermals and dense fills.

### Route length, differential pairs and signal estimates

Declare `board.differential_pairs` with `positive` and `negative` net
names. Optional constraints are `max_skew`, `min_gap`, `max_gap`,
`max_uncoupled`, `single_layer` and `max_skew_ps`. A maximum gap checks
coupling over the entire trace unless an uncoupled allowance is declared.
The checker measures edge separation on shared layers and unions parallel
projections so routing waypoints do not inflate coupled length. Routed
`_DP`/`_DM`, `_P`/`_N` and `+`/`-` name pairs also get a default skew
check. For other matched signals use `board.length_groups` with `name`,
`nets` and `max_skew`.

Route lengths sum all straight segments and vertical via spans for a
net. This works best for point-to-point routing. A branched net needs
a separate path analysis. Plane current, pad propagation, connectors,
the return path and device parasitics are outside these estimates.

- Set `current_ma` on the net rule or provide schematic loads. Set a
  `max_current_ma` limit, `max_current_density_a_mm2` or `max_drop_mv`
  as needed. The narrowest declared copper or barrel section determines
  the current-density limit. `series_resistance_uohm` uses the sum of
  individual trace and barrel resistances at the supplied resistivity.
  `series_drop_mv` applies the declared load to the entire series path.
  An acceptable density depends on stackup, temperature and cooling.
- For single-ended impedance, set `target_ohm` and `tolerance_ohm`.
  Supply `copper_um` and `dielectric_milli` (4,200 means 4.2), plus
  `reference_height` for outer microstrip or `plane_spacing` for
  symmetric inner stripline. Outputs are in milliohms. The model
  assumes continuous reference planes.
- For timing, specify `delay_ps_per_mm` on a layer or a net. A net rate
  also covers via spans. Otherwise the trace estimate uses the layer
  dielectric. Set `max_delay_ps` or compare flight time with
  `rise_time_ps` using `max_flight_permille` (250 means 25%).
  Unavailable inputs for a requested estimate produce warnings.

The equations follow [Analog Devices MT-094, equations 3, 6, 7 and 10](https://www.analog.com/media/en/training-seminars/tutorials/mt-094.pdf).
Use these as screening estimates. Differential impedance, reflections,
crosstalk and temperature rise require additional analysis.
[Route tests](../tests/pcb-routes.flex) cover numerical cases and errors.

## Export and independent validation

Import `cad/electrical/kicad.flex`. `pcb_kicad_project(source)` returns
`filename`/`text` for the board, `project_filename`/`project_text` for
the project and `rules_filename`/`rules_text` for custom rules. Save
all three with the same base name. Inspect `checks` before using them.
With the example built above, run the following to validate the export
if KiCad CLI is installed.

```sh
for ext in pcb pro dru
do
  "$out/adapter" "$ext" > "$out/board.kicad_$ext"
done
kicad-cli pcb drc --refill-zones --exit-code-violations --format json \
  -o "$out/kicad-drc.json" "$out/board.kicad_pcb"
```

The project carries a portable subset of the board limits, layer and
net width and clearance rules, and named keepout exemptions. Review
`skipped_rule_nets` for net names unsuitable for literal rule conditions.
The single-file `pcb_kicad(source)` alternative lists any exempt areas
represented as drawings in `reference_exemptions_on_drawings_layer`.
Keep the Flexscript design as the source for electrical checks,
engineering limits and any exceptions that require the project files.

The [KiCad schematic ERC reference](https://docs.kicad.org/10.0/en/eeschema/eeschema.html)
and [PCB DRC reference](https://docs.kicad.org/10.0/en/pcbnew/pcbnew.html)
provide independent benchmarks. Flexscript uses its own schematic records,
micrometre geometry, rasterized pours and text envelopes. Refilled zones,
silk, warnings and rule severities can differ. Check the manufacturing
outputs with the chosen fabricator's actual process limits.

## Resource limits

The board checker accepts 5–1,000 mm board dimensions, up to 8,192
components, 8,192 nets, 4,096 pads per footprint, 65,536 copper shapes
in total, 32,768 drilled holes and 256 zones. Polygon outlines support
up to 512 vertices. A zone grid is limited to 16 million cells.
A KiCad board export allows up to 131,072 filled contour vertices.
These are validation ceilings. Memory, time, intersection density and
export size can limit a particular design earlier.

`pcad_electrical_check` handles up to 256 board records without a mesh.
The assembly projection and harness graph retain their own eight-board
limits. The required path checker accepts up to 16 requests. Mechanical
`pcb_cad` and `pcb_mesh` use the separate CAD kernel's geometry budgets
and require known body heights. They reject slotted and partial-depth
drills. The electrical checker, layer preview and KiCad export can
process those features independently.
