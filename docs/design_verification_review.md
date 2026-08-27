# FxLMS ANC Design and Verification Review

## 1. Scope and active implementation

This project implements an active-noise-cancellation (ANC) engine using the filtered-x least-mean-squares (FxLMS) algorithm. MATLAB supplies the fixed-point reference model and test vectors; SystemVerilog implements online secondary-path identification and the ANC adaptive filter.

The main regression currently selects these files:

- `rtl/anc_fxlms_24k_bram.sv`: active 24 kHz FxLMS core
- `rtl/nlms_gain_div_q23.sv`: normalized-LMS gain calculation
- `rtl/udiv64_seq.sv`: sequential unsigned divider
- `tb/tb_anc_fxlms_24k_merged.sv`: combined identification and ANC testbench
- `sim/run_x`: Cadence Xcelium compile and simulation command

Other RTL and testbench files are earlier versions, experimental decompositions, or integration wrappers. In particular, `rtl/anc_pcm_dma_axi64.sv` and its testbench are currently untracked by Git and are not included by `sim/run_x`.

## 2. Numerical representation

Samples, coefficients, errors, and step sizes use signed 24-bit Q1.23 representation:

```text
real value = signed_integer / 2^23
range      = -1.0 through (1.0 - 2^-23)
```

Multiplication produces a 48-bit product, shifts right by 23 bits, and saturates to 24 bits. Dot products accumulate Q1.23 terms in a signed 64-bit accumulator and saturate at the final output. This is truncation toward negative infinity for negative products because an arithmetic right shift is used; it is not round-to-nearest.

At the default 24 kHz configuration:

| Parameter | Value |
|---|---:|
| Sample rate | 24 kHz |
| Secondary-path length | 750 taps |
| Controller length | 1050 taps |
| Identification step, Q1.23 | 838861 (approximately 0.1) |
| ANC step, Q1.23 | 280 (approximately 3.34e-5) |

The MATLAB v2 model scales the sampled primary and secondary paths by `8000/Fs`. This maintains approximately consistent discrete-time path strength as the sample rate and number of taps increase.

## 3. Algorithm

### 3.1 Secondary-path identification

The identification phase estimates the loudspeaker-to-error-microphone secondary path, `S(z)`:

1. Insert the new probe sample into `u_hist`.
2. Calculate the estimated microphone signal:

   ```text
   z_hat[n] = dot(shat, u_hist)
   ```

3. Calculate identification error:

   ```text
   e_id[n] = z_mic[n] - z_hat[n]
   ```

4. Calculate input power and normalized gain:

   ```text
   power = epsilon + sum(u_hist[k]^2)
   gain  = mu_id / power
   ```

5. Update every estimated secondary-path coefficient:

   ```text
   shat[k] = sat(shat[k] + gain * e_id[n] * u_hist[k])
   ```

The RTL uses the 64-cycle divider to calculate the normalized gain. The MATLAB reference performs the equivalent integer division directly.

### 3.2 ANC/FxLMS phase

For each reference sample, the controller performs:

```text
y[n]  = dot(w, x_hist)
xf[n] = dot(shat, recent x samples)
e[n]  = d[n] - S(z) * y[n]
w[k]  = sat(w[k] + mu_anc * e[n] * xf_hist[k])
```

The active RTL and default MATLAB v2 configuration use plain FxLMS for the controller update. MATLAB also contains an optional normalized-FxLMS path selected with `use_nfxx=true`; that path is not implemented by the active RTL.

The RTL processes two taps per clock in the ANC dot-product and update states. With the default lengths, nominal work per accepted sample is approximately:

| Mode | Principal latency |
|---|---:|
| Identification | 750 dot + 750 power + 64 divide + 750 update clocks |
| ANC | 525 dot + 525 update clocks |

These latencies fit within a 24 kHz sample interval when the core clock is 100 MHz, but the interface must reject or explicitly report sample ticks received while the FSM is busy.

## 4. MATLAB reference flow

From `matlab/`, generate the 24 kHz vectors with:

```matlab
stats = gen_fxlms_online_path_id_bittrue_fs_fixed_v2(24000, ...
    'matlab_out_bittrue_fixed_v2_24k', true, false);
```

The output directory contains decimal and hexadecimal vectors for the probe, microphone response, learned secondary-path coefficients, ANC reference input, desired signal, controller output, residual error, and other debug values. `summary_stats.mat` includes noise reduction, secondary-path estimation error, and saturation counts.

Run the sample-rate sweep with:

```matlab
results = sweep_fxlms_online_path_id_bittrue_fs_fixed_v2;
```

The current v2 sweep executes 8, 16, and 24 kHz. Despite its header comment, it does not currently include 48 kHz.

## 5. RTL verification flow

Run the primary regression using:

