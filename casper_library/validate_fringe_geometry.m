function [n_input, fft_len, fft_cycle_bits, stages] = validate_fringe_geometry(type, n_input, fft_len, fft_cycle_bits, stages)
% Shared by mask redraw and the updater while the saved instance is wired.
classes = {'numeric', 'logical'};
positive = {'scalar', 'real', 'finite', 'integer', 'positive'};
if islogical(n_input), n_input = double(n_input); end
if islogical(fft_len), fft_len = double(fft_len); end
validateattributes(n_input, classes(1), [positive {'<=', flintmax}], type, 'n_input');
validateattributes(fft_len, classes(1), [positive {'<=', flintmax}], type, 'fft_len');
validateattributes(fft_cycle_bits, classes, positive, type, 'fft_cycle_bits');
n_input = double(n_input);
fft_len = double(fft_len);
fft_cycle_bits = double(fft_cycle_bits);
[fft_fraction, ~] = log2(fft_len);
[lane_fraction, ~] = log2(n_input);
if strcmp(type, 'finedelay_fstop_prog_cordic')
    validateattributes(stages, classes, positive, type, 'stages');
    stages = double(stages);
    if n_input ~= 2 || fft_len < 4 || fft_fraction ~= 0.5
        error('casper:fringeGeometry', 'CORDIC phase blocks require two lanes and a power-of-two FFT length of at least four.');
    end
elseif fft_fraction ~= 0.5 || lane_fraction ~= 0.5 || fft_len <= n_input
    error('casper:fringeGeometry', 'FFT length and lane count must be powers of two, with at least two samples per lane.');
end
end
