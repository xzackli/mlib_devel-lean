function fir_column_inputs(blk, n_inputs, bus_input, folded, async_ops)
% Match dec_fir_async's forward lanes, optional reverse lanes and final DV.
if bus_input
    names = {'dbus_in'};
    positions = {[0 30 30 46]};
    if folded
        names{2} = 'dbus_back_in';
        positions{2} = [0 500 30 516];
    end
else
    count = 2*n_inputs*(1 + double(folded));
    names = cell(1, count);
    positions = cell(1, count);
    for i = 1:n_inputs
        y = 80*i;
        names{2*i-1} = sprintf('real%d', i);
        names{2*i} = sprintf('imag%d', i);
        positions{2*i-1} = [30 y 60 y+15];
        positions{2*i} = [30 y+30 60 y+45];
        if folded
            j = 2*n_inputs + 2*i;
            y = y + 100*n_inputs;
            names{j-1} = sprintf('real_back%d', i);
            names{j} = sprintf('imag_back%d', i);
            positions{j-1} = [30 y 60 y+15];
            positions{j} = [30 y+30 60 y+45];
        end
    end
end
if async_ops
    names{end+1} = 'dv';
    positions{end+1} = [0 0 30 16];
end

% Removing obsolete ports later can shift a retained DV into the data lanes.
existing = find_system(blk, 'LookUnderMasks', 'all', 'SearchDepth', 1, 'BlockType', 'Inport');
for i = 1:numel(existing)
    if ~any(strcmp(get_param(existing{i}, 'Name'), names))
        delete_block(existing{i});
    end
end
for i = 1:numel(names)
    reuse_block(blk, names{i}, 'built-in/inport', 'Position', positions{i}, 'Port', num2str(i));
end
end
