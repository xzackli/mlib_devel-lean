function spead_unpack_init(block)

function rvname = get_port_name(counter)
    if counter == 1,
        rvname = 'hdr_heap_id';
    elseif counter == 2,
        rvname = 'hdr_heap_size';
    elseif counter == 3,
        rvname = 'hdr_heap_offset';
    elseif counter == 4,
        rvname = 'hdr_pkt_len';
    else
        if bitand(header_direct_mask, header_ids(counter)) == 0,
            rvname = ['hdr', num2str(counter), '_', sprintf('0x%04x', header_ids(counter))];
        else
            rvname = ['hdr', num2str(counter), '_', sprintf('0x%04x_DIR', bitand(header_ids(counter), header_direct_mask - uint64(1)))];
        end
    end
end

set_param(block, 'LinkStatus', 'inactive');

mask_workspace = get_param(block, 'MaskWSVariables');
mask_names = {mask_workspace.Name};
spead_msw = double(mask_workspace(strcmp(mask_names, 'spead_msw')).Value);
spead_lsw = double(mask_workspace(strcmp(mask_names, 'spead_lsw')).Value);
if ~isscalar(spead_msw) || ~isscalar(spead_lsw) || ...
        ~isreal(spead_msw) || ~isreal(spead_lsw) || ...
        spead_msw ~= fix(spead_msw) || spead_lsw ~= fix(spead_lsw) || ...
        spead_msw > 64 || spead_lsw < 1 || spead_msw <= spead_lsw
    error('SPEAD header widths must be integers with 0 < LSw < MSw <= 64.');
end
header_width_bits = spead_msw - spead_lsw;
header_direct_mask = bitshift(uint64(1), header_width_bits - 1);
direct_ids = [uint64([1, 2, 3, 4]), spead_process_header_string(get_param(block, 'header_ids'))];
indirect_ids = spead_process_header_string(get_param(block, 'header_ind_ids'));
if any([direct_ids, indirect_ids] >= header_direct_mask)
    error('SPEAD item IDs must fit below the direct-address bit.');
end
header_ids = [bitor(direct_ids, header_direct_mask), indirect_ids];
num_headers = length(header_ids);
if num_headers < 5
    error('Must have at least compulsory headers and one other header!');
end

% Each Constant uses a value small enough to evaluate exactly as a double.
id_low_width = num2str(min(header_width_bits, 32));
id_high_width = max(header_width_bits - 32, 0);
id_low = bitand(header_ids, uint64(4294967295));
id_high = bitshift(header_ids, -32);

combine_errors = strcmp(get_param(block, 'combine_errors'), 'on');
current_ports = find_system(block, 'SearchDepth', 1, 'LookUnderMasks', 'all', 'BlockType', 'Outport');
header_ports = arrayfun(@get_port_name, 1:num_headers, 'UniformOutput', false);
if combine_errors
    expected_ports = [{'error'}, header_ports];
else
    error_ports = arrayfun(@(n) sprintf('err_hdr%d', n), 1:num_headers, 'UniformOutput', false);
    expected_ports = [{'err_hdr', 'err_pktlen'}, reshape([header_ports; error_ports], 1, [])];
end
if layout_matches(current_ports, 4, expected_ports) && ...
        has_params('header_vslice4', 'nbits', num2str(spead_lsw)) && ...
        has_params('payload_byte_pad', 'n_bits', '3', 'const', '0') && ...
        connected('payload_bytes', 1, 'data_ctr') && ...
        connected('payload_bytes', 2, 'payload_byte_pad') && ...
        connected('check_datalen', 1, 'payload_bytes') && ...
        connected('check_datalen', 2, 'header_delay4') && ...
        ((combine_errors && has_params('err_pktlen_delay', 'latency', '1') && ...
          connected('err_pktlen_delay', 1, 'badpktand') && ...
          connected('error_or', 1, 'err_pktlen_delay')) || ...
         (~combine_errors && connected('err_pktlen', 1, 'badpktand')))
    return
end

num_total_hdrs = num2str(num_headers+1);
total_hdrs_bits = num2str(ceil(log2(num_headers+2)));
set_param([block, '/num_item_pts'], 'const', num2str(num_headers));
set_param([block, '/num_headers'], 'const', num_total_hdrs);
set_param([block, '/num_headers'], 'n_bits', total_hdrs_bits);
set_param([block, '/hdr_ctr'], 'n_bits', total_hdrs_bits);
delay = 1;

showname = 'off';

