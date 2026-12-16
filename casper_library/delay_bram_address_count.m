function [address_count, bram_latency] = delay_bram_address_count(delay_len, bram_latency)
% Return zero when a read-before-write BRAM cannot implement the delay.
if islogical(bram_latency), bram_latency = double(bram_latency); end
validateattributes(bram_latency, {'numeric'}, {'scalar', 'real', 'finite', 'integer', 'nonnegative'}, ...
    mfilename, 'bram_latency');
bram_latency = double(bram_latency);
address_count = double(delay_len) - bram_latency;
% The RAM read takes at least one clock and the counter needs two addresses.
if bram_latency < 1 || address_count < 2
  address_count = 0;
end
end
