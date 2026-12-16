function restore = preserve_register_sim_outports(blk, fields)
% Remember the consumers of each named simulation field across a redraw.
ports = get_param(blk, 'PortHandles');
old_inputs = ports.Inport;
parent = get_param(blk, 'Parent');
names = strcat('sim_out_', fields);
legacy = getSimulinkBlockHandle([blk, '/sim_out']);
if numel(ports.Outport) == 1 && legacy ~= -1 && strcmp(get_param(legacy, 'BlockType'), 'Outport')
    % The saved Inport identifies the field served by the unnamed output,
    % even when the first mask edit inserts other fields ahead of it.
    inputs = find_system(blk, 'SearchDepth', 1, 'FollowLinks', 'on', ...
        'LookUnderMasks', 'all', 'BlockType', 'Inport');
    if numel(inputs) == 1
        index = find(strcmp(get_param(inputs{1}, 'Name'), strcat('out_', fields)), 1);
        if ~isempty(index) && getSimulinkBlockHandle([blk, '/', names{index}]) == -1
            set_param(legacy, 'Name', names{index});
        end
    end
end
destinations = cell(size(names));
signal_names = cell(size(names));
for index = 1:numel(names)
    outport = getSimulinkBlockHandle([blk, '/', names{index}]);
    if outport == -1 || ~strcmp(get_param(outport, 'BlockType'), 'Outport')
        continue
    end
    number = str2double(get_param(outport, 'Port'));
    if number > numel(ports.Outport)
        continue
    end
    line = get_param(ports.Outport(number), 'Line');
    if line ~= -1
        destinations{index} = get_param(line, 'DstPortHandle');
        signal_names{index} = get_param(line, 'Name');
    end
end
restore = @restore_connections;

    function restore_connections()
        current_ports = get_param(blk, 'PortHandles');
        removed_inputs = setdiff(old_inputs, current_ports.Inport);
        moved = false(size(names));
        sources = zeros(size(names));
        for field_index = 1:numel(names)
            dst = destinations{field_index};
            dst = setdiff(dst(dst > 0), removed_inputs, 'stable');
            if isempty(dst)
                continue
            end
            port_number = str2double(get_param([blk, '/', names{field_index}], 'Port'));
            src = current_ports.Outport(port_number);
            sources(field_index) = src;
            current_line = get_param(src, 'Line');
            if current_line ~= -1
                dst = setdiff(dst, get_param(current_line, 'DstPortHandle'), 'stable');
            end
            for input = dst(:).'
                % Delete only the branch into this input, leaving other fanout intact.
                current_line = get_param(input, 'Line');
                if current_line ~= -1
                    delete_line(current_line);
                end
                add_line(parent, src, input, 'autorouting', 'on');
                moved(field_index) = true;
            end
        end
        for field_index = find(moved(:)).'
            current_line = get_param(sources(field_index), 'Line');
            set_param(current_line, 'Name', signal_names{field_index});
        end
    end
end
