function [depth, latency] = validate_delay_bram(depth, latency)
% Validate and normalize the fixed BRAM delay geometry before drawing.
if islogical(depth), depth = double(depth); end
validateattributes(depth, {'numeric'}, ...
    {'scalar', 'real', 'finite', 'integer', 'nonnegative', '<=', flintmax}, 'delay_bram_init', 'DelayLen');
depth = double(depth);
if depth == 0
    return;
end

address_count = delay_bram_address_count(depth, latency);
if islogical(latency), latency = double(latency); end
validateattributes(latency, {'numeric'}, ...
    {'scalar', 'real', 'finite', 'integer', 'positive', '<=', flintmax}, 'delay_bram_init', 'bram_latency');
latency = double(latency);
% The address ring must contain at least two distinct addresses.
if address_count == 0
    error('delay_bram_init: delay value (%.0f) must exceed BRAM latency (%.0f) by at least two clocks.', depth, latency);
end
end
