## Multisine Noise Generation (MATLAB + Simulink)

This package generates smooth, broadband multisine noise signals for simulation and testing. It consists of a stateful MATLAB function for Simulink and a reusable class that constructs and synthesizes the signal. An optional manager helps configure settings (e.g., from a GUI) and plot results.

### Contents
- `GenerateMultisineNoise.m`: Entry-point function intended for a Simulink Function block. Manages a persistent generator instance and outputs the current signal sample(s).
- `MultisineNoise1D.m`: Core class that creates a sum of sine waves with configurable frequency, amplitude, and phase ranges, including reproducible randomization and output normalization.
- `extra/MultisineSettingsManager.m`: Helper class to manage settings, initialize the generator, and plot signals. Useful for GUI-style workflows or quick host-side exploration.
- `HapticTest.slx`: Simulink model that converts the generated signal into a perturbation force using the experiment kinematics and parameters; logs inputs/outputs for validation.
- `data/`: Example CSV datasets containing recorded perturbation signals and references.
- `explore_haptics_app.R`: R Shiny app for interactive loading, plotting, and analysis of the CSV data.

### How signal generation works (brief)
1. Parameter generation
   - Choose `numWaves` sine components.
   - Frequencies are either linearly spaced across `freqRange` (`initWaves(false)`, default) or randomized within the range (`initWaves(true)`).
   - Amplitudes and phases are independently randomized within `ampRange` and `phaseRange` using the configured `seed` for reproducibility.
2. Signal synthesis
   - The output is the sum of `numWaves` sines: sum over i of `amplitude(i) * sin(2π * frequency(i) * t + phase(i))`.
3. Normalization and gain
   - The class estimates the standard deviation from the amplitudes, then normalizes by approximately `2 * sd` to keep the output in a convenient range. A flat scalar `gain` is applied at the end.
4. Reinitialization and persistence
   - `GenerateMultisineNoise` uses a `persistent` generator so parameters and random draws persist across time steps. Setting `reinitialize = true` updates ranges/seed and regenerates the internal waves deterministically from the provided `seed`.

### Requirements
- MATLAB (R2018b or newer recommended)
- Simulink (optional, for block-diagram use)
- No external toolboxes required

## Quick start (MATLAB script)
```matlab
% Create generator with a known seed
gen = MultisineNoise1D(2023);
gen.freqRange = [0.1, 10];     % Hz
gen.ampRange = [0.5, 1.0];
gen.phaseRange = [0, 2*pi];
gen.numWaves = 50;
gen.gain = 1.0;

% Initialize wave parameters (linearly spaced frequencies by default)
gen = gen.initWaves(false);

% Generate and plot
Ts = 0.001; t = 0:Ts:5;
y = gen.generateSignal(t, true);
plot(t, y), grid on, title('Multisine noise'); xlabel('Time (s)'); ylabel('Amplitude');
```

## Quick start (Simulink)
1. Add a MATLAB Function block (or equivalent) that calls `GenerateMultisineNoise`.
2. Place all `.m` files on the MATLAB path (e.g., the project folder).
3. Connect inputs as constants or signals:
   - `time` (seconds): Use a clock/time signal or build `t` vector externally.
   - `reinitialize` (bool): Pulse high to re-randomize with current ranges and `seed`.
   - `phaseRange` `[min, max]`: e.g., `[0, 2*pi]`.
   - `freqRange` `[min, max]` Hz: e.g., `[0.1, 10]`.
   - `numWaves` (int <= 200): number of sine components.
   - `ampRange` `[min, max]`.
   - `seed` (int): for reproducibility.

Example MATLAB Function block body:
```matlab
function y = fcn(t, reinit, phaseRange, freqRange, numWaves, ampRange, seed)
%#codegen
y = GenerateMultisineNoise(t, reinit, phaseRange, freqRange, numWaves, ampRange, seed);
```

Notes:
- The generator is persistent; it only re-draws waves when `reinitialize` is true or on the very first call.
- Frequencies are linearly spaced by default. To randomize frequencies, call `initWaves(true)` programmatically (see class API below) or adjust the helper manager code accordingly.

### HapticTest.slx (perturbation-force validation model)
- **Purpose**: Generates the perturbation force by passing the multisine signal through the kinematics used in the experiment, enabling end-to-end testing of the haptics stack.
- **Experiment parameters**: Uses the same kinematic/parameter settings as in the actual experiment.
- **Robot configuration**: Assumes the robot is fixed at the center of the workspace (hardcoded in the model). Update the model constants/blocks if your hardware pose differs.
- **Usage**: Open the model in Simulink, connect or feed the generated signal, and run to produce the corresponding force. The model records all relevant inputs and outputs for analysis.
- **Applications**: Used to generate test datasets and to verify haptics code behavior against the expected force profile.

