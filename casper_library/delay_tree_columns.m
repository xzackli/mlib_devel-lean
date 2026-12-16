function [num_cols, fanout, bfac] = delay_tree_columns(blk, fanout, bfac)
% Check the requested geometry against the register driving the saved tree.
num_cols = [];
% Validate input fields before converting them for integer division.
validateattributes(fanout, {'numeric'}, {'scalar', 'real', 'finite', 'integer', '<=', flintmax}, 'delay_tree_init', 'fanout');
validateattributes(bfac, {'numeric'}, {'scalar', 'real', 'finite', 'integer', '<=', flintmax}, 'delay_tree_init', 'bfac');
fanout = double(fanout);
bfac = double(bfac);

if (fanout < 1),
    errordlg('Invalid fanout. Should be greater than zero.');
    return
end

if (bfac < 2),
    errordlg('Invalid branching factor. Should be greater than one.');
    return
end

if (bfac > fanout),
    errordlg('Branching factor cannot exceed fanout.');
    return
end

% Calculate number of columns.

if (bfac == 2),
    num_cols = nextpow2(fanout);
else
    % Repeated ceiling division finds the covering depth without
    % multiplying capacities or rounding ratios of logarithms.
    remaining = uint64(fanout);
    num_cols = 0;
    while remaining > 1
        remaining = idivide(remaining - uint64(1), uint64(bfac), 'floor') + uint64(1);
        num_cols = num_cols + 1;
    end

    ports = get_param(blk, 'PortHandles');
    if numel(ports.Outport) == fanout
        old_depth = saved_tree_depth(blk);
        if old_depth > num_cols + 1
            warning('casper:delayTreeLatency', ...
                '%s: the regenerated delay tree has %d clocks of latency, formerly %d. Review any external latency compensation.', ...
                blk, num_cols + 1, old_depth);
        end
    end
end
end

function depth = saved_tree_depth(blk)
% Output one is driven by row one of the last drawn register column.
depth = 0;
out = find_system(blk, 'SearchDepth', 1, 'LookUnderMasks', 'all', ...
    'FollowLinks', 'on', 'BlockType', 'Outport', 'Port', '1');
if isempty(out)
    return;
end
lines = get_param(out{1}, 'LineHandles');
if lines.Inport == -1
    return;
end
driver = get_param(lines.Inport, 'SrcBlockHandle');
if driver ~= -1
    column = regexp(get_param(driver, 'Name'), '^delay_c([0-9]+)_r1$', 'tokens', 'once');
    if ~isempty(column)
        depth = str2double(column{1});
    end
end
end
