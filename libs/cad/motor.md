# Motor and drive analysis

Import `cad/motor.flex` for JSON studies or `cad/motor-project.flex` for
project geometry and saved mechanical checks. Each study is also an
independent import. The solvers use binary64 internally and share the CAD
JSON and linear algebra libraries. No external solver runs at runtime.

```text
let plan = j_parse("{\"slots\":24,\"poles\":28,\"coilPitchSlots\":1}");
let result = cad_drive_analyze("winding",plan);
let schedule = j_get(result,"coils");
```

This produces a coil schedule even though the wire and operating point
are missing. Read the result before using any numbers. Each report has
`kind`, `model`, `status`, `ok`, `passed` and `issues[]`. Each issue records
`field`, `status` and `reason`. In order of decreasing severity the states are

- `invalid` for an input or computation error. Only this state clears `ok`.
- `failed` for an exceeded limit or infeasible design criterion.
- `unverified` for missing evidence or insufficient numerical confidence.
- `passed` when the checks in the specified model pass.

A status applies to that calculation under its supplied assumptions.
A modeled pass cannot establish the rating or production readiness of a
physical part. Inputs are JSON numbers, finite and either zero or between
1e-15 and 1e12 in magnitude. Counts must be integers. Use the spelled-out
units below. Fields ending in `Arms` use RMS **phase** current. DC bus
current, peak current and RMS phase current are distinct.

## Coupled review

Call `cad_motor_review(profile)` or `cad_drive_analyze("motor",profile)`
with the nine study keys below, plus optional text `name` and `basis`.
For an individual study pass just the value under the study key, e.g.
`cad_drive_analyze("bearing_load",bearing)`. Incomplete sections are
allowed and reported. The report keeps the same keys as the profile.

1. Winding topology and stack length feed the field solver. If unspecified,
   the field operating current comes from the winding. An explicit cycle
   parameter takes precedence over an inferred value. The report lists
   `derivedCycleInputs`. Only successful winding and field studies can
   supply resistance, torque constant and phase inductance automatically.
   Pole count supplies pole pairs. Conflicting shared dimensions or pole
   counts invalidate the review.
2. The cycle uses the heat network when its own `thermal` is absent. If the
   network has no standalone heat schedule, its report reflects the
   linked transient when available. A current above the magnetically
   screened point loses verification for the inferred torque constant.
3. Opt into the peak gear envelope with `gear_analysis.drivePeak: true`,
   the DC path with `power_integrity.driveTap`, and a fatigue history with
   `fatigue.stressMPaPerOutputNm`. These are one-way load checks. A low
   downstream voltage in the power report does not feed back into the
   nominal drive voltage. Bearing loads still need a separate force model.
4. Supply `variants` as 1–6 objects with unique `name` and one or more
   study overrides. The merge replaces each named field, including a
   whole array or nested object. Each case starts from the same base
   inputs, so changing wire turns can recompute the magnetic model.
   Explicit overrides of measured constants stay fixed. Project
   measurements run once before the sweep. Varying a bound dimension is
   a numerical experiment without editing or remeasuring the CAD. Review
   `variants[]` separately. A failed alternative leaves the base verdict
   unchanged, while an invalid alternative invalidates the request.

## Winding

`winding.flex` exports `cad_winding(spec)` under `winding`. The model
generates a three-phase, double-layer star winding with one coil per
slot and all coils of a phase in series. It assigns electrical phase
belts and verifies three equal fundamental vectors separated by 120°.

- Enter `slots` (3–360, divisible by three), `poles` (2–360, even) and
  `coilPitchSlots` (1 up to slots minus one). The one-based `startSlot`
  and `returnSlot` identify the two coil sides, sign gives lead polarity
  and absolute `phase` 1, 2 and 3 stand for U, V and W. The report gives
  the magnitudes of fundamental, fifth and seventh winding factors.
- Enter `turnsPerCoil`, `strands` wound together, `bareDiameterMm`,
  `insulatedDiameterMm`, `usableSlotMm2`, `stackLengthMm`, `endTurnMm`
  per end, `phaseLeadMm` per phase and `resistivityNanoOhmM` at the
  reference temperature. Each slot contains two coil sides. The phase
  path length in mm is
  `2 × turnsPerPhase × (stackLengthMm + endTurnMm) + phaseLeadMm`.
  The line resistance is twice the phase value. DC copper loss is 3 I²R.
- Enter `maxInsulatedFill` as a fraction, `phaseArms` and
  `maxDensityAmm2`. Check liner, bend, wire insertion, insulation
  system, strand transposition and termination details separately.