## Data
- Location: `data/`
- Examples: `multisin gain 0.5.csv`, `multisin gain 1.csv`, `multisin gain 1.5.csv`, `multisin gain 1.8.csv`, `sin-per-channel-gain0_5.csv`, `sin-per-channel-gain1.csv`, `sin-per-channel-gain1_5.csv`.
- Columns of interest:
  - Time base: `trialTime` (seconds)
  - Haptic inputs (measured): `Fx_R`, `Fy_R`, `Fx_L`, `Fy_L`
  - References (motor inputs): `ref_RA`, `ref_RI`, `ref_LI`, `ref_LA`

### Dataset notes
- **Multisin datasets**
  - 150 waves; frequencies fi uniformly spaced in [0.01, 0.5] Hz
  - Amplitudes Ai in [0.5, 1.0]
  - Phases phi_i in [0, 2*pi)
  - During generation, individual components were toggled one-by-one in isolation, with runs starting/ending with all components enabled. This lets you inspect both the isolated component effects on output forces and the combined effect.
  - Special case: `multisin gain 1.8.csv` contains only the "all components enabled" segment. This was included as an edge case reflecting the highest gain used for our heaviest participant (≈120 kg).
- **Sin datasets** (`sin-per-channel-*`)
  - Single sine wave per recording, amplitude A = 1 (before applying the file’s gain), frequency fixed at 0.5 Hz
  - Only isolated components were recorded (no combined-signal segment), intended to show individual component behavior

- **Real participant dataset**
  - `trial_7_lokodata.csv`: full-trial recording (600 s) from one participant
  - Participant mass: 72 kg → gain = 0.015 × 72 ≈ 1.08
  - This file is large and may make the UI feel slower. Use the overlay plot’s time range slider to focus on segments, then click “Apply current time selection to Stats” to analyze the subset.
  - Included to improve reproducibility and provide a real-world reference alongside the synthetic multisin/sine datasets

## R Shiny app (interactive analysis)
- Script: `explore_haptics_app.R`
- Features:
  - Loads any CSV from `data/` and uses `trialTime` as the x-axis
  - Plots haptic channels (`Fx_R`, `Fy_R`, `Fx_L`, `Fy_L`) and overlays reference channels (`ref_RA`, `ref_RI`, `ref_LI`, `ref_LA`)
  - Interactive overlay plot with range slider
  - Time-range filtering, per-channel summary stats, and haptic-vs-ref correlation heatmap
- Requirements (R packages): `shiny`, `data.table`, `plotly`, `dplyr`, `DT`
- Run from the repository root in R:
```r
install.packages(c("shiny","data.table","plotly","dplyr","DT"))  # if not installed
shiny::runApp('explore_haptics_app.R')
```

Note:
- The interactive plots rename axes to match the Unity convention: displayed horizontal axis is labeled as Z (time), and vertical axes are labeled as X. Column names in the CSV remain as used in Simulink.

## API overview

### GenerateMultisineNoise.m
```matlab
signal = GenerateMultisineNoise(time, reinitialize, phaseRange, freqRange, numWaves, ampRange, seed)
```
- **time**: scalar or vector of time in seconds
- **reinitialize**: boolean; if true, regenerates internal waves with current settings and `seed`
- **phaseRange, freqRange, ampRange**: two-element vectors `[min, max]`
- **numWaves**: integer number of sine components (≤ 200 by default)
- **seed**: integer RNG seed for reproducibility

### MultisineNoise1D.m (key properties/methods)
- Properties: `numWaves`, `freqRange`, `ampRange`, `phaseRange`, `seed`, `gain`
- `obj = MultisineNoise1D(seed)`
- `obj = obj.initWaves(randomFreq)`
  - `randomFreq = false` (default): frequencies are `linspace(min,max,numWaves)`
  - `randomFreq = true`: frequencies sampled uniformly in `[min,max]`
- `signal = obj.generateSignal(time, normalizeOutput)`

### extra/MultisineSettingsManager.m (helper)
Convenience wrapper to set ranges, initialize the generator, and plot signals—useful for GUIs or scripts.

```matlab
m = MultisineSettingsManager();
m.setSettings(0.01, 0.5, 1.0);      % minFreq, maxFreq, gain
m.initialize([0, 2*pi], 40, [0.5, 1.0], 2024);
m.plot(10.0, 0.001);                % duration (s), Ts (s)
```

## Reproducibility and scaling
- All random draws depend on `seed`. Using the same `seed` and settings produces identical signals.
- Output is normalized using an amplitude-derived standard deviation estimate and then scaled by `gain`.

## Limits and notes
- Arrays are preallocated for up to 200 waves; ensure `numWaves ≤ 200` unless you increase those internal sizes.
- Units: `freqRange` in Hz, `time` in seconds.
- If you see the message "Relevant values not found, initialize first", ensure `initWaves(...)` was called before `generateSignal(...)` (the entry-point function handles this automatically on first use or when `reinitialize` is true).

## Folder layout
- Root: core function and class
- `extra/`: optional utilities (e.g., settings manager)

---
If you have questions or need a GUI-ready interface, start from `extra/MultisineSettingsManager.m` and customize to your workflow.


