function test_fir_async_redraw()
% Exercise retained inports and zero-cycle arithmetic in an unsaved VMC model.
load_system('casper_library_downconverter');
load_system('casper_library_misc');
mdl = get_param(new_system(), 'Name');
cleanup = onCleanup(@() close_system(mdl, 0));

for floating = [false true]
    tree = sprintf('%s/tree%d', mdl, floating);
    add_block('casper_library_misc/adder_tree', tree);
    for latency = [0 2 0]
        adder_tree_init(tree, 'n_inputs', 3, 'floating_point', floating, ...
            'dvalid_en', true, 'csp_latency', uint8(latency));
        check_inputs(tree, {'dv_in', 'sync', 'din1', 'din2', 'din3'});
        check_enable(tree, 'addr1', 2, latency > 0);
        check_enable(tree, 'addr3', 2, latency > 0);
        check_enable(tree, 'dly2', 1, latency > 0);
        if latency == 0
            check_source([tree '/sync_out'], 1, 'sync');
            check_source([tree '/dv_term'], 1, 'dv_in');
        else
            check_enable(tree, 'sync_delay', 1, true);
            assert(getSimulinkBlockHandle([tree '/dv_term']) == -1);
        end
    end
    adder_tree_init(tree, 'n_inputs', 1, 'floating_point', floating, ...
        'dvalid_en', true, 'csp_latency', 2);
    check_inputs(tree, {'dv_in', 'sync', 'din1'});
    check_source([tree '/dv_term'], 1, 'dv_in');
    check_source([tree '/sync_out'], 1, 'sync');
end

modes = {'off', 'on'};
for folded = [false true]
    tap = sprintf('%s/tap%d', mdl, folded);
    add_block('casper_library_downconverter/fir_tap_async', tap);
    set_param(tap, 'LinkStatus', 'none', 'dbl', modes{1+folded}, 'async', 'on', ...
        'coeff_bit_width', '8', 'coeff_bin_pt', '3', 'add_latency', '0', 'mult_latency', '0');
    for pair = [0 0; 2 0; 0 3; 2 3; 0 0]'
        set_param(tap, 'add_latency', num2str(pair(1)), 'mult_latency', num2str(pair(2)));
        check_tap(tap, folded, true, pair(1), pair(2));
    end
    set_param(tap, 'async', 'off', 'add_latency', '2', 'mult_latency', '3');
    check_tap(tap, folded, false, 2, 3);

    % Two columns keep the inner and outer reductions active in both modes.
    fir = sprintf('%s/fir%d', mdl, folded);
    coeff = [1 2 3 4];
    scalar = {'real1', 'imag1', 'real2', 'imag2'};
    packed = {'dbus_in'};
    if folded
        coeff = [coeff fliplr(coeff)];
        scalar = [scalar {'real_back1', 'imag_back1', 'real_back2', 'imag_back2'}];
        packed{2} = 'dbus_back_in';
    end
    add_block('casper_library_downconverter/dec_fir_async', fir);
    set_param(fir, 'LinkStatus', 'none', 'n_inputs', '2', 'coeff', mat2str(coeff), ...
        'async', 'on', 'bus_input', 'on', 'input_width', '8', 'input_bp', '4', ...
        'coeff_bit_width', '8', 'coeff_bin_pt', '3', 'add_latency', '0', ...
        'mult_latency', '0', 'conv_latency', '1', 'quantization', 'Truncate');
    col = [fir '/fir_col_async1'];
    check_inputs(col, [packed {'dv'}]);
    for bus = [false true false]
        set_param(fir, 'bus_input', modes{1+bus});
        expected = scalar;
        if bus
            expected = packed;
        end
        expected{end+1} = 'dv';
        check_inputs(col, expected);
        check_inputs([fir '/fir_col_async2'], expected);
        check_source(col, numel(expected), 'dv_in');
        if bus
            forward = packed(1);
        else
            forward = scalar(1:4);
        end
        check_inputs(fir, [{'sync_in', 'dv_in'} forward]);
        for k = 1:numel(forward)
            check_source(col, k, forward{k});
            if folded
                check_source(col, numel(forward)+k, 'fir_col_async2');
            end
        end
        check_source([fir '/dv_delay'], 1, 'dv_in');
        check_source([fir '/dv_out'], 1, 'dv_delay');
        check_enable([fir '/real_sum'], 'addr1', 2, false);
        check_enable([col '/adder_tree1'], 'addr1', 2, false);
        check_tap([col '/fir_tap1'], folded, true, 0, 0);
        saved = get_param(col, 'UserData');
        assert(saved.parameters.fir_draw_version == 5 && same_state(col, saved.state_snapshot{:}));
        lines = get_param([col '/dv'], 'LineHandles');
        fir_col_async_init(col);
        assert(isequal(lines, get_param([col '/dv'], 'LineHandles')), 'Cache hit rewired DV');
        check_inputs(col, expected);
    end

    % Recreate the broken scalar layout and both pre-fix cache entries.
    set_param([col '/dv'], 'Port', num2str(numel(scalar)));
    restore_version_four(col);
    restore_version_four(fir);
    dec_fir_async_init(fir);
    check_inputs(col, [scalar {'dv'}]);
    check_source(col, numel(scalar)+1, 'dv_in');
    check_source(col, 4, 'imag2');

    set_param(fir, 'add_latency', '2', 'mult_latency', '3');
    check_source([fir '/dv_delay'], 1, 'dv_ready');
    check_enable([fir '/real_sum'], 'addr1', 2, true);
    check_enable([col '/adder_tree1'], 'addr1', 2, true);
    check_tap([col '/fir_tap1'], folded, true, 2, 3);
    set_param(fir, 'async', 'off');
    check_inputs(col, scalar);
    check_enable([col '/adder_tree1'], 'addr1', 2, false);
    check_tap([col '/fir_tap1'], folded, false, 2, 3);
end
end

function restore_version_four(blk)
saved = get_param(blk, 'UserData');
args = saved.state_snapshot;
assert(strcmp(args{3}, 'fir_draw_version') && args{4} == 5);
args{4} = 4;
save_state(blk, args{:});
assert(same_state(blk, args{:}));
end

function check_inputs(blk, names)
ports = get_param(blk, 'PortHandles');
assert(numel(ports.Inport) == numel(names), 'Unexpected input count on %s', blk);
for i = 1:numel(names)
    assert(strcmp(get_param([blk '/' names{i}], 'Port'), num2str(i)), ...
        'Expected %s on port %d of %s', names{i}, i, blk);
end
end

function check_tap(blk, folded, async_ops, add, mult)
for i = 0:1
    check_enable(blk, sprintf('Mult%d', i), 2, async_ops && mult > 0);
    if folded
        check_enable(blk, sprintf('AddSub%d', i), 2, async_ops && add > 0);
    end
end
for i = 0:(1+2*folded)
    check_enable(blk, sprintf('Register%d', i), 1, async_ops);
end
end

function check_enable(blk, name, data_ports, enabled)
path = [blk '/' name];
ports = get_param(path, 'PortHandles');
assert(numel(ports.Inport) == data_ports + enabled, 'Unexpected input count on %s', path);
assert(strcmp(get_param(path, 'en'), 'on') == enabled, 'Incorrect enable on %s', path);
if enabled
    check_source(path, data_ports+1, 'dv_in');
end
end

function check_source(blk, port, name)
ports = get_param(blk, 'PortHandles');
line = get_param(ports.Inport(port), 'Line');
src = get_param(line, 'SrcBlockHandle');
assert(strcmp(get_param(src, 'Name'), name), 'Wrong source at %s/%d', blk, port);
end