## Magnetic field

`electromagnetics.flex` exports `cad_electromagnetics(spec)` under
`electromagnetics`. The high-level model is a slotted radial-flux
outer rotor with surface magnets and a balanced sinusoidal current.
It constructs a full polar mesh of first-order triangular elements
and solves for axial vector potential. A rotating odd-harmonic radial
remanence band shares a stiffness matrix with the phase sources.
Torque comes from the rotor-angle derivative of coenergy at fixed
currents. The no-current term gives cogging. The linear sweep reports
`phaseFluxPeakWb`, `torqueNmPerArms`, `phaseInductanceH`,
`backEmfPhaseVrms`, `meanTorqueNm`, `coggingPeakNm`,
`ripplePeakToPeakNm`, `peakSteelT`, `peakGapT` and angle samples.

- Supply the winding topology, `turnsPerCoil`, `stackLengthMm`,
  `phaseArms`, `rpm`, `steelMuR`, `magnetMuR`, `remanenceT`,
  `saturationT`, `magnetArcFraction` of one pole pitch and
  `slotFraction` of one slot pitch. An optional `activeLengthMm`
  limits the field length to the actual overlap.
- Enter strictly increasing `statorBoreRadiusMm`, `slotRootRadiusMm`,
  `tipRadiusMm`, `magnetInnerRadiusMm`, `magnetOuterRadiusMm` and
  `rotorRadiusMm`. Optional `minTorqueNm` checks the mean. `maxRippleNm`
  needs refinement evidence to pass.
- Controls are `sectorsPerSlot` (4–64, multiple of four, default 16),
  `radialRefinement` (1–4, default 1), `harmonicPairs` (1–8, default 6)
  and `samples` (8–360, default 48). Resolve the highest odd harmonic
  with more than `poles * (2 * harmonicPairs - 1)` angular sectors and
  more than `4 * (2 * harmonicPairs - 1)` samples. The cap is 30,000
  nodes and 11 million node × basis × sample combinations per grid.
- Optional `refinement` contains finer `sectorsPerSlot` and
  `radialRefinement`, plus `maxRelativeKt`, `maxCoggingChangeNm`,
  `maxSteelChangeT` and `maxRippleChangeNm`. The report keeps the finer
  grid and flags excessive differences as unverified. Spatial refinement
  alone does not check the harmonic truncation or angle spacing.
- Optional `steelBH` contains 2–256 increasing `[B in T, H in A/m]`
  pairs from `[0,0]`. Supply 1–8 mechanical `operatingPointsDeg`, up to
  48,000 node-angle pairs. A damped Newton solve uses the tangent of
  the supplied piecewise-linear isotropic law. `nonlinearPoints`
  compares torque and steel flux at these angles and reports residuals.
  `maxNonlinearDeltaNm` can limit the torque difference. Extrapolation
  has unverified status. The sweep and drive constant still use the
  linear model. Exceeding `saturationT` flags the need for review.

This is a 2D screen. Validate leakage, finite-stack ends, skew, rotor
retention, demagnetization, hysteresis, eddy losses and the material
curves independently. In particular, a stable torque constant does not
guarantee accurate cogging.

For an arbitrary planar mesh use `magnetic-fem.flex` and
`cad_magnetic_plane(n,xy,fixed,values,nt,cells,az,fields)`. Each node
has two f64 coordinates in metres, a u8 Dirichlet flag and a prescribed
f64 Az in Wb/m. Each 56-byte cell holds three zero-based i64 indices
and f64 relative permeability, axial current density in A/m², and X/Y
remanence in tesla. Anchor each connected component. Provide buffers for
`n` f64 potentials and `2 * nt` f64 field components in tesla. The
return value is the PCG iteration count or zero on failure. The limits
are 32,768 nodes and 65,536 triangles.

## Heat flow

`thermal-network.flex` exports `cad_thermal_network(spec)` under
`thermal_network`. A symmetric conductance matrix couples lumped thermal
capacities. Define `ambientC`, 1–24 `nodes` and 0–256 `links`.

- Each node needs a unique `id`, `maxC` and optionally `initialC`
  (ambient by default). Enter `capacityJPerK` or `specificHeatJPerKgK`
  with either `massKg` or the pair `volumeMm3` and `densityKgM3`.
  Use `ambientWPerK`, including an explicit zero for insulation, or
  `surfaceMm2` with `convectionWPerM2K`.
