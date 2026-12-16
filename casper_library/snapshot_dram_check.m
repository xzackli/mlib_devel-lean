function [sample_width, nsamples] = snapshot_dram_check(nsamples, data_width)
% DRAM stores two logical samples per address, with a 31-bit size limit.
sample_width = 64;
pair_bytes = 2 * sample_width / 8;
max_nsamples = 31 - log2(pair_bytes);
% add_gen's address slice has (nsamples - 1) - burst_size bits, with burst_size = 1.
if islogical(nsamples), nsamples = double(nsamples); end
validateattributes(nsamples, {'numeric'}, ...
    {'scalar', 'real', 'finite', 'integer', '>=', 3, '<=', max_nsamples}, ...
    'Snapshot DRAM', 'nsamples');
nsamples = double(nsamples);
validateattributes(data_width, {'numeric', 'logical'}, {'scalar', 'real'}, ...
    'Snapshot DRAM', 'data_width');
if double(data_width) ~= sample_width
    error('Snapshot DRAM data_width must be %d bits.', sample_width);
end
end
