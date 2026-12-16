function [latency, inorder, phase_indices, pipeline_delay_bits, multiple_bits] = coeff_gen_timing( ...
    Coeffs, FFTSize, StepPeriod, coeff_generation, cal_bits, bram_latency, mult_latency, ...
    add_latency, conv_latency, floating_point, osc_coeff_bit_width, n_bits_rotation)
% Validate the coefficient geometry and resolve the generator and sideband latency.
vlen = numel(Coeffs);
if vlen == 0
    error('coeff_gen_init: At least one coefficient is required.');
end

Coeffs = double(Coeffs);
FFTSize = double(FFTSize);
inorder = false;
phase_indices = bit_rev(Coeffs, FFTSize-1);
pipeline_delay_bits = [];
multiple_bits = [];
if vlen == 1
    latency = 0;
    return;
end

address_bits = log2(vlen);
if address_bits ~= fix(address_bits) || StepPeriod < 0 || StepPeriod ~= fix(StepPeriod)
    error('coeff_gen_init: The counter requires a power-of-two coefficient count and a nonnegative integer StepPeriod.');
end

% A pair is stored directly. Larger tables use a regular phase grid.
if vlen > 2
    steps = diff(Coeffs);
    inorder = all(steps == steps(1));
    if inorder
        if Coeffs(1) ~= 0
            error('coeff_gen_init: In order coefficients not starting at 0 not handled.');
        end
        % Reversing a stride of 2^k places k zeroes above the address bits.
        multiple_bits = 1 + log2(steps(1));
    else
        steps = diff(phase_indices);
        if ~all(steps == steps(1))
            error('coeff_gen_init: Coefficients must be regular in order or after bit reversal.');
        end
        if mod(phase_indices(1), vlen) ~= 0
            error('coeff_gen_init: Initial phase offset must be an exact multiple of the number of coefficients.');
        end
        multiple_bits = FFTSize - address_bits - log2(steps(1));
    end
    if steps(1) <= 0 || multiple_bits ~= fix(multiple_bits)
        error('coeff_gen_init: The phase grid must have a positive power-of-two stride.');
    end
end

% cosin delays through address add/mux/convert, ROM and output mux.
add_latency = double(add_latency);
conv_latency = double(conv_latency);
bram_latency = double(bram_latency);
latency = add_latency + conv_latency + bram_latency + 2 + floating_point*conv_latency;
if vlen > 2 && ~inorder && strcmp(coeff_generation, 'on')
    [working_cycle, mux_latency, ~, ~, depth, feasible] = feedback_osc_timing(address_bits, ...
        max(1, double(cal_bits)), bram_latency, mult_latency, add_latency, conv_latency, ...
        osc_coeff_bit_width, n_bits_rotation);
    % A table the oscillator could draw with a shorter ROM latency is a rejected
    % edit, as in feedback_osc, before any caller rewires. Other misfits use a lookup.
    [~, ~, ~, ~, ~, fits] = feedback_osc_timing(address_bits, max(1, double(cal_bits)), 0, ...
        mult_latency, add_latency, conv_latency, osc_coeff_bit_width, n_bits_rotation);
    max_bram_latency = working_cycle - mux_latency;
    if fits && bram_latency > max_bram_latency
        error('coeff_gen_init:InvalidBramLatency', ...
            'The BRAM latency must not exceed %d clocks for this configuration.', max_bram_latency);
    end
    if feasible
        pipeline_delay_bits = depth;
        latency = working_cycle + 1 + floating_point*conv_latency;
    end
end
end