% A legacy encoded ID can be wrong while the value port's ordinal is right.
id_label = '^(hdr[0-9]+)_0[xX][0-9a-fA-F]+(_DIR)?$';
expected_roles = regexprep(expected_ports, id_label, '$1');
generated_ports = current_ports(cellfun(@(p) str2double(get_param(p, 'Port')) > 4, current_ports));
for b = 1:length(generated_ports)
    port = generated_ports{b};
    delete_block_lines(port);
    port_name = get_param(port, 'Name');
    if any(strcmp(port_name, expected_ports))
        continue
    end
    role_index = find(strcmp(regexprep(port_name, id_label, '$1'), expected_roles), 1);
    if ~isempty(role_index) && getSimulinkBlockHandle([block, '/', expected_ports{role_index}]) == -1
        set_param(port, 'Name', expected_ports{role_index});
    else
        delete_block(port);
    end
end
header_blks = find_system(block, 'SearchDepth', 1, 'LookUnderMasks', 'all', ...
    'RegExp', 'on', 'Name', '^header_.*[0-9]$');
header_blks(strcmp(header_blks, block)) = [];
for b = 1 : length(header_blks),
    blk = header_blks{b};
    delete_block_lines(blk);
    delete_block(blk);
end

% delete some lines that will be remade, possibly from other blocks
err_blks = find_system(block, 'SearchDepth', 1, 'LookUnderMasks', 'all', ...
    'RegExp', 'on', 'Name', '^err');
err_blks(strcmp(err_blks, block)) = [];
for b = 1 : length(err_blks),
    blk = err_blks{b};
    delete_block_lines(blk);
end

% set the size of the error or block
if combine_errors == 1,
    reuse_block(block, 'err_pktlen_delay', 'xbsIndex_r4/Delay', ...
        'showname', showname, 'latency', '1', ...
        'Position', [1580, 150 + ((num_headers+1) * 75), 1600, 170 + ((num_headers+1) * 75)]);
    reuse_block(block, 'error_or', 'xbsIndex_r4/Logical', ...
        'showname', showname, 'logical_function', 'OR', 'latency', '0', ...
        'inputs', num2str(2 + num_headers), ...
        'Position', [1665, 150 + ((num_headers+1) * 75), 1720, 150 + ((num_headers+1) * 75) + ((num_headers+1) * 10)]);
    reuse_block(block, 'eof_out_from', 'built-in/from', ...
        'GotoTag', 'eof_out', 'showname', showname, ...
        'Position', [1665, 220 + ((num_headers+1) * 75), 1720, 234 + ((num_headers+1) * 75)]);
    reuse_block(block, 'error_gate', 'xbsIndex_r4/Logical', ...
        'showname', showname, 'logical_function', 'AND', 'latency', '0', ...
        'inputs', '2', ...
        'Position', [1760, 150 + ((num_headers+1) * 75), 1800, 190 + ((num_headers+1) * 75)]);
    reuse_block(block, 'error', 'built-in/outport', ...
        'showname', 'on', 'Port', '5', ...
        'Position', [1840, 1143, 1880, 1157]);
    add_line(block, 'badpktand/1', 'err_pktlen_delay/1', 'autorouting', 'on');
    add_line(block, 'err_pktlen_delay/1', 'error_or/1', 'autorouting', 'on');
    add_line(block, 'hdr_chk/1', 'error_or/2', 'autorouting', 'on');
    add_line(block, 'error_or/1', 'error_gate/1', 'autorouting', 'on');
    add_line(block, 'eof_out_from/1', 'error_gate/2', 'autorouting', 'on');
    add_line(block, 'error_gate/1', 'error/1', 'autorouting', 'on');
else
    try delete_block([block, '/error_or']); catch eid, end
    try delete_block([block, '/error_gate']); catch eid, end
    try delete_block([block, '/err_pktlen_delay']); catch eid, end
    reuse_block(block, 'err_hdr', 'built-in/outport', ...
        'showname', 'on', 'Port', '5', ...
        'Position', [1755, 1103, 1785, 1123]);
    reuse_block(block, 'err_pktlen', 'built-in/outport', ...
        'showname', 'on', 'Port', '6', ...
        'Position', [1755, 1143, 1785, 1157]);
    add_line(block, 'badpktand/1', 'err_pktlen/1', 'autorouting', 'on');
    add_line(block, 'hdr_chk/1', 'err_hdr/1', 'autorouting', 'on');
end

