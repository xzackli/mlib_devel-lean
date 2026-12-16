function spead_pack_init(block)

function rvname = get_port_name(counter)
    if counter == 1,
        rvname = 'hdr_heap_id';
    elseif counter == 2,
        rvname = 'hdr_heap_size';
    elseif counter == 3,
        rvname = 'hdr_heap_offset';
    elseif counter == 4,
        rvname = 'hdr_pkt_len_words';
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

bytes_per_word = mask_workspace(strcmp(mask_names, 'bytes_per_word')).Value;
if ~isnumeric(bytes_per_word) || ~isscalar(bytes_per_word) || ...
        ~isreal(bytes_per_word) || ~isfinite(bytes_per_word) || ...
        bytes_per_word < 1 || bytes_per_word >= 2^63 || fix(bytes_per_word) ~= bytes_per_word
    error('Bytes per word must be a positive integral power of two.');
end
word_bytes = uint64(bytes_per_word);
padbits = log2(double(word_bytes));
if bitand(word_bytes, word_bytes - uint64(1)) ~= 0 || padbits >= spead_lsw
    error('Bytes per word must be a power of two that fits the SPEAD length field.');
end

current_ports = find_system(block, 'SearchDepth', 1, 'LookUnderMasks', 'all', 'BlockType', 'Inport');
expected_ports = arrayfun(@get_port_name, 1:num_headers, 'UniformOutput', false);
if layout_matches(current_ports, 3, expected_ports) && ...
        has_params('header_4cast4', 'latency', '0', 'pipeline', 'off', ...
            'n_bits', num2str(spead_lsw - padbits)) && ...
        has_params('header_assert1', 'n_bits', num2str(spead_msw)) && ...
        connected('header_4cast4', 1, 'header_from4') && ...
        ((padbits == 0 && connected('header_cat4', 2, 'header_4cast4')) || ...
         (padbits > 0 && has_params('header_4const4', 'n_bits', num2str(padbits), 'const', '0') && ...
          connected('header_4cat4', 1, 'header_4cast4') && ...
          connected('header_4cat4', 2, 'header_4const4') && ...
          connected('header_cat4', 2, 'header_4cat4'))) && ...
        connected('mainmux', 3 + num_headers, 'assert_data')
    return
end

num_total_hdrs = num2str(num_headers+1);
total_hdrs_bits = num2str(ceil(log2(num_headers+2)));
set_param([block, '/num_item_pts'], 'const', num2str(num_headers));
set_param([block, '/num_headers'], 'const', num_total_hdrs);
set_param([block, '/num_headers'], 'n_bits', total_hdrs_bits);
set_param([block, '/hdr_ctr'], 'cnt_to', num_total_hdrs, 'n_bits', total_hdrs_bits);
set_param([block, '/delay_data'], 'latency', num_total_hdrs, 'reg_retiming', 'on');
set_param([block, '/delay_valid'], 'latency', num_total_hdrs, 'reg_retiming', 'on');

% A legacy encoded ID can be wrong while the value port's ordinal is right.
id_label = '^(hdr[0-9]+)_0[xX][0-9a-fA-F]+(_DIR)?$';
expected_roles = regexprep(expected_ports, id_label, '$1');
generated_ports = current_ports(cellfun(@(p) str2double(get_param(p, 'Port')) > 3, current_ports));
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
    'RegExp', 'on', 'Name', '^(hdra_|hdrd_|header_).*[0-9]$');
header_blks(strcmp(header_blks, block)) = [];
for b = 1 : length(header_blks),
    blk = header_blks{b};
    delete_block_lines(blk);
    delete_block(blk);
end

% set the size of the output mux
set_param([block, '/mainmux'], 'inputs', num2str(2 + num_headers));
ph = get_param([block, '/', 'assert_data'], 'PortHandles');
line = get_param(ph.Outport(1), 'Line');
if line > -1,
    delete_line(line);
end