- Each link joins node IDs `a` and `b`. Use `wPerK` or specify
  `conductivityWPerMK`, `areaMm2` and `lengthMm` for kA/L. Include
  real thermal interfaces as measured conductances where appropriate.
- Supply `steadyW` in node order or supply `maxStepS` and `steps` of
  `durationS` and `watts` in the same order. Heat inputs are nonnegative.
  Steady analysis requires a path to ambient from every component.
  Transients use backward Euler. Rerun with smaller time steps to
  check peak temperatures. Keep step count times node count squared
  within two million for the standalone transient.

## Gears

`gear-analysis.flex` exports `cad_gear_analysis(spec)` under
`gear_analysis`. For `mesh` set to `external` or `internal`, use a spur pair
with `pinionTeeth`, `mateTeeth`, `moduleMm`, `pressureAngleDeg`,
`faceWidthMm`, `pinionTipRadiusMm` and `mateTipRadiusMm`. Enter

- `centerMinMm`, `centerMaxMm` and circumferential
  `referenceBacklashMinMm`, `referenceBacklashMaxMm` at the reference
  pitch circles. These should already include manufacturing and tooth
  thickness allowances. Compare against `minBacklashMm` and
  `maxBacklashMm`. The solver evaluates both center extremes, a minimum
  transverse contact ratio of one and, with both `pinionStartRoll` and
  `mateStartRoll`, the remaining active line of action. The start rolls
  are dimensionless involute roll parameters.
- `pinionTorqueNm` and `pinionRpm` as magnitudes, `efficiency` as a
  fraction, `parallelPaths` and worst-path `loadSharingFactor` from one
  (equal) to the path count (all torque on one path). Efficiency is a
  supplied loss assumption. It is not inferred from the tooth shape.
- Module-based `pinionLewis` and `mateLewis` form factors, reduced
  elastic modulus `reducedModulusMPa` and limits `maxRootMPa`,
  `maxContactMPa` for Lewis root bending and Hertz line contact at the
  pitch point. `wear` takes `coefficient`, `slidingM`, `hardnessMPa`
  and `maxMm3` for an Archard volume estimate. These screens need
  material, surface, loading and lubricant data. They omit detailed tooth
  deflection, scuffing and dynamic impact.

For `mesh` set to `compound_planetary` use an external `sunStage`
(sun, large planet) and internal `ringStage` (small planet, fixed
annulus). Put the loads, efficiency and sharing fields at gearbox level.
Set either `pinionTorqueNm` or `outputPeakNm`. The carrier ratio is
`1 + ring * large / (sun * small)`. The model checks pitch-center
compatibility and equal spacing. Ideal tooth forces remain labeled
separately when efficiency is unknown. A linked `drivePeak` calculation
combines independent peak speed and torque demands, so loss power is an
envelope, unsuitable for integrating energy.

## Fits and bearing loads

`tolerance-stack.flex` exports `cad_tolerance_stack(spec)` under
`tolerance_stack`. Enter 1–128 `terms` with `sign` (+1 or −1),
`nominalMm` and nonnegative `minusMm` and `plusMm` allowances. Supply
`minMm`, `maxMm` or both. Optional `minDeltaK` and `maxDeltaK` default
to zero. Any nonzero temperature change requires `alphaPpmK` per term.
Each bound uses the same temperature for all parts so common expansion
can cancel. Results give the signed nominal, worst interval, limiting
temperatures and clearance margins.

`bearing-load.flex` exports `cad_bearing_load(spec)` under `bearing_load`.
Choose `rollingElement` as `ball` or `roller`. Enter `radialN`, `axialN`,
`radialFactor`, `axialFactor`, `preloadN`, `minPreloadN`, `maxPreloadN`,
`dynamicRatingN`, `rpm` and `minLifeHours`. Positive preload requires
`preloadFactor`. A positive `momentNm` requires `momentFactorPerM` and
`maxMomentNm`. The equivalent load P adds the four factored loads.
Use factors that represent the actual supplier's load model. Basic L10
life in millions of revolutions is (C/P) raised to 3 for balls or 10/3
for rollers. Zero speed or load leaves life unverified. Evaluate static
capacity, oscillation, shock, lubrication and mounting separately.

## DC power path

`power-integrity.flex` exports `cad_power_integrity(spec)` under
`power_integrity`. Use `busV`, `minLoadV`, `maxBusV`, `sinkA`,
`capacitanceUf`, `ambientC` and 1–128 `paths` ordered from supply to
last tap. A segment carries all downstream currents including its own tap.

