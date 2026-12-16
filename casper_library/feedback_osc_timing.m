function [working_cycle, mux_latency, working_vals_latency, add_latency, ...
    pipeline_delay_bits, feasible] = feedback_osc_timing(phase_steps_bits, cal_bits, ...
    bram_latency, mult_latency, add_latency, conv_latency, n_bits, n_bits_rotation)
% Use the same schedule for the oscillator and its callers.
bram_latency = double(bram_latency);
mult_latency = double(mult_latency);
add_latency = double(add_latency);
conv_latency = double(conv_latency);
cal_bits = double(cal_bits);
mux_latency = 2;
working_vals_latency = 2;
working_cycle = 2 + working_vals_latency + mult_latency + add_latency + conv_latency + mux_latency;
pipeline_delay_bits = ceil(log2(working_cycle));
if pipeline_delay_bits + cal_bits >= phase_steps_bits
    mux_latency = 1;
    working_vals_latency = 1;
    add_latency = 1;
    working_cycle = 2 + working_vals_latency + mult_latency + add_latency + conv_latency + mux_latency;
    pipeline_delay_bits = ceil(log2(working_cycle));
end
% A zero width makes the child a portless placeholder. The reference word
% also needs to fit two signed components into one uint64.
feasible = n_bits > 0 && n_bits <= 32 && n_bits_rotation > 0 && ...
    pipeline_delay_bits + cal_bits < phase_steps_bits && ...
    working_cycle - bram_latency - mux_latency >= 0;
end