% draw the blocks
showname = 'off';
for ctr = 1 : num_headers,
    this_ctr = num2str(ctr);
    name_in = get_port_name(ctr);
    name_assert_in = ['hdra_', this_ctr];
    name_delay_in = ['hdrd_', this_ctr];
    name_to = ['header_to', this_ctr];
    name_constant = ['header_const', this_ctr];
    name_from = ['header_from', this_ctr];
    name_concat = ['header_cat', this_ctr];
    name_assert_id = ['header_assert', this_ctr];
    row_y = 150 + (ctr * 30);
    row_x = 20;
    port_handle = getSimulinkBlockHandle([block, '/', name_in]);
    port_number = num2str(3 + ctr);
    if port_handle == -1
        add_block('built-in/inport', [block, '/', name_in], ...
            'showname', 'on', 'Port', port_number, ...
            'Position', [row_x, row_y, row_x + 30, row_y + 14]);
    elseif ~strcmp(get_param(port_handle, 'Port'), port_number)
        set_param(port_handle, 'Port', port_number);
    end
    reuse_block(block, name_assert_in, 'xbsIndex_r4/Assert', ...
        'showname', showname, 'assert_type', 'on', ...
        'type_source', 'Explicitly', 'arith_type', 'Unsigned', ...
        'bin_pt', '0', 'gui_display_data_type', 'Fixed-point', ...
        'n_bits', 'spead_lsw', ...
        'Position', [row_x + 50, row_y, row_x + 80, row_y + 14]);
%     reuse_block(block, name_delay_in, 'xbsIndex_r4/Delay', ...
%         'reg_retiming', 'on', ...
%         'showname', 'on', 'latency', num2str(num_headers + 1), ...
%         'Position', [row_x + 100, row_y, row_x + 120, row_y + 14]);
    reuse_block(block, name_delay_in, 'xbsIndex_r4/Delay', ...
        'reg_retiming', 'on', ...
        'showname', 'on', 'latency', num2str(ctr + 1), ...
        'Position', [row_x + 100, row_y, row_x + 120, row_y + 14]);
    reuse_block(block, name_to, 'built-in/goto', ...
        'GotoTag', ['hdr_', this_ctr], 'showname', showname, ...
        'Position', [row_x + 140, row_y, row_x + 160, row_y + 14]);
    row_y = 150 + (ctr * 75);
    row_x = 1340;
    reuse_block(block, name_constant, 'xbsIndex_r4/Constant', ...
        'showname', showname, 'const', sprintf('%u', id_low(ctr)), ...
        'arith_type', 'Unsigned', 'bin_pt', '0', ...
        'n_bits', id_low_width, ...
        'Position', [row_x, row_y, row_x + 50, row_y + 14]);
    if id_high_width > 0
        reuse_block(block, ['header_const_hi', this_ctr], 'xbsIndex_r4/Constant', ...
            'showname', showname, 'const', sprintf('%u', id_high(ctr)), ...
            'arith_type', 'Unsigned', 'bin_pt', '0', 'n_bits', num2str(id_high_width), ...
            'Position', [row_x-65, row_y-20, row_x-15, row_y-6]);
        reuse_block(block, ['header_id_cat', this_ctr], 'xbsIndex_r4/Concat', ...
            'showname', showname, 'num_inputs', '2', ...
            'Position', [row_x+55, row_y-25, row_x+70, row_y-5]);
    end
    % the pkt len is a special case, we need to convert it to bytes
    if ctr == 4,
        name_cast = ['header_4cast', this_ctr];
        name_concat2 = ['header_4cat', this_ctr];
        name_const2 = ['header_4const', this_ctr];
        reuse_block(block, name_from, 'built-in/from', ...
            'GotoTag', ['hdr_', this_ctr], 'showname', showname, ...
            'Position', [row_x - 145, row_y + 25, row_x - 95, row_y + 39]);
        reuse_block(block, name_cast, 'xbsIndex_r4/Convert', ...
            'showname', showname, 'arith_type', 'Unsigned', ...
            'n_bits', num2str(spead_lsw - padbits), ...
            'bin_pt', '0', 'pipeline', 'off', 'latency', '0', ...
            'Position', [row_x - 75, row_y + 25, row_x - 25, row_y + 39]);
        if padbits > 0
            reuse_block(block, name_const2, 'xbsIndex_r4/Constant', ...
                'showname', showname, 'const', '0', ...
                'arith_type', 'Unsigned', 'bin_pt', '0', ...
                'n_bits', num2str(padbits), ...
                'Position', [row_x - 75, row_y + 25 + 14 + 5, row_x - 25, row_y + 25 + 14 + 5 + 14]);
            reuse_block(block, name_concat2, 'xbsIndex_r4/Concat', ...
                'showname', showname, ...
                'Position', [row_x, row_y + 25, row_x + 50, row_y + 39 + 14]);
        end
    else
        reuse_block(block, name_from, 'built-in/from', ...
            'GotoTag', ['hdr_', this_ctr], 'showname', showname, ...
            'Position', [row_x, row_y + 25, row_x + 50, row_y + 39]);
    end
    reuse_block(block, name_concat, 'xbsIndex_r4/Concat', ...
            'showname', showname, ...
            'Position', [row_x + 75, row_y, row_x + 115, row_y + 40]);
    reuse_block(block, name_assert_id, 'xbsIndex_r4/Assert', ...
        'showname', showname, 'assert_type', 'on', ...
        'type_source', 'Explicitly', 'arith_type', 'Unsigned', ...
        'bin_pt', '0', 'gui_display_data_type', 'Fixed-point', ...
        'n_bits', num2str(spead_msw), ...
        'Position', [row_x + 130, row_y, row_x + 160, row_y + 14]);
