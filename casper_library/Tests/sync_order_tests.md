# Repeated-sync ordering regressions

Run in a configured CASPER/System Generator MATLAB session:

```matlab
addpath(fullfile(getenv('MLIB_DEVEL_PATH'), 'casper_library', 'Tests'));
fft_wideband_real_order_test(9,3,1);
fft_wideband_real_order_test(7,2,2);
fft_wideband_real_order_test(7,3,1);
reorder_sync_test([0 4 2 6 1 5 3 7],0,false);
reorder_sync_test([0 2 4 6 1 3 5 7],0,false);
reorder_sync_test([0 2 4 6 1 3 5 7],0,true);
reorder_sync_test([0 2 4 6 1 3 5 7],1,false);
reorder_sync_test([0 2 4 6 1 3 5 7],1,true);
for where = {'valid', 'gap', 'held'}
  reorder_gap_sync_test([0 4 2 6 1 5 3 7],0,where{1});
  reorder_gap_sync_test([0 2 4 6 1 3 5 7],0,where{1});
  reorder_gap_sync_test([0 2 4 6 1 3 5 7],1,where{1});
end
```

Both tests create and remove temporary models without a board, saved design,
or external test helpers. Assertions propagate errors to the caller.

The FFT test decodes every output channel from a pair of adjacent input
impulses. Amplitudes change between frames and differ between streams to
catch stale/mixed frames and stream swaps. All complete frames must be
naturally ordered, including frames between output sync markers. Every
input sync must produce exactly one output sync at the same data-path
latency across all five cases: per-spectrum, every two spectra, legacy
permutation cadence, sparse, and one-shot. Unlike the earlier diagnostic
harness, per-spectrum sync is a required PASS, not an expected failure.

The reorder test uses integer frame/sample labels and exact comparisons.
Six cases cover one-shot, every vector, every two vectors, missing markers,
legacy permutation cadence, and a new frame phase. Both buffering modes
and enable gaps are exercised. Output sync is qualified by output valid
when enables have gaps. The retiming case checks every complete new-epoch
frame and the marker/data alignment across both epochs.

The gap test places each sync on the cycle just before a vector's first
sample: an idle (en low) cycle, or the previous vector's last valid
sample. CASPER's sync convention allows both. 96659a7b6 (and stock, for
repeated syncs) fails the idle-cycle placement.

Expected totals: 15 `FFT_ORDER_CASE ... PASS` and 30
`REORDER_SYNC_CASE ... PASS` lines, plus three FFT and five reorder test
completion markers, and 18 `REORDER_GAP_SYNC_CASE ... PASS` lines.
These are simulation tests, not FPGA timing/resource or hardware
validation.