- Each segment needs `maxA`, `maxC`, `thermalKPerW` and either measured
  `loopMilliOhm` or `copperLengthMm` (out and back), `widthMm`,
  `thicknessUm`, `resistivityNanoOhmM` at operating temperature and
  combined `contactMilliOhm`.
- Each step in `steps` holds `durationS` and one signed `tapsA` entry per
  tap. Positive draws power. Negative returns it. In a combined profile
  replace `steps` with zero-based `driveTap` and `backgroundA` per tap.
  The linked path consumes every signed DC integration interval even
  when the display trace is thinned. It requires a completed cycle.
  Keep intervals times path count within 262,144. The nominal supply,
  sink and capacitance must match the cycle.
- The source supports draw at nominal voltage and absorbs regeneration
  up to `sinkA`. Net excess charges the capacitor with ΔV = I Δt / C.
  A later draw can drain it to nominal. The report checks source and
  tap extrema, segment peak current, mean I²R loss and the steady
  temperature associated with that mean. It omits switching spikes,
  protective device timing, ESR, battery dynamics and transient hot spots.

## Fatigue

`fatigue.flex` exports `cad_fatigue(spec)` under `fatigue`. Enter 2–65,536
signed local `stressMPa` samples, `ultimateMPa`, a fully reversed S-N
point `referenceMPa` at `referenceCycles`, positive Basquin exponent
`slope`, number of `blocks` and `maxDamage` up to one. In a combined
profile a calibrated `stressMPaPerOutputNm` and `biasMPa` can instead
convert each commanded torque into a local stress. One fatigue block
corresponds to one open demand record, independent of drive repeats.

The solver counts rainflow cycles, including residual half cycles. It
gives no credit for compressive mean stress. The tensile Goodman correction
adjusts the alternating stress before accumulating linear Miner damage.
Life at an adjusted amplitude S is reference life times (reference stress
divided by S) raised to `slope`. The report includes `damagePerBlock`,
`totalDamage` and `blocksToLimit` for a nonzero history. Use appropriate
surface, notch and environment data. Evaluate multiaxial fatigue, yielding,
sequence effects and block boundary conditions separately.

## Drive cycle

`drive-cycle.flex` exports `cad_drive_cycle(spec)` under `drive_cycle`.
Use `ratio` = motor speed / output speed and either of these inputs.

- `steps` of `durationS`, signed `outputNm` and signed `outputRpm`, up to
  16,384 intervals. Torque times speed determines the power direction.
- `motion` with uniformly spaced `anglesDeg` (3–16,385 unwrapped
  positions), `intervalS`, `inertiaKgM2`, `viscousNmsRad` and `gravityNm`.
  For N poses an optional `externalNm` array has N−1 values. Velocity is
  the interval difference and acceleration a centered second difference
  with the first available value at the start. The angle origin hangs
  vertically down. Demand adds inertial, viscous, gravity sine and
  external terms. For loads from a multibody solver set the first three
  coefficients to zero if those effects are already included.

The demand summary includes time-weighted `outputRmsNm`, `outputPeakNm`,
ideal shaft demand and speed before applying electrical limits. Optional
`continuousNm` and `peakNm` screen the prescribed demand. A duty RMS
limit and a physical equilibrium calculation are different tests.

For the electromechanical simulation add the following fields.

- `gearEfficiency`, `torqueNmPerArms`, `phaseResistanceOhm`,
  `resistanceRefC`, `alphaPerK`, `phaseInductanceH`, `polePairs`,
  `maxPhaseArms` and winding `derateC`. The zero-d-axis voltage bound
  is `(R I + Kt ω / 3)² + (polePairs ω L I)² ≤ busV² / 6` with
  mechanical shaft speed ω in radians per second. The current limit
  declines linearly above `derateC` to zero at the winding limit.
- `inverterEfficiency`, `idleW`, `coreLossWAtKrpm`, `busV`, `sinkA`,
  `capacitanceUf`, `maxBusV` and `maxStepS`. The model uses separate
  motoring and back-drive conversions, a speed-squared core-loss
  coefficient and the capacitive DC bus model above.
- `thermal` as an ambient, nodes and links object. Include node IDs
  `winding` for copper, `board` for converter losses and `case` for
  iron and gear losses. Resistance updates with winding temperature.
  Optional `repeat` repeats the block 1–10,000 times without resetting
  heat or bus charge. Limit the total to 100,000 integration steps.