end

% connect them
for ctr = 1 : num_headers,
    this_ctr = num2str(ctr);
    name_in = get_port_name(ctr);
    name_assert_in = ['hdra_', this_ctr];
    name_delay_in = ['hdrd_', this_ctr];
    name_to = ['header_to', this_ctr];
    name_constant = ['header_const', this_ctr];
    name_from = ['header_from', this_ctr];
    name_concat = ['header_cat', this_ctr];
    name_assert_id = ['header_assert', this_ctr];
    add_line(block, [name_in,  '/1'], [name_assert_in, '/1'], 'autorouting', 'on');
    add_line(block, [name_assert_in,  '/1'], [name_delay_in, '/1'], 'autorouting', 'on');
    add_line(block, [name_delay_in,  '/1'], [name_to, '/1'], 'autorouting', 'on');
    id_source = name_constant;
    if id_high_width > 0
        id_source = ['header_id_cat', this_ctr];
        add_line(block, ['header_const_hi', this_ctr, '/1'], [id_source, '/1'], 'autorouting', 'on');
        add_line(block, [name_constant, '/1'], [id_source, '/2'], 'autorouting', 'on');
    end
    add_line(block, [id_source, '/1'], [name_concat, '/1'], 'autorouting', 'on');
    if ctr == 4,
        name_cast = ['header_4cast', this_ctr];
        name_concat2 = ['header_4cat', this_ctr];
        name_const2 = ['header_4const', this_ctr];
        add_line(block, [name_from,  '/1'], [name_cast, '/1'], 'autorouting', 'on');
        if padbits > 0
            add_line(block, [name_cast,  '/1'], [name_concat2, '/1'], 'autorouting', 'on');
            add_line(block, [name_const2,  '/1'], [name_concat2, '/2'], 'autorouting', 'on');
            add_line(block, [name_concat2,  '/1'], [name_concat, '/2'], 'autorouting', 'on');
        else
            add_line(block, [name_cast, '/1'], [name_concat, '/2'], 'autorouting', 'on');
        end
    else
        add_line(block, [name_from,  '/1'], [name_concat, '/2'], 'autorouting', 'on');
    end
    add_line(block, [name_concat,  '/1'], [name_assert_id, '/1'], 'autorouting', 'on');
    add_line(block, [name_assert_id,  '/1'], ['mainmux/', num2str(ctr+2)], 'autorouting', 'on');
    ph = get_param([block, '/', name_assert_in], 'PortHandles');
    set_param(ph.Outport(1), 'name', name_in);
    ph = get_param([block, '/', id_source], 'PortHandles');
    set_param(ph.Outport(1), 'name', ['spid', this_ctr]);
end

add_line(block, 'assert_data/1', ['mainmux/', num2str(3 + num_headers)], 'autorouting', 'on');
ph = get_param([block, '/', 'assert_data'], 'PortHandles');
set_param(ph.Outport(1), 'name', 'pkt_data');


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
        match = match && connected(['header_cat', suffix], 1, id_source);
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
