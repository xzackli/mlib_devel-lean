function [match, state_args] = same_bram_delay_state(blk, timing, varargin)
% Keep an exact timing comparison alongside the usual redraw state hash.
state_args = [varargin, {'exact_bram_timing', timing}];
match = same_state(blk, state_args{:});
if match
    data = get_param(blk, 'UserData');
    match = isfield(data, 'parameters') && isfield(data.parameters, 'exact_bram_timing') && ...
        isequal(data.parameters.exact_bram_timing, timing);
end
end