```bash
cd sim
./run_x
```

The testbench performs the following sequence:

1. Read MATLAB-generated identification and ANC vectors.
2. Reset the DUT and run the complete online identification phase.
3. Replace the RTL-learned `shat` array with MATLAB's final coefficients.
4. Run ANC, modeling the true secondary path in the testbench.
5. Write RTL results below `sim/rtl_dump/`.
6. Compare RTL `y` and `e` streams against MATLAB's files.
7. Record comparison and cycle statistics in `rtl_dump/tb_status.log`.

The regression compiles and elaborates the selected RTL without RTL compiler warnings. During this review it reached `ID phase completed`; the long ANC portion was interrupted before the final comparison, so that run is not a complete pass result.

The current test isolates the ANC datapath by loading known-good MATLAB coefficients. It does not verify the end-to-end behavior of ANC using coefficients learned by the RTL. Both modes are useful and should be maintained as separate tests.

## 6. Known issues

### 6.1 High priority

#### `id_done` never asserts

`id_done` is cleared during reset but is never assigned `1`. Integration logic waiting for completion will wait indefinitely. Define whether it is a one-clock pulse or a sticky status bit and drive it when the identification update reaches its final tap.

#### Input samples are not captured consistently

`probe_in` and `x_in` are written into history at `sample_tick`, but `mic_in` and `err_in` are read much later in `ID_ERR` and `ANC_ERR`. The testbench happens to hold them long enough, but a streaming system may change them immediately after the tick.

Latch all inputs belonging to an accepted sample, or replace `sample_tick` with a documented ready/valid transaction. The core should also expose busy/ready status so a dropped tick is observable.

#### AXI-Lite write channels are coupled

The experimental DMA wrapper accepts a register write only when `AWVALID` and `WVALID` are asserted in the same cycle. AXI-Lite permits the address and data channels to arrive independently. Capture each channel separately and commit the write once both values are present.

### 6.2 Medium priority

#### Filter lengths implicitly must be even

ANC states operate on `idx` and `idx+1`. Odd `PATH_LEN` or `CTRL_LEN` values can access outside an array or fail to reach the terminal comparison. Add elaboration-time assertions requiring even lengths, or guard the second lane on the last iteration.

#### Arrays may not infer block RAM

Although the active module is named `bram`, it resets every entry in five arrays and requires several reads and writes per clock. These constructs commonly prevent block-RAM inference and may generate registers or distributed memory instead. Check synthesis utilization and RAM inference messages. For production, use explicit dual-port RAM wrappers and clear memories over multiple clocks when necessary.

#### Online identification is not checked end to end

The merged testbench overwrites the learned `shat` before ANC begins. Add checks for `zhat`, `e_id`, normalized gain, and final learned coefficients, then add a second ANC run that retains the RTL-learned coefficients.

### 6.3 Low priority

- The MATLAB identification figure is created even when `do_plots=false`, which is undesirable in batch and headless sweeps.
- The v2 sweep comment says 8/16/24/48 kHz, while its `Fs_list` contains only 8/16/24 kHz.
- The testbench invokes `$rewind` as a task and produces Xcelium warnings because its return value is ignored.
- `sim/run_x` emits many site-library path warnings unrelated to this RTL; cleaning the simulator environment would make real warnings easier to notice.
- Several obsolete or similarly named RTL/testbench versions make it unclear which design is authoritative. A manifest or archive directory would reduce accidental use of stale implementations.

## 7. Recommended verification additions

1. Add assertions that `sample_tick` occurs only when the core is ready.
2. Check that every accepted sample produces exactly one completion and, in ANC mode, one `y_valid`.
3. Compare identification outputs and every final `shat` coefficient against MATLAB.
4. Run ANC both with MATLAB-loaded coefficients and RTL-learned coefficients.
5. Add zero, impulse, maximum positive, maximum negative, and alternating-sign fixed-point tests.
6. Count saturation events in RTL and compare the counts with MATLAB.
7. Test reset and mode changes while idle and define behavior for requests received while busy.
8. Test legal minimum, default, and odd filter parameters; odd values should either work or fail elaboration clearly.
9. Add protocol assertions and independent AW/W timing tests for the AXI-Lite wrapper.
10. Make the regression return a nonzero result when stream mismatches, missing vectors, unknown values, or timeouts occur.

## 8. Suggested issue resolution order

1. Define and repair the sample transaction interface, including input latching and ready/busy behavior.
2. Implement `id_done` and add timeout/assertion coverage.
3. Separate isolated ANC and end-to-end identification-plus-ANC regressions.
4. Repair AXI-Lite channel handling before integrating the DMA wrapper.
5. Confirm memory inference and timing with synthesis reports.
6. Resolve parameter constraints and MATLAB batch-flow inconsistencies.