Check `tracked` (torque demand met) and `completed` (trace reached the
end without a trip) independently. Torque clipping preserves the command
and reports a shortfall. Voltage, speed or temperature trips stop the trace.
The result includes energy integrals, per-node temperatures, peaks, the
minimum torque margin, event times where applicable, and up to 1,000
time samples. Energy integration uses every substep. This calculation
tests a prescribed motion without predicting the subsequent dynamics
of a joint that misses its command.

Set nonnegative `continuousRpm` for a separate steady motoring limit.
It also works without a time history. The solver searches the feasible
current interval, solving the steady heat network including resistance
feedback, rejecting unstable equilibria and checking voltage, current,
derating and temperature. Inspect `continuousAvailableNm`,
`continuousPhaseArms` and `continuousLimit`. A specified `continuousNm`
is compared with this available output torque.

## Using CAD evidence

Call `cad_drive_project(project,mesh,kind,input)` with the evaluated
assembly and its matching mesh. The numerical-only dispatcher returns
`unverified` if an input asks for geometry. The adapter copies the profile
and records its measurements separately.

- A top-level `geometry` on `motor` or `electromagnetics` supplies
  `axis` (x, y or z), `originMm` (three coordinates) and occurrence
  names `stator`, `magnets` and `rotor`. World-space vertex envelopes and
  axial overlap set the dimensions. Supplying a conflicting dimension
  by more than 0.001 mm invalidates the binding.
- With `section: true` the adapter intersects mesh triangles halfway
  along the active span. The open-slot probe uses 70% of the distance
  from bore to tip. It requires a regular slot pattern. Optional
  `windings` supplies a separate pack outline. The area divided by slot
  count caps `usableSlotMm2`. A smaller specified value can reserve
  insulation and packing space. The pole count and material properties
  still come from the profile. The high-level field model rebuilds an
  idealized periodic section from these measurements.
- Up to 16 tolerance terms may replace `nominalMm` with `probe`. Enter
  `negative` and `positive` occurrence names on opposite sides of a
  point in the gap, `originMm`, `axis`, `radiusMm`, `samples` (1–360)
  and optionally `startDeg`. The probe pairs flat faces at each ray.
  Missing hits leave the result unverified. The minimum supplies the
  nominal and the measured spread expands the positive allowance.
  A sampled probe cannot exclude interference elsewhere.
- Optional `mechanicalChecks` on `motor` lists up to 48 saved
  `bearingFit` and `assemblyPath` rule IDs. Their results appear under
  `assembly`. A successful fit does not imply a verified bearing life.

## Regression and references

From the repository root with a local compiler, run the focused native
test programs. They also show complete input and output examples.

```sh
set -e
out=$(mktemp -d)
for study in mechanical thermal field cycle project; do
  ./build/flexscript "libs/cad/tests/drive-$study.flex" -o "$out/$study"
  "$out/$study"
done
```

- [Field tests](tests/drive-field.flex) exercise a manufactured Poisson
  solution, an imposed field and the analytical torque of the
  [FEMM dipole benchmark](https://www.femm.info/wiki/TorqueBenchmark)
  at 24 angles. The reference is the analytical torque, independent of
  a FEMM installation. Additional tests cover the rotor, B-H curve and
  two-grid checks. See also the
  [FEMM formulation](https://www.femm.info/Archives/doc/manual34.pdf#page=6).
- [Thermal and winding tests](tests/drive-thermal.flex) include winding
  factor checks. Fundamental, fifth and seventh magnitudes for 18/20,
  24/28 and 36/42 slot/pole combinations were also compared against
  [SWAT-EM](https://swat-em.readthedocs.io/en/latest/) 1.0.0.
- [Cycle tests](tests/drive-cycle.flex) exercise heat and energy
  balance, signed regeneration, limiting, the motion adapter and
  continuous operation. See the [PMSM equations](https://www.mathworks.com/help/simscape-electrical/ref/pmsm.html)
  for background. The convention here uses RMS phase current.
- [Mechanical tests](tests/drive-mechanical.flex) and
  [project tests](tests/drive-project.flex) exercise the remaining
  studies and project binding. Relevant background includes
  [Lewis bending](https://ocw.mit.edu/courses/2-007-design-and-manufacturing-i-spring-2009/9cb36ff5ff2844014e98d907d020aea8_MIT2_007s09_lec13.pdf#page=14),
  [SKF rating life](https://www.skf.com/group/products/rolling-bearings/principles-of-rolling-bearing-selection/bearing-selection-process/bearing-size/size-selection-based-on-rating-life)
  and [cycle damage](https://doc.comsol.com/6.3/doc/com.comsol.help.fatigue/fatigue_ug_sme.4.25.html).