% draw the blocks
for ctr = 1 : num_headers,
    this_ctr = num2str(ctr);
    name_from = ['header_from', this_ctr];
    name_reg = ['header_reg', this_ctr];
    name_delay = ['header_delay', this_ctr];
    name_slice = ['header_slice', this_ctr];
    name_slice2 = ['header_vslice', this_ctr];
    name_relational = ['header_rel', this_ctr];
    name_error = ['err_hdr', this_ctr];
    name_constant = ['header_const', this_ctr];
    name_out = get_port_name(ctr);
    row_y = 70 + (ctr * 75);
    row_x = 1500 - (ctr * 50);
    reuse_block(block, name_from, 'built-in/from', ...
        'GotoTag', 'hdr_word_change', 'showname', showname, ...
        'Position', [row_x, row_y + 25, row_x + 10, row_y + 38]);
    reuse_block(block, name_constant, 'xbsIndex_r4/Constant', ...
        'showname', showname, 'const', sprintf('%u', id_low(ctr)), ...
        'arith_type', 'Unsigned', 'bin_pt', '0', ...
        'n_bits', id_low_width, ...
        'Position', [row_x + 50, row_y + 50, row_x + 100, row_y + 60]);
    if id_high_width > 0
        reuse_block(block, ['header_const_hi', this_ctr], 'xbsIndex_r4/Constant', ...
            'showname', showname, 'const', sprintf('%u', id_high(ctr)), ...
            'arith_type', 'Unsigned', 'bin_pt', '0', 'n_bits', num2str(id_high_width), ...
            'Position', [row_x-65, row_y-20, row_x-15, row_y-6]);
        reuse_block(block, ['header_id_cat', this_ctr], 'xbsIndex_r4/Concat', ...
            'showname', showname, 'num_inputs', '2', ...
            'Position', [row_x+55, row_y-25, row_x+70, row_y-5]);
    end
    reuse_block(block, name_reg, 'xbsIndex_r4/Register', ...
        'showname', showname, 'en', 'on', ...
        'Position', [row_x + 50, row_y, row_x + 100, row_y + 40]);
    reuse_block(block, name_delay, 'xbsIndex_r4/Delay', ...
        'reg_retiming', 'on', ...
        'showname', showname, 'Latency', num2str(delay+1), ...
        'Position', [row_x + 210, row_y, row_x + 230, row_y + 20]);
    reuse_block(block, name_slice2, 'xbsIndex_r4/Slice', ...
        'showname', showname, 'nbits', num2str(spead_lsw), ...
        'mode', 'Lower Bit Location + Width', ...
        'bit0', '0', ...
        'Position', [row_x + 150, row_y, row_x + 180, row_y + 20]);
    reuse_block(block, name_slice, 'xbsIndex_r4/Slice', ...
        'showname', showname, 'nbits', 'spead_msw - spead_lsw', ...
        'mode', 'Upper Bit Location + Width', ...
        'bit1', '0', ...
        'Position', [row_x + 150, row_y + 25, row_x + 180, row_y + 45]);
    reuse_block(block, name_relational, 'xbsIndex_r4/Relational', ...
        'showname', showname, 'Latency', num2str(delay), ...
        'mode', 'a!=b', ...
        'Position', [row_x + 210, row_y + 28, row_x + 230, row_y + 48]);
    if combine_errors
        outportnum = 5 + ctr;
    else
        outportnum = 5 + 2*ctr;
    end
    port_handle = getSimulinkBlockHandle([block, '/', name_out]);
    port_number = num2str(outportnum);
    if port_handle == -1
        add_block('built-in/outport', [block, '/', name_out], ...
            'showname', 'on', 'Port', port_number, ...
            'Position', [1755, row_y+3, 1785, row_y + 17]);
    elseif ~strcmp(get_param(port_handle, 'Port'), port_number)
        set_param(port_handle, 'Port', port_number);
    end
    if ~combine_errors
        reuse_block(block, name_error, 'built-in/outport', ...
            'showname', 'on', 'Port', num2str(outportnum + 1), ...
            'Position', [1755, row_y+33, 1785, row_y + 47]);
    end
end

