function test_reduction_mask_parameters()
% Inspect emitted child parameters in a CASPER Vitis Model Composer session.
[~, mdl] = fileparts(tempname);
new_system(mdl);
cleanup = onCleanup(@() close_system(mdl, 0));
latencies = {'int8(64)', '64'};
for i = 1:numel(latencies)
    taps = sprintf('%s/taps%d', mdl, i);
    add_block('casper_library_pfbs/pfb_fir_taps', taps, 'n_taps', 'uint8(4)', ...
        'n_inputs', '0', 'n_streams', '1', 'floating_point', 'on', 'async', 'on', ...
        'add_latency', latencies{i});
    assert(strcmp(get_param([taps '/dsync2'], 'latency'), '128'));
    assert(strcmp(get_param([taps '/den2'], 'latency'), '128'));
    assert(strcmp(get_param([taps '/bus_adder_tree'], 'add_latency'), '64'));
end

tree = [mdl '/tree'];
add_block('casper_library_misc/adder_tree', tree);
custom = {'floating_point', true, 'float_type', 2, 'frac_width', uint16(24)};
adder_tree_init(tree, custom{:}, 'exp_width', uint8(6), 'n_inputs', 2);
adder = get_param([tree '/addr1'], 'Handle');
assert(strcmp(get_param([tree '/width1'], 'n_bits'), '30'));
try
    adder_tree_init(tree, custom{:}, 'exp_width', uint8(5), 'n_inputs', 2);
    error('test:ExpectedRejection', 'Accepted a 5/24 floating AddSub.');
catch err
    assert(strcmp(err.identifier, 'casper:adder_tree:ExponentWidth'));
end
assert(get_param([tree '/addr1'], 'Handle') == adder);
assert(strcmp(get_param([tree '/width1'], 'n_bits'), '30'));
adder_tree_init(tree, custom{:}, 'exp_width', uint8(5), 'n_inputs', true);
assert(strcmp(get_param([tree '/width1'], 'n_bits'), '29'));
assert(getSimulinkBlockHandle([tree '/addr1']) == -1);
adder_tree_init(tree, 'floating_point', true, 'float_type', 2, ...
    'exp_width', true, 'frac_width', true, 'n_inputs', true, 'csp_latency', false);
assert(strcmp(get_param([tree '/width1'], 'n_bits'), '2'));
check_butterfly_latencies();
check_pfb_latency_migration();
end

function check_butterfly_latencies()
[mdl, cleanup] = new_vmc_test_model();
dut = [mdl '/dut'];
add_block('casper_library_ffts/butterfly_direct', dut, ...
    'n_inputs', '1', 'FFTSize', '3', 'Coeffs', '0', 'biplex', 'on', ...
    'floating_point', 'off', 'async', 'on', 'input_bit_width', '8', 'bin_pt_in', '7', ...
    'hardcode_shifts', 'on', 'downshift', 'off', 'bitgrowth', 'off', 'dsp48_adders', 'off', ...
    'add_latency', 'int8(64)', 'conv_latency', 'int8(64)');
tick = 8;
packed = 32*256; % 0.25 + 0i
add_vmc_stimulus(mdl, 'data', tick, packed, ...
    {'gui_display_data_type', 'Fixed-point', 'arith_type', 'Unsigned', 'n_bits', '16', 'bin_pt', '0'});
add_vmc_stimulus(mdl, 'marker', tick, 1, ...
    {'gui_display_data_type', 'Boolean', 'arith_type', 'Boolean'});
add_line(mdl, 'data/1', 'dut/1');
add_line(mdl, 'data/1', 'dut/2');
for port = 3:5
    add_line(mdl, 'marker/1', sprintf('dut/%d', port));
end
add_vmc_logs(mdl, 5);
set_param(mdl, 'StopTime', '140');
cases = {'int8(64)', 'int8(64)', 128; 'uint8(1)', 'uint16(2)', 3};
for k = 1:size(cases, 1)
    if k > 1
        set_param(dut, 'add_latency', cases{k,1}, 'conv_latency', cases{k,2});
    end
    delay = cases{k,3};
    result = sim(mdl, 'ReturnWorkspaceOutputs', 'on');
    for name = {'delay0', 'delay1'}
        assert(strcmp(get_param([dut '/' name{1}], 'latency'), num2str(delay)));
    end
    row = 1 + tick + delay;
    data = result.get('out1');
    assert(isequal(find(data), row) && double(data(row)) == 2*packed);
    assert(isequal(find(result.get('out4')), row));
    assert(isequal(find(result.get('out5')), row));
end

% Use double mask values to recreate the symbolic Stage 2 drawing in VMC.
set_param(dut, 'add_latency', '1', 'conv_latency', '2');
set_param(mdl, 'SimulationCommand', 'update');
check_butterfly_draw_migration(mdl, dut, 'add_latency+0+conv_latency', '3');

set_param([mdl '/data'], 'n_bits', '64');
set_param(dut, 'floating_point', 'on', 'input_bit_width', '32', 'bin_pt_in', '31', 'add_latency', '4');
set_param(mdl, 'SimulationCommand', 'update');
check_butterfly_draw_migration(mdl, dut, 'add_latency', '4');
end