% connect them
for ctr = 1 : num_headers,
    this_ctr = num2str(ctr);
    name_from = ['header_from', this_ctr];
    name_reg = ['header_reg', this_ctr];
    name_delay = ['header_delay', this_ctr];
    name_slice = ['header_slice', this_ctr];
    name_slice2 = ['header_vslice', this_ctr];
    name_relational = ['header_rel', this_ctr];
    name_error = ['err_hdr', this_ctr];
    name_constant = ['header_const', this_ctr];
    name_out = get_port_name(ctr);
    if ctr == num_headers,
        add_line(block, ['from_gbe_data',  '/1'], [name_reg, '/1'], 'autorouting', 'on');
    else
        last_reg = ['header_reg', num2str(ctr+1)];
        add_line(block, [last_reg,  '/1'], [name_reg, '/1'], 'autorouting', 'on');
    end
    if ctr == 1,
        add_line(block, [name_reg, '/1'], 'reg_hdr_one/1', 'autorouting', 'on');
    end
    add_line(block, [name_from,  '/1'], [name_reg, '/2'], 'autorouting', 'on');
    add_line(block, [name_reg, '/1'], [name_slice, '/1'], 'autorouting', 'on');
    add_line(block, [name_reg, '/1'], [name_slice2, '/1'], 'autorouting', 'on');
    add_line(block, [name_slice, '/1'], [name_relational, '/1'], 'autorouting', 'on');
    add_line(block, [name_slice2, '/1'], [name_delay, '/1'], 'autorouting', 'on');
    id_source = name_constant;
    if id_high_width > 0
        id_source = ['header_id_cat', this_ctr];
        add_line(block, ['header_const_hi', this_ctr, '/1'], [id_source, '/1'], 'autorouting', 'on');
        add_line(block, [name_constant, '/1'], [id_source, '/2'], 'autorouting', 'on');
    end
    add_line(block, [id_source, '/1'], [name_relational, '/2'], 'autorouting', 'on');
    add_line(block, [name_delay, '/1'], [name_out, '/1'], 'autorouting', 'on');
    if combine_errors == 1,
        add_line(block, [name_relational, '/1'], ['error_or/', num2str(ctr+2)], 'autorouting', 'on');
    else
        add_line(block, [name_relational, '/1'], [name_error, '/1'], 'autorouting', 'on');
    end
    ph = get_param([block, '/', name_delay], 'PortHandles');
    set_param(ph.Outport(1), 'name', name_out);
    ph = get_param([block, '/', name_slice], 'PortHandles');
    set_param(ph.Outport(1), 'name', ['spid', this_ctr]);
    ph = get_param([block, '/', name_relational], 'PortHandles');
    set_param(ph.Outport(1), 'name', ['err', this_ctr]);
    ph = get_param([block, '/', id_source], 'PortHandles');
    set_param(ph.Outport(1), 'name', ['exp', this_ctr]);
end
% Appending three zero bits converts words to bytes without truncating
% either operand or inserting latency on the length-check path.
delete_block_lines([block, '/payload_bytes']);
ph = get_param([block, '/check_datalen'], 'PortHandles');
line = get_param(ph.Inport(1), 'Line');
if line ~= -1
    delete_line(line);
end
reuse_block(block, 'payload_byte_pad', 'xbsIndex_r4/Constant', ...
    'arith_type', 'Unsigned', 'bin_pt', '0', 'const', '0', 'n_bits', '3', ...
    'Position', [140, 705, 195, 725]);
reuse_block(block, 'payload_bytes', 'xbsIndex_r4/Concat', ...
    'num_inputs', '2', 'Position', [220, 651, 250, 713]);
add_line(block, 'data_ctr/1', 'payload_bytes/1', 'autorouting', 'on');
add_line(block, 'payload_byte_pad/1', 'payload_bytes/2', 'autorouting', 'on');
add_line(block, 'payload_bytes/1', 'check_datalen/1', 'autorouting', 'on');
add_line(block, 'header_delay4/1', 'check_datalen/2', 'autorouting', 'on');

clean_blocks(block);

function match = layout_matches(ports, fixed_ports, names)
    numbers = cellfun(@(p) str2double(get_param(p, 'Port')), ports);
    [numbers, order] = sort(numbers);
    actual_names = cellfun(@(p) get_param(p, 'Name'), ...
        ports(order(fixed_ports+1:end)), 'UniformOutput', false);
    match = isequal(numbers(:).', 1:(fixed_ports + numel(names))) && ...
        isequal(actual_names(:), names(:));
    if ~match
        return
    end
    for item = 1:num_headers
        suffix = num2str(item);
        match = has_params(['header_const', suffix], ...
            'const', sprintf('%u', id_low(item)), 'n_bits', id_low_width, ...
            'arith_type', 'Unsigned', 'bin_pt', '0');
        id_source = ['header_const', suffix];
        if match && id_high_width > 0
            id_source = ['header_id_cat', suffix];
            match = has_params(['header_const_hi', suffix], ...
                'const', sprintf('%u', id_high(item)), 'n_bits', num2str(id_high_width), ...
                'arith_type', 'Unsigned', 'bin_pt', '0') && ...
                connected(['header_id_cat', suffix], 1, ['header_const_hi', suffix]) && ...
                connected(['header_id_cat', suffix], 2, ['header_const', suffix]);
        elseif match
            match = getSimulinkBlockHandle([block, '/header_id_cat', suffix]) == -1;
        end
        match = match && connected(['header_rel', suffix], 2, id_source);
        if ~match
            return
        end
    end
end

function match = has_params(name, varargin)
    handle = getSimulinkBlockHandle([block, '/', name]);
    match = handle ~= -1;
    for k = 1:2:numel(varargin)
        match = match && strcmp(get_param(handle, varargin{k}), varargin{k+1});
    end
end

function match = connected(destination, port, source)
    dst = getSimulinkBlockHandle([block, '/', destination]);
    src = getSimulinkBlockHandle([block, '/', source]);
    match = false;
    if dst ~= -1 && src ~= -1
        connections = get_param(dst, 'PortConnectivity');
        match = numel(connections) >= port && isequal(connections(port).SrcBlock, src);
    end
end

end