function check_butterfly_draw_migration(mdl, dut, legacy_latency, latency)
values = get_param(dut, 'MaskValues');
for name = {'delay0', 'delay1'}
    set_param([dut '/' name{1}], 'latency', legacy_latency);
    assert(strcmp(get_param([dut '/' name{1}], 'latency'), legacy_latency));
end
constant = [dut '/constant'];
set_param(constant, 'gui_display_data_type', 'Boolean');
assert(strcmp(get_param(constant, 'gui_display_data_type'), 'Boolean'));
restore_previous_draw(dut);
set_param(mdl, 'SimulationCommand', 'update');
assert(isequal(get_param(dut, 'MaskValues'), values));
assert(strcmp(get_param(constant, 'gui_display_data_type'), 'Fixed-point'));
for name = {'delay0', 'delay1'}
    assert(strcmp(get_param([dut '/' name{1}], 'latency'), latency));
end
end

function check_pfb_latency_migration()
[pfb_mdl, pfb_cleanup] = new_vmc_test_model();
dut = [pfb_mdl '/pfb'];
add_block('casper_library_pfbs/pfb_fir_generic', dut, ...
    'PFBSize', '3', 'TotalTaps', '4', 'n_inputs', '0', 'complex', 'off', ...
    'floating_point', 'off', 'async', 'on', 'conv_latency', '3', ...
    'quantization', 'Truncate');

% Ports 1 through 3 take Boolean sync, packed 8-bit pol0_in0, and Boolean en.
boolean = {'gui_display_data_type', 'Boolean', 'arith_type', 'Boolean'};
for name = {'sync', 'en'}
    add_block('xbsIndex_r4/Constant', [pfb_mdl '/' name{1}], boolean{:}, ...
        'const', '1', 'explicit_period', 'on', 'period', '1');
end
add_block('xbsIndex_r4/Constant', [pfb_mdl '/data'], ...
    'gui_display_data_type', 'Fixed-point', 'arith_type', 'Unsigned', ...
    'n_bits', '8', 'bin_pt', '0', 'const', '0', 'explicit_period', 'on', 'period', '1');
add_line(pfb_mdl, 'sync/1', 'pfb/1');
add_line(pfb_mdl, 'data/1', 'pfb/2');
add_line(pfb_mdl, 'en/1', 'pfb/3');

% Ports 1 through 3 emit Boolean sync_out, signed 18-bit pol0_out0, and Boolean dvalid.
outputs = {'sync_out', 'pol0_out0', 'dvalid'};
for port = 1:numel(outputs)
    name = outputs{port};
    add_block('xbsIndex_r4/Gateway Out', [pfb_mdl '/' name]);
    add_block('built-in/Terminator', [pfb_mdl '/' name '_term']);
    add_line(pfb_mdl, sprintf('pfb/%d', port), [name '/1']);
    add_line(pfb_mdl, [name '/1'], [name '_term/1']);
end
set_param(pfb_mdl, 'Solver', 'FixedStepDiscrete', 'FixedStep', '1');
set_param(pfb_mdl, 'SimulationCommand', 'update');
ports = get_param(dut, 'PortHandles');
assert(numel(ports.Inport) == 3 && numel(ports.Outport) == 3);
values = get_param(dut, 'MaskValues');
init = get_param(dut, 'MaskInitialization');
current = get_param(dut, 'UserData');
assert(current.parameters.draw_version > 3);
for name = {'sync_delay', 'den'}
    set_param([dut '/' name{1}], 'latency', 'conv_latency');
    assert(strcmp(get_param([dut '/' name{1}], 'latency'), 'conv_latency'));
end
mask_args = restore_previous_draw(dut, 3);
legacy_key = [{'defaults', current.parameters.defaults, 'draw_version', 3}, mask_args];
saved = get_param(dut, 'UserData');
assert(saved.parameters.draw_version == 3 && same_state(dut, legacy_key{:}));

set_param(pfb_mdl, 'SimulationCommand', 'update');
assert(strcmp(get_param(dut, 'MaskInitialization'), init));
assert(isequal(get_param(dut, 'MaskValues'), values));
for name = {'sync_delay', 'den'}
    assert(strcmp(get_param([dut '/' name{1}], 'latency'), '3'));
end
assert(isequal(get_param(dut, 'UserData'), current) && ~same_state(dut, legacy_key{:}));
end

function add_vmc_stimulus(mdl, name, tick, value, format)
add_block('simulink/Sources/From Workspace', [mdl '/' name '_in'], ...
    'VariableName', mat2str([0 0; tick value; tick+1 0]), ...
    'SampleTime', '1', 'Interpolate', 'off', 'OutputAfterFinalValue', 'Holding final value');
add_block('xbsIndex_r4/Gateway In', [mdl '/' name], format{:}, 'period', '1');
add_line(mdl, [name '_in/1'], [name '/1']);
end

function add_vmc_logs(mdl, count)
for port = 1:count
    name = sprintf('out%d', port);
    add_block('xbsIndex_r4/Gateway Out', [mdl '/' name]);
    add_block('simulink/Sinks/To Workspace', [mdl '/' name '_log'], ...
        'VariableName', name, 'SaveFormat', 'Array');
    add_line(mdl, sprintf('dut/%d', port), [name '/1']);
    add_line(mdl, [name '/1'], [name '_log/1']);
end
set_param(mdl, 'Solver', 'FixedStepDiscrete', 'FixedStep', '1');
end
