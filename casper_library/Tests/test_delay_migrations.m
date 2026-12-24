function tests = test_delay_migrations
% Run with runtests('test_delay_migrations') in a configured CASPER session.
tests = functiontests(localfunctions);
end

function setup(test)
mdl = getfullname(new_system);
test.TestData.model = mdl;
test.addTeardown(@() close_test_model(mdl));
load_system('casper_library_delays');
end

function testWiredHistoricalComplexDelays(test)
mdl = test.TestData.model;
force_reuse(test);
for use_bram = [false true]
    if use_bram
        backend = 'delay_bram';
        fields = {'DelayLen', 'bram_latency', 'use_dsp48'};
    else
        backend = 'delay_slr';
        fields = {'DelayLen'};
    end
    path = [mdl '/' backend];
    add_block('casper_library_delays/delay_complex', path, 'delay', 'uint16(8)', 'bram_latency', 'uint8(2)');
    set_param(path, 'LinkStatus', 'inactive', 'MaskInitialization', '');
    args = {'delay', uint16(8), 'bram_latency', uint8(2), 'use_bram', use_bram};
    delay_complex_init(path, args{:});
    for k = 1:2
        name = sprintf('delay%d', k);
        child = [path '/' name];
        set_param(child, 'LinkStatus', 'inactive', 'MaskInitialization', '');
        mask = Simulink.Mask.get(child);
        mask.removeParameter('async');
        saved_fields = get_param(child, 'MaskNames');
        test.assertEqual(sort(saved_fields(:)), sort(fields(:)));
        verify_edge(test, path, 'c_to_ri', k, name, 1);
        verify_edge(test, path, name, 1, 'ri_to_c', k);
    end
    set_param(path, 'UserData', []);
    delay_complex_init(path, args{:});
    for k = 1:2
        name = sprintf('delay%d', k);
        child = [path '/' name];
        sources = {get_param(child, 'ReferenceBlock'), get_param(child, 'AncestorBlock')};
        test.verifyTrue(any(strcmp(['casper_library_delays/' backend], sources)));
        test.verifyEqual(get_param(child, 'async'), 'off');
        test.verifyEqual(double(mask_workspace_value(child, 'DelayLen')), 8);
        if use_bram
            ram = [child '/ram'];
            test.verifyEqual(get_param(ram, 'latency'), 'double(bram_latency)');
            test.verifyEqual(slResolve(get_param(ram, 'latency'), ram), 2);
        end
        verify_edge(test, path, 'c_to_ri', k, name, 1);
        verify_edge(test, path, name, 1, 'ri_to_c', k);
    end
end
end

function testComplexBramToSlrInLibrary(test)
[~, name] = fileparts(tempname);
lib = new_system(matlab.lang.makeValidName(['user_' name]), 'Library');
test.addTeardown(@() close_system(lib, 0));
set_param(lib, 'Lock', 'off');
path = [getfullname(lib) '/Complex'];
add_block('casper_library_delays/delay_complex', path, 'CopyOption', 'nolink');
for use_bram = [1 0]
    set_param(path, 'delay', '6', 'bram_latency', '2', 'use_bram', num2str(use_bram));
    get_param(path, 'MaskWSVariables');
    for k = 1:2
        name = sprintf('delay%d', k);
        child = [path '/' name];
        if use_bram
            test.assertEqual(get_param(child, 'MaskType'), 'delay_bram');
        else
            test.assertEqual(get_param(child, 'MaskType'), 'delay_slr');
            test.verifyEqual(get_param(child, 'StaticLinkStatus'), 'inactive');
            test.verifyEqual(get_param([child '/dly'], 'latency'), 'double(DelayLen)');
            verify_edge(test, child, 'din', 1, 'dly', 1);
            verify_edge(test, child, 'dly', 1, 'dout', 1);
        end
        test.verifyEqual(double(mask_workspace_value(child, 'DelayLen')), 6);
        verify_edge(test, path, 'c_to_ri', k, name, 1);
        verify_edge(test, path, name, 1, 'ri_to_c', k);
    end
end
end

function testDualPortDelayAddressAndEnable(test)
for mode = {'off', 'on'}
    async = mode{1};
    for lat = [1 2]
        bank = sprintf('%s/Bank_%s_L%d', test.TestData.model, async, lat);
        add_block('casper_library_delays/delay_bram_prog_dp', bank, ...
            'ram_bits', '2', 'bram_latency', num2str(lat), 'async', async);
        delay_bram_prog_dp_init(bank, 'ram_bits', 2, 'bram_latency', lat, 'async', async);
        ram = [bank '/Dual Port RAM'];
        test.verifyEqual(get_param([bank '/wr_addr'], 'start_count'), '1');
        test.verifyEqual(get_param([bank '/wr_addr'], 'n_bits'), 'ram_bits');
        test.verifyEqual(get_param([bank '/AddSub'], 'n_bits'), 'ram_bits');
        test.verifyEqual(get_param(ram, 'depth'), '2^ram_bits');
        test.verifyEqual(get_param(ram, 'write_mode_A'), 'Read Before Write');
        test.verifyEqual(get_param(ram, 'write_mode_B'), 'Read Before Write');
        test.verifyEqual(get_param(ram, 'en_a'), async);
        test.verifyEqual(get_param(ram, 'en_b'), async);
        test.verifyEqual(get_param([bank '/AddSub'], 'en'), async);
        verify_edge(test, bank, 'Constant4', 1, 'Dual Port RAM', 6);
        if strcmp(async, 'on')
            verify_edge(test, bank, 'en', 1, 'wr_addr', 1);
            verify_edge(test, bank, 'en', 1, 'AddSub', 3);
            for port = [3 7 8]
                verify_edge(test, bank, 'en', 1, 'Dual Port RAM', port);
            end
            if lat > 1
                test.verifyEqual(get_param(ram, 'latency'), '1');
                test.verifyEqual(get_param([bank '/dout_delay'], 'latency'), 'bram_latency - 1');
                test.verifyEqual(get_param([bank '/dout_delay'], 'en'), 'on');
                verify_edge(test, bank, 'Dual Port RAM', 2, 'dout_delay', 1);
                verify_edge(test, bank, 'en', 1, 'dout_delay', 2);
                verify_edge(test, bank, 'dout_delay', 1, 'dout', 1);
            else
                test.verifyEqual(get_param(ram, 'latency'), 'bram_latency');
                test.verifyEqual(getSimulinkBlockHandle([bank '/dout_delay']), -1);
                verify_edge(test, bank, 'Dual Port RAM', 2, 'dout', 1);
            end
        else
            test.verifyEqual(get_param(ram, 'latency'), 'bram_latency');
            test.verifyEqual(getSimulinkBlockHandle([bank '/dout_delay']), -1);
            verify_edge(test, bank, 'Constant2', 1, 'Dual Port RAM', 3);
            verify_edge(test, bank, 'Dual Port RAM', 2, 'dout', 1);
        end
    end
end
end

function testWidebandInclusiveMaximum(test)
wide = [test.TestData.model '/WideMax'];
add_block('casper_library_delays/delay_wideband_prog', wide, ...
    'max_delay', '64', 'n_inputs_bits', '2', 'bram_latency', '2', ...
    'async', 'on', 'bram_type', 'Dual Port');
delay_wideband_prog_init(wide, 'max_delay', 64, 'n_inputs_bits', 2, ...
    'bram_latency', 2, 'async', 'on', 'bram_type', 'Dual Port');
% Preserves stock 2^4 = 16-entry Dual-Port BRAM depth (nbits=4) and clips
% commands above (16 - 2)*4 = 56 so carry lanes never wrap or collide.
test.verifyEqual(get_param([wide '/max_delay'], 'const'), '56');
test.verifyEqual(get_param([wide '/max_delay'], 'n_bits'), '6');
test.verifyEqual(get_param([wide '/bram_rd_addrs'], 'nbits'), '4');
verify_edge(test, wide, 'delay_reg', 1, 'max_delay_chk', 1);
verify_edge(test, wide, 'max_delay', 1, 'max_delay_chk', 2);
verify_edge(test, wide, 'max_delay_chk', 1, 'mux_delay', 1);
verify_edge(test, wide, 'max_delay', 1, 'mux_delay', 2);
verify_edge(test, wide, 'delay_reg', 1, 'mux_delay', 3);
verify_edge(test, wide, 'mux_delay', 1, 'bram_rd_addrs', 1);
verify_edge(test, wide, 'mux_delay', 1, 'shift_sel', 1);
verify_edge(test, wide, 'bram_rd_addrs', 1, 'delay_dp0', 2);
for k = 1:3
    adder = sprintf('AddSub%d', k);
    test.verifyEqual(get_param([wide '/' adder], 'precision'), 'User Defined');
    test.verifyEqual(get_param([wide '/' adder], 'n_bits'), '4');
    verify_edge(test, wide, adder, 1, sprintf('delay_dp%d', k), 2);
end
verify_edge(test, wide, 'en_delay0', 1, 'delay_sel', 2);
verify_edge(test, wide, 'en_delay0', 1, 'en_delay1', 2);
verify_edge(test, wide, 'en_delay1', 1, 'valid', 1);
verify_edge(test, wide, 'en_delay0', 1, 'valid', 2);
verify_edge(test, wide, 'valid', 1, 'barrel_switcher', 7);
end

function testBulkNamedDelays(test)
mdl = test.TestData.model;
wide = [mdl '/Wide'];
add_block('casper_library_delays/delay_wideband_prog', wide, ...
    'max_delay', '64', 'n_inputs_bits', '1', 'async', 'on', 'bram_type', 'Dual Port');
delay_wideband_prog_init(wide, 'max_delay', 64, 'n_inputs_bits', 1, 'async', 'on', 'bram_type', 'Dual Port');
set_param([wide '/en'], 'Port', '4');
set_param([wide '/dvalid'], 'Port', '2');

srl = add_reversed_srl(mdl, 'SRL');
wide_in = {'sync', 'delay', 'ld_delay', 'data_in0', 'data_in1', 'en'};
wide_out = {'sync_out', 'data_out0', 'data_out1', 'dvalid'};
wide_sources = drive_inputs(wide, wide_in);
wide_sinks = branch_outputs(wide, wide_out);
srl_sources = drive_inputs(srl, {'in', 'en'});
srl_sinks = branch_outputs(srl, {'out'});
ports = get_param(wide, 'PortHandles');
data = ports.Outport(port_number(wide, 'data_out0'));
valid = ports.Outport(port_number(wide, 'dvalid'));
set_param(data, 'DataLogging', 'on', 'DataLoggingNameMode', 'Custom', 'DataLoggingName', 'samples');
assignin(get_param(mdl, 'ModelWorkspace'), 'wide_valid', Simulink.Signal);
set_param(get_param(valid, 'Line'), 'Name', 'wide_valid');
set_param(valid, 'MustResolveToSignalObject', 'on', 'TestPoint', 'on');
srl_ports = get_param(srl, 'PortHandles');
set_param(srl_ports.Outport, 'TestPoint', 'on');
test.verifyEqual(port_number(wide, 'data_in0'), 5);
test.verifyEqual(port_number(srl, 'in'), 2);

update_casper_blocks(bdroot(wide));
verify_ports(test, wide, wide_in, wide_sources, wide_out, wide_sinks);
ports = get_param(wide, 'PortHandles');
data = ports.Outport(port_number(wide, 'data_out0'));
valid = ports.Outport(port_number(wide, 'dvalid'));
test.verifyEqual(get_param(data, 'DataLogging'), 'on');
test.verifyEqual(get_param(data, 'DataLoggingName'), 'samples');
test.verifyEqual(get_param(data, 'TestPoint'), 'off');
test.verifyEqual(get_param(valid, 'DataLogging'), 'off');
test.verifyEqual(get_param(valid, 'MustResolveToSignalObject'), 'on');
test.verifyEqual(get_param(valid, 'TestPoint'), 'on');
test.verifyEqual(get_param(get_param(valid, 'Line'), 'Name'), 'wide_valid');
srl_ports = get_param(srl, 'PortHandles');
test.verifyEqual(get_param(srl_ports.Outport, 'TestPoint'), 'on');
verify_ports(test, srl, {'in', 'en'}, srl_sources, {'out'}, srl_sinks);
end

function testMissingNamedPortRollsBack(test)
mdl = test.TestData.model;
srl = add_reversed_srl(mdl, 'SRL');
original = get_param(srl, 'Handle');
set_param([srl '/out'], 'Name', 'custom_out');
sources = drive_inputs(srl, {'en', 'in'});
sinks = branch_outputs(srl, {'custom_out'});
test.verifyError(@() update_casper_block(srl), 'casper:missingDelayPort');
test.verifyEqual(get_param(srl, 'Handle'), original);
verify_ports(test, srl, {'en', 'in'}, sources, {'custom_out'}, sinks);
end

function testInPlaceSrlRouting(test)
mdl = test.TestData.model;
srl = add_reversed_srl(mdl, 'SRL');
sources = drive_inputs(srl, {'in', 'en'});
sinks = branch_outputs(srl, {'out'});
ports = get_param(srl, 'PortHandles');
output_line = get_param(ports.Outport, 'Line');
set_param(srl, 'UserData', []);
delay_srl_init(srl, 'DelayLen', 3, 'async', 'on');
verify_ports(test, srl, {'in', 'en'}, sources, {'out'}, sinks);
ports = get_param(srl, 'PortHandles');
test.verifyEqual(get_param(ports.Outport, 'Line'), output_line);
end

function testBulkSavedTree(test)
mdl = test.TestData.model;
tree = [mdl '/Tree'];
add_block('casper_library_delays/delay_tree', tree, 'fanout', '243', 'bfac', '3');
delay_tree_init(tree, 'fanout', 243, 'bfac', 3);
set_param(tree, 'LinkStatus', 'inactive', 'MaskInitialization', '');
for k = 1:243
    sixth = sprintf('delay_c6_r%d/1', k);
    extra = sprintf('delay_c7_r%d', k);
    sink = sprintf('out%d/1', k);
    delete_line(tree, sixth, sink);
    add_block('xbsIndex_r4/Delay', [tree '/' extra], 'latency', '1');
    add_line(tree, sixth, [extra '/1']);
    add_line(tree, [extra '/1'], sink);
end
set_param(tree, 'AttributesFormatString', 'instrument branch');
id = 'casper:delayTreeLatency';
state = warning('query', id);
test.addTeardown(@() warning(state));
warning('error', id);
try
    update_casper_blocks(bdroot(tree));
    test.assertFail('Expected a warning before replacing the saved tree.');
catch diagnostic
    test.assertEqual(diagnostic.identifier, id);
    test.verifyTrue(contains(diagnostic.message, '6 clocks of latency, formerly 7'));
end
verify_edge(test, tree, 'delay_c7_r1', 1, 'out1', 1);
test.verifyEqual(get_param(tree, 'AttributesFormatString'), 'instrument branch');
warning('on', id);
update_casper_blocks(bdroot(tree));
get_param(tree, 'MaskWSVariables');
verify_edge(test, tree, 'delay_c6_r1', 1, 'out1', 1);
end

function testCommentModesAndPathTypes(test)
mdl = test.TestData.model;
for mode = {'off', 'on', 'through'}
    name = ['Pipe_' mode{1}];
    path = legacy_pipeline(mdl, name, '3');
    sources = drive_inputs(path, {'d'});
    sinks = branch_outputs(path, {'q'});
    set_param(path, 'Commented', mode{1});
    if strcmp(mode{1}, 'on')
        update_casper_block(string(path));
    else
        update_casper_block(path);
    end
    test.verifyEqual(get_param(path, 'Commented'), mode{1});
    test.verifyEqual(get_param(path, 'csp_latency'), '3');
    if strcmp(mode{1}, 'off'), verify_edge(test, path, 'Register2', 1, 'q', 1); end
    verify_ports(test, path, {'d'}, sources, {'q'}, sinks);
end
end

function testThroughTaggedSample(test)
mdl = test.TestData.model;
pipe = linked_legacy_pipeline(mdl, 'Pipe');
set_param(pipe, 'Commented', 'through');
samples = [0; 0; 19; 0; 0; 0];
add_block('simulink/Sources/From Workspace', [mdl '/tag'], ...
    'VariableName', mat2str([(0:5).' samples]), 'SampleTime', '1', 'Interpolate', 'off', ...
    'OutputAfterFinalValue', 'Holding final value');
add_block('simulink/Sinks/To Workspace', [mdl '/observed'], ...
    'VariableName', 'tagged', 'SaveFormat', 'Array');
add_line(mdl, 'tag/1', 'Pipe/1');
add_line(mdl, 'Pipe/1', 'observed/1');
update_casper_blocks(mdl);
test.verifyEqual(get_param(pipe, 'Commented'), 'through');
test.verifyEqual(get_param(pipe, 'csp_latency'), '3');
result = sim(mdl, 'Solver', 'FixedStepDiscrete', 'FixedStep', '1', 'StopTime', '5', ...
    'ReturnWorkspaceOutputs', 'on');
test.verifyEqual(result.get('tagged'), samples);
end

function testParentMaskExpression(test)
mdl = test.TestData.model;
parent = [mdl '/Parent'];
add_block('built-in/Subsystem', parent);
mask = Simulink.Mask.create(parent);
mask.Initialization = 'localTap = 3;';
pipe = legacy_pipeline(parent, 'Pipe', 'localTap');
drive_inputs(pipe, {'d'});
branch_outputs(pipe, {'q'});
owner = get_param(parent, 'Handle');
sibling = get_param([parent '/Pipe_q_sink2'], 'Handle');
sid = Simulink.ID.getSID(sibling);
update_casper_blocks(owner);
update_casper_block(pipe); % Repeating the upgrade uses the modern parameter.
test.verifyEqual(getSimulinkBlockHandle(parent), owner);
test.verifyEqual(Simulink.ID.getHandle(sid), sibling);
test.verifyEqual(get_param(parent, 'MaskInitialization'), 'localTap = 3;');
test.verifyEqual(get_param(pipe, 'csp_latency'), 'localTap');
test.verifyEqual(mask_workspace_value(pipe, 'csp_latency'), 3);
verify_edge(test, pipe, 'Register2', 1, 'q', 1);
verify_edge(test, parent, 'Pipe_d_source', 1, 'Pipe', 1);
verify_edge(test, parent, 'Pipe', 1, 'Pipe_q_sink1', 1);
verify_edge(test, parent, 'Pipe', 1, 'Pipe_q_sink2', 1);
end

function testLiteralBulkPaths(test)
mdl = test.TestData.model;
pipe = legacy_pipeline(mdl, 'D.1', '3');
other = [mdl '/DX1'];
add_block('built-in/Subsystem', other);
child = add_reversed_srl(other, 'child');
update_casper_blocks(bdroot(pipe));
test.verifyEqual(get_param(pipe, 'csp_latency'), '3');
test.verifyEqual(port_number(child, 'in'), 1);
test.verifyEqual(port_number(child, 'en'), 2);
end

function testEnclosingMaskParameterLookup(test)
mdl = test.TestData.model;
cleanup = attach_sysgen_hub(mdl);
outer = [mdl '/Outer'];
add_block('built-in/Subsystem', outer);
mask = Simulink.Mask.create(outer);
mask.addParameter('Type', 'edit', 'Name', 'outerTap', 'Value', '3', 'Evaluate', 'on', 'Tunable', 'off');
parent = [outer '/Parent'];
add_block('built-in/Subsystem', parent);
mask = Simulink.Mask.create(parent);
% Declare the dependency on the enclosing mask parameter.
mask.addParameter('Type', 'edit', 'Name', 'tap', 'Value', 'outerTap', 'Evaluate', 'on', 'Tunable', 'off');
mask.Initialization = 'localTap = str2double(get_param(get_param(gcb,''Parent''),''outerTap''));';
pipe = legacy_pipeline(parent, 'Pipe', 'localTap');
sources = drive_inputs(pipe, {'d'}, true);
sinks = branch_outputs(pipe, {'q'});
test.assertEqual(mask_workspace_value(pipe, 'latency'), 3);
update_casper_block(pipe);
test.verifyEqual(get_param(pipe, 'csp_latency'), 'localTap');
test.verifyEqual(mask_workspace_value(pipe, 'csp_latency'), 3);
verify_edge(test, pipe, 'Register2', 1, 'q', 1);
models = loaded_models();
set_param(outer, 'outerTap', '5');
set_param(mdl, 'SimulationCommand', 'update');
test.verifyEqual(loaded_models(), models);
test.verifyEqual(mask_workspace_value(pipe, 'csp_latency'), 5);
verify_edge(test, pipe, 'Register4', 1, 'q', 1);
verify_ports(test, pipe, {'d'}, sources, {'q'}, sinks);
end

function testEnclosingUserDataParameter(test)
outer = [test.TestData.model '/Outer'];
add_block('built-in/Subsystem', outer);
mask = Simulink.Mask.create(outer);
% backpopulate_mask emits this lookup for large parameter values.
data = struct('parameters', struct('reorder_vec', uint16([3 1 2])));
set_param(outer, 'UserData', data);
expression = 'getfield(getfield(get_param(gcb,''UserData''),''parameters''),''reorder_vec'')';
mask.addParameter('Type', 'edit', 'Name', 'reorder_vec', 'Value', expression, 'Evaluate', 'on', 'Tunable', 'off');
mask.Initialization = 'firstTap = reorder_vec(1);';
parent = [outer '/Parent'];
add_block('built-in/Subsystem', parent);
mask = Simulink.Mask.create(parent);
mask.addParameter('Type', 'edit', 'Name', 'tap', 'Value', 'reorder_vec(1)', 'Evaluate', 'on', 'Tunable', 'off');
mask.addParameter('Type', 'edit', 'Name', 'checkTap', 'Value', 'firstTap', 'Evaluate', 'on');
mask.Initialization = 'assert(tap == checkTap);';
pipe = legacy_pipeline(parent, 'Pipe', 'tap');
sources = drive_inputs(pipe, {'d'});
sinks = branch_outputs(pipe, {'q'});
test.assertEqual(mask_param_get(pipe, 'latency'), 'tap');
test.assertEqual(mask_workspace_value(pipe, 'latency'), uint16(3));
update_casper_block(pipe);
test.verifyEqual(get_param(outer, 'UserData'), data);
test.verifyEqual(get_param(outer, 'reorder_vec'), expression);
test.verifyEqual(get_param(parent, 'tap'), 'reorder_vec(1)');
test.verifyEqual(get_param(pipe, 'csp_latency'), 'tap');
test.verifyEqual(mask_workspace_value(pipe, 'csp_latency'), uint16(3));
registers = startsWith(get_param(pipe, 'Blocks'), 'Register');
test.verifyEqual(nnz(registers), 3);
verify_edge(test, pipe, 'd', 1, 'Register0', 1);
verify_edge(test, pipe, 'Register0', 1, 'Register1', 1);
verify_edge(test, pipe, 'Register1', 1, 'Register2', 1);
verify_edge(test, pipe, 'Register2', 1, 'q', 1);
verify_ports(test, pipe, {'d'}, sources, {'q'}, sinks);
end

function testBulkLinkedCommentFilters(test)
mdl = test.TestData.model;
pipe = linked_legacy_pipeline(mdl, 'Pipe');
sources = drive_inputs(pipe, {'d'});
sinks = branch_outputs(pipe, {'q'});
set_param(pipe, 'Commented', 'on');
update_casper_blocks(mdl, 'IncludeCommented', 'off');
test.verifyEqual(mask_param_get(pipe, 'latency'), '3');
update_casper_blocks(mdl);
test.verifyEqual(get_param(pipe, 'Commented'), 'on');
test.verifyEqual(get_param(pipe, 'csp_latency'), '3');
verify_ports(test, pipe, {'d'}, sources, {'q'}, sinks);
end

function testInactiveUserLibraryWrapper(test)
mdl = test.TestData.model;
[~, name] = fileparts(tempname);
lib = new_system(matlab.lang.makeValidName(['user_' name]), 'Library');
[lib_file, cleanup] = temporary_model_file(getfullname(lib));
set_param(lib, 'Lock', 'off');
template = [getfullname(lib) '/Wrapper'];
add_block('built-in/Subsystem', template);
add_block('casper_library_delays/pipeline', [template '/Pipe']);
save_system(lib, lib_file);
wrapper = [mdl '/Wrapper'];
original = add_block(template, wrapper);
set_param(wrapper, 'LinkStatus', 'inactive');
pipe = [wrapper '/Pipe'];
make_latency_only(pipe, '3');
sources = drive_inputs(pipe, {'d'});
sinks = branch_outputs(pipe, {'q'});
test.assertEqual(get_param(pipe, 'AncestorBlock'), 'casper_library_delays/pipeline');
update_casper_blocks(mdl);
test.verifyEqual(get_param(wrapper, 'Handle'), original);
test.verifyEqual(get_param(wrapper, 'AncestorBlock'), template);
test.verifyEqual(get_param(pipe, 'csp_latency'), '3');
verify_edge(test, pipe, 'Register2', 1, 'q', 1);
verify_ports(test, pipe, {'d'}, sources, {'q'}, sinks);
end

function testBulkRegexPipelineFilters(test)
mdl = test.TestData.model;
active = linked_legacy_pipeline(mdl, 'Pipe1');
commented = linked_legacy_pipeline(mdl, 'Pipe2');
copied = legacy_pipeline(mdl, 'Pipe3', 'uint16(4)');
ignored = legacy_pipeline(mdl, 'Pipe4_extra', '5');
set_param(commented, 'Commented', 'on');
set_param(copied, 'Commented', 'through');
update_casper_blocks(mdl, 'Name', '^Pipe[0-9]+$');
test.verifyEqual(get_param(active, 'csp_latency'), '3');
test.verifyEqual(get_param(commented, 'csp_latency'), '3');
test.verifyEqual(get_param(commented, 'Commented'), 'on');
test.verifyEqual(get_param(copied, 'csp_latency'), 'uint16(4)');
test.verifyEqual(get_param(copied, 'Commented'), 'through');
test.verifyEqual(mask_param_get(ignored, 'latency'), '5');
end

function testBulkLiteralSlashSiblingAndDescendant(test)
mdl = test.TestData.model;
pipe = legacy_pipeline(mdl, 'D', '3');
sibling = add_reversed_srl(mdl, 'D//1');
owned = add_reversed_srl(pipe, 'owned');
test.verifyEqual(get_param(owned, 'Parent'), pipe);
test.verifyEqual(get_param(sibling, 'Parent'), mdl);
log = evalc('update_casper_blocks(mdl)');
test.verifyEqual(get_param(pipe, 'csp_latency'), '3');
test.verifyEqual(port_number(sibling, 'in'), 1);
test.verifyFalse(contains(log, ['updating block ' owned '...']));
end

function testAmbiguousUnlinkedPipelines(test)
mdl = test.TestData.model;
calls = {'pipeline_init(gcb,''latency'',2*latency);', ...
    sprintf('%%{\npipeline_init(gcb,''latency'',latency);\n%%}')};
for k = 1:numel(calls)
    pipe = legacy_pipeline(mdl, sprintf('Ambiguous%d', k), '3');
    set_param(pipe, 'MaskInitialization', calls{k});
    before = get_param(pipe, 'Handle');
    test.verifyFalse(is_unlinked_legacy_pipeline(pipe));
    update_casper_blocks(mdl);
    test.verifyEqual(get_param(pipe, 'Handle'), before);
    test.verifyEqual(get_param(pipe, 'MaskInitialization'), calls{k});
    test.verifyEqual(mask_param_get(pipe, 'latency'), '3');
    if k == 1
        verify_edge(test, pipe, 'Register5', 1, 'q', 1);
    end
end
end

function testEnabledLegacyPipeline(test)
mdl = test.TestData.model;
pipe = legacy_pipeline(mdl, 'Pipe', '3');
old = get_param(pipe, 'Handle');
add_block('built-in/EnablePort', [pipe '/Enable']);
sources = drive_inputs(pipe, {'d'});
sinks = branch_outputs(pipe, {'q'});
driver = add_block('built-in/Ground', [mdl '/EnableSource']);
from = get_param(driver, 'PortHandles');
ports = get_param(pipe, 'PortHandles');
add_line(mdl, from.Outport, ports.Enable);
test.verifyError(@() update_casper_blocks(mdl), 'casper:unsupportedDelayPort');
test.verifyEqual(get_param(pipe, 'Handle'), old);
test.verifyEqual(line_driver(ports.Enable), from.Outport);
verify_ports(test, pipe, {'d'}, sources, {'q'}, sinks);
end

function testBulkSixBinFringe(test)
mdl = test.TestData.model;
parent = [mdl '/Parent'];
add_block('built-in/Subsystem', parent);
mask = Simulink.Mask.create(parent);
mask.Initialization = 'bins = uint16(6);';
for type = {'finedelay_fstop_prog', 'finedelay_fstop_prog_cordic'}
    path = [parent '/Fringe'];
    old = add_block(['casper_library_delays/' type{1}], path);
    cordic = strcmp(type{1}, 'finedelay_fstop_prog_cordic');
    if cordic
        % Exercise the saved, unlinked form even on releases that retain the copy's link.
        if ~strcmp(get_param(path, 'StaticLinkStatus'), 'none')
            set_param(path, 'LinkStatus', 'none');
        end
        test.assertEqual(get_param(path, 'StaticLinkStatus'), 'none');
    else
        set_param(path, 'LinkStatus', 'inactive');
    end
    set_param(path, 'MaskInitialization', '');
    set_param(path, 'fft_len', 'bins', 'n_input', 'uint8(2)');
    test.assertEqual(mask_workspace_value(path, 'fft_len'), uint16(6));
    src = add_block('built-in/Ground', [parent '/src']);
    dst = add_block('built-in/Terminator', [parent '/dst']);
    ports = get_param(old, 'PortHandles');
    from = get_param(src, 'PortHandles');
    to = get_param(dst, 'PortHandles');
    add_line(parent, from.Outport, ports.Inport(1));
    add_line(parent, ports.Outport(1), to.Inport);
    test.assertEqual(fringe_library_source(path), ['casper_library_delays/' type{1}]);
    test.verifyError(@() update_casper_block(path), 'casper:fringeGeometry');
    if cordic
        update_casper_blocks(parent, 'Name', '^Fringe$', 'MaskType', '^finedelay_fstop_prog$');
        test.verifyError(@() update_casper_blocks(parent, 'Name', '^Fringe$', 'MaskType', type{1}), ...
            'casper:fringeGeometry');
    end
    test.verifyError(@() update_casper_blocks(parent), 'casper:fringeGeometry');
    test.verifyEqual(get_param(path, 'Handle'), old);
    test.verifyEqual(mask.Initialization, 'bins = uint16(6);');
    test.verifyEqual(line_driver(ports.Inport(1)), from.Outport);
    test.verifyEqual(line_driver(to.Inport), ports.Outport(1));
    delete_line(parent, from.Outport, ports.Inport(1));
    delete_line(parent, ports.Outport(1), to.Inport);
    delete_block(old);
    delete_block(src);
    delete_block(dst);
end
end

function testWiredCordicFringeReplacement(test)
mdl = test.TestData.model;
source = 'casper_library_delays/finedelay_fstop_prog_cordic';
inputs = {'sync', 'theta_fract', 'en_theta_fs', 'theta_fs', 'fft_fs', 'pol0_in', 'pol1_in'};
outputs = {'sync_out', 'out0', 'out1'};
for selection = 1:4
    bulk = mod(selection, 2) == 0;
    if selection > 2
        lib_name = sprintf('%s_user%d', mdl, selection);
        new_system(lib_name, 'Library');
        test.addTeardown(@() close_test_model(lib_name));
        set_param(lib_name, 'Lock', 'off');
        parent = lib_name;
    else
        parent = sprintf('%s/Parent%d', mdl, selection);
        add_block('built-in/Subsystem', parent);
    end
    if bulk && selection <= 2
        mask = Simulink.Mask.create(parent);
        mask.Initialization = 'bins = 8;';
        fft_len = 'bins';
    else
        fft_len = '8';
    end
    path = [parent '/Fringe'];
    old = add_block(source, path);
    sheds_link = strcmp(get_param(path, 'StaticLinkStatus'), 'none');
    if ~sheds_link
        set_param(path, 'LinkStatus', 'none');
    end
    set_param(path, 'n_input', '2', 'fft_len', fft_len);
    get_param(path, 'MaskWSVariables');
    test.assertEqual(get_param(path, 'StaticLinkStatus'), 'none');
    sources = drive_inputs(path, inputs);
    sinks = branch_outputs(path, outputs);
    if bulk
        update_casper_blocks(parent);
    else
        update_casper_block(path);
    end
    test.verifyNotEqual(get_param(path, 'Handle'), old);
    test.verifyEqual(get_param(path, 'fft_len'), fft_len);
    test.verifyEqual(mask_workspace_value(path, 'fft_len'), 8);
    test.verifyEqual(get_param(path, 'MaskType'), 'finedelay_fstop_prog_cordic');
    test.verifyEqual(get_param(path, 'MaskInitialization'), get_param(source, 'MaskInitialization'));
    if sheds_link, test.verifyEqual(get_param(path, 'StaticLinkStatus'), 'none'); end
    for lane = 1:2
        name = sprintf('CORDIC_SINCOS%d', lane);
        test.verifyEqual(get_param([path '/' name], 'MaskType'), 'Xilinx CORDIC SINCOS');
    end
    verify_ports(test, path, inputs, sources, outputs, sinks);
end
end

function testCustomizedUnlinkedCordicIsPreserved(test)
mdl = test.TestData.model;
lib = new_system([mdl '_user'], 'Library');
test.addTeardown(@() close_test_model(getfullname(lib)));
set_param(lib, 'Lock', 'off');
for root = {mdl, getfullname(lib)}
    parent = [root{1} '/Parent'];
    add_block('built-in/Subsystem', parent);
    fork = [parent '/Fringe'];
    original = add_block('casper_library_delays/finedelay_fstop_prog_cordic', fork);
    if ~strcmp(get_param(fork, 'StaticLinkStatus'), 'none')
        set_param(fork, 'LinkStatus', 'none');
    end
    set_param(fork, 'n_input', '2', 'fft_len', '8');
    get_param(fork, 'MaskWSVariables');
    set_param(fork, 'MaskInitialization', '');
    test.assertNotEmpty(fringe_library_source(fork));
    delete_line(fork, 'ri_to_c1/1', 'out0/1');
    delete_line(fork, 'ri_to_c2/1', 'out1/1');
    add_line(fork, 'ri_to_c1/1', 'out1/1');
    add_line(fork, 'ri_to_c2/1', 'out0/1');
    test.verifyEmpty(fringe_library_source(fork));
    delete_line(fork, 'ri_to_c1/1', 'out1/1');
    delete_line(fork, 'ri_to_c2/1', 'out0/1');
    add_line(fork, 'ri_to_c2/1', 'out1/1');
    calib = [fork '/CalibSub'];
    calibration = add_block('built-in/Subsystem', calib);
    add_block('built-in/Inport', [calib '/in']);
    add_block('built-in/Outport', [calib '/out']);
    pipe = legacy_pipeline(calib, 'Pipe', '3');
    old_pipe = get_param(pipe, 'Handle');
    add_line(calib, 'in/1', 'Pipe/1');
    add_line(calib, 'Pipe/1', 'out/1');
    add_line(fork, 'ri_to_c1/1', 'CalibSub/1');
    add_line(fork, 'CalibSub/1', 'out0/1');
    wiring = input_wiring(fork);

    for bulk = [false true]
        if bulk, update_casper_blocks(parent); else, update_casper_block(fork); end
        test.verifyEqual(get_param(fork, 'Handle'), original);
        test.verifyEqual(get_param(calib, 'Handle'), calibration);
        test.verifyEqual(get_param(pipe, 'Handle'), old_pipe);
        test.verifyEqual(input_wiring(fork), wiring);
    end

    update_casper_blocks(fork, 'Name', '^Pipe$');
    test.verifyEqual(get_param(pipe, 'Handle'), old_pipe);
    test.verifyEqual(input_wiring(fork), wiring);

    update_casper_blocks(calib);
    test.verifyEqual(get_param(pipe, 'csp_latency'), '3');
    test.verifyEqual(mask_workspace_value(pipe, 'csp_latency'), 3);
    test.verifyEqual(get_param(fork, 'Handle'), original);
    test.verifyEqual(get_param(calib, 'Handle'), calibration);
    test.verifyEqual(input_wiring(fork), wiring);
    verify_edge(test, calib, 'in', 1, 'Pipe', 1);
    verify_edge(test, calib, 'Pipe', 1, 'out', 1);
end
end

function testCustomizedUnlinkedLutFringeIsPreserved(test)
mdl = test.TestData.model;
parent = [mdl '/Parent'];
add_block('built-in/Subsystem', parent);
path = [parent '/LutFork'];
old = add_block('casper_library_delays/finedelay_fstop_prog', path);
set_param(path, 'LinkStatus', 'none');
set_param(path, 'MaskInitialization', '');
mask = Simulink.Mask.get(path);
mask.addParameter('Type', 'edit', 'Name', 'calibrationGain', 'Value', '1.5', 'Evaluate', 'on');
set_param(path, 'MaskInitialization', 'calibration = calibrationGain;');
pipe = add_block('casper_library_delays/pipeline', [path '/Calibration'], 'csp_latency', '1');
dst = get_param([path '/sync_out'], 'PortHandles');
src = line_driver(dst.Inport);
ports = get_param(pipe, 'PortHandles');
delete_line(path, src, dst.Inport);
add_line(path, src, ports.Inport);
add_line(path, ports.Outport, dst.Inport);
edges = input_wiring(path);

update_casper_block(path);
update_casper_blocks(parent);
test.verifyEqual(get_param(path, 'Handle'), old);
test.verifyEqual(get_param([path '/Calibration'], 'Handle'), pipe);
test.verifyEqual(get_param(path, 'calibrationGain'), '1.5');
test.verifyEqual(get_param(path, 'MaskInitialization'), 'calibration = calibrationGain;');
test.verifyEqual(input_wiring(path), edges);
end

function testSameWiringCordicCalibrationIsPreserved(test)
mdl = test.TestData.model;
parent = [mdl '/Parent'];
add_block('built-in/Subsystem', parent);
path = [parent '/Fringe'];
original = add_block('casper_library_delays/finedelay_fstop_prog_cordic', path);
if ~strcmp(get_param(path, 'StaticLinkStatus'), 'none')
    set_param(path, 'LinkStatus', 'none');
end
set_param(path, 'n_input', '2', 'fft_len', '8');
get_param(path, 'MaskWSVariables');
set_param(path, 'MaskInitialization', '');
test.assertNotEmpty(fringe_library_source(path));
wiring = input_wiring(path);

delay = [path '/Input_Del1'];
delete_line(path, 'pol0_in/1', 'Input_Del1/1');
delete_line(path, 'Input_Del1/1', 'c_to_ri1/1');
delete_block(delay);
calibration = add_block('built-in/Subsystem', delay);
add_block('built-in/Inport', [delay '/in']);
add_block('built-in/Gain', [delay '/gain'], 'Gain', '1.25');
add_block('built-in/Outport', [delay '/out']);
add_line(delay, 'in/1', 'gain/1');
add_line(delay, 'gain/1', 'out/1');
add_line(path, 'pol0_in/1', 'Input_Del1/1');
add_line(path, 'Input_Del1/1', 'c_to_ri1/1');
test.assertEqual(input_wiring(path), wiring);
test.verifyEmpty(fringe_library_source(path));

for bulk = [false true]
    if bulk, update_casper_blocks(parent); else, update_casper_block(path); end
    test.verifyEqual(get_param(path, 'Handle'), original);
    test.verifyEqual(get_param(delay, 'Handle'), calibration);
    test.verifyEqual(get_param([delay '/gain'], 'Gain'), '1.25');
    test.verifyEqual(input_wiring(path), wiring);
end
end

function testCordicInputDelayCalibrationIsPreserved(test)
[path, original, cleanup] = editable_fringe(test, 'finedelay_fstop_prog_cordic', 'none');
child = [path '/Input_Del1'];
test.assertEqual(get_param(child, 'latency'), '22');
set_param(child, 'latency', '23');
verify_fringe_fork(test, path, original);
test.verifyEqual(get_param(child, 'latency'), '23');
end

function testCordicEdgeCalibrationIsPreserved(test)
[path, original, cleanup] = editable_fringe(test, 'finedelay_fstop_prog_cordic', 'none');
fringe = [path '/Fringe_sub_blk1'];
child = [fringe '/posedge1'];
test.assertEqual(get_param(fringe, 'StaticLinkStatus'), 'inactive');
test.assertEqual(get_param(child, 'StaticLinkStatus'), 'inactive');
test.assertEqual(get_param(child, 'edge'), 'Rising');
set_param(child, 'edge', 'Falling');
get_param(child, 'MaskWSVariables');
test.assertEqual(get_param([child '/edge_op'], 'logical_function'), 'AND');
verify_fringe_fork(test, path, original);
test.verifyEqual(get_param(child, 'edge'), 'Falling');
test.verifyEqual(get_param([child '/edge_op'], 'logical_function'), 'AND');

set_param(child, 'edge', 'Rising');
get_param(child, 'MaskWSVariables');
test.assertEqual(get_param([child '/edge_op'], 'logical_function'), 'NOR');
test.assertEqual(fringe_library_source(path), 'casper_library_delays/finedelay_fstop_prog_cordic');
set_param([child '/edge_op'], 'logical_function', 'AND');
verify_fringe_fork(test, path, original);
test.verifyEqual(get_param([child '/edge_op'], 'logical_function'), 'AND');
end

function testCordicQuadrantCorrectOutputSwapIsPreserved(test)
[path, original, cleanup] = editable_fringe(test, 'finedelay_fstop_prog_cordic', 'none');
child = [path '/CORDIC_SINCOS1/Quadrant Correct'];
delete_line(child, 'Mux/1', 'cosine/1');
delete_line(child, 'Mux1/1', 'sine/1');
add_line(child, 'Mux/1', 'sine/1');
add_line(child, 'Mux1/1', 'cosine/1');
verify_fringe_fork(test, path, original);
verify_edge(test, child, 'Mux', 1, 'sine', 1);
verify_edge(test, child, 'Mux1', 1, 'cosine', 1);
end

function testCordicNestedSymbolicCalibrationIsPreserved(test)
[path, original, cleanup] = editable_fringe(test, 'finedelay_fstop_prog_cordic', 'none');
shift = [path '/CORDIC_SINCOS1/CORDIC Fine Angle PE/CORDIC PE2/Shift'];
test.assertEqual(get_param(shift, 'shift_bits'), 'ii');
set_param(shift, 'shift_bits', '0');
verify_fringe_fork(test, path, original);
test.verifyEqual(get_param(shift, 'shift_bits'), '0');
set_param(shift, 'shift_bits', 'ii');
test.assertEqual(fringe_library_source(path), 'casper_library_delays/finedelay_fstop_prog_cordic');

length_constant = [path '/Fringe_sub_blk1/FFT_Length1'];
set_param(length_constant, 'const', '511');
verify_fringe_fork(test, path, original);
test.verifyEqual(get_param(length_constant, 'const'), '511');
end

function testCordicNondefaultStagesAreStock(test)
[path, ~, cleanup] = editable_fringe(test, 'finedelay_fstop_prog_cordic', 'none', 7);
test.verifyEqual(get_param([path '/CORDIC_SINCOS1'], 'prev_stages'), '7');
test.verifyEqual(get_param([path '/Input_Del1'], 'latency'), '20');
end

function testCordicMixedTemplateLatencyIsPreserved(test)
[path, original, cleanup] = editable_fringe(test, 'finedelay_fstop_prog_cordic', 'none', 7);
delay = [path '/Input_Del1'];
test.assertEqual(get_param(delay, 'latency'), '20');
set_param(delay, 'latency', '22');
verify_fringe_fork(test, path, original);
test.verifyEqual(get_param(delay, 'latency'), '22');
test.verifyEqual(get_param([path '/Input_Del2'], 'latency'), '20');
end

function testCordicEqualButIndependentBindingsArePreserved(test)
[path, original, cleanup] = editable_fringe(test, 'finedelay_fstop_prog_cordic', 'none');
ws = get_param(test.TestData.model, 'ModelWorkspace');
assignin(ws, 'laneTrim', 0);
delay = [path '/Input_Del1'];
test.assertEqual(get_param(delay, 'latency'), '22');
set_param(delay, 'latency', '22 + laneTrim');
test.assertEqual(slResolve(get_param(delay, 'latency'), delay, 'expression'), 22);
verify_fringe_fork(test, path, original);
test.verifyEqual(get_param(delay, 'latency'), '22 + laneTrim');
set_param(delay, 'latency', '22');

shift = [path '/CORDIC_SINCOS1/CORDIC Fine Angle PE/CORDIC PE1/Shift'];
test.assertEqual(get_param(shift, 'shift_bits'), 'ii');
test.assertEqual(slResolve('ii', shift, 'expression'), 0);
set_param(shift, 'shift_bits', '0');
verify_fringe_fork(test, path, original);
test.verifyEqual(get_param(shift, 'shift_bits'), '0');
end

function testInactiveLutPortConstraintIsPreserved(test)
[path, original, cleanup] = editable_fringe(test, 'finedelay_fstop_prog', 'inactive');
port = [path '/pol0_in'];
set_param(port, 'PortDimensions', '4');
verify_fringe_fork(test, path, original);
test.verifyEqual(get_param(port, 'PortDimensions'), '4');
end

function testCordicNestedPortConstraintIsPreserved(test)
[path, original, cleanup] = editable_fringe(test, 'finedelay_fstop_prog_cordic', 'none');
port = [path '/CORDIC_SINCOS1/CORDIC Fine Angle PE/x'];
set_param(port, 'PortDimensions', '4');
verify_fringe_fork(test, path, original);
test.verifyEqual(get_param(port, 'PortDimensions'), '4');
end

function testFringeOwnerCallbackIsPreserved(test)
[path, original, cleanup] = editable_fringe(test, 'finedelay_fstop_prog', 'inactive');
set_param(path, 'StartFcn', 'disp(1);');
verify_fringe_fork(test, path, original);
test.verifyEqual(get_param(path, 'StartFcn'), 'disp(1);');
end

function testFringePortCallbackIsPreserved(test)
[path, original, cleanup] = editable_fringe(test, 'finedelay_fstop_prog', 'inactive');
port = [path '/pol0_in'];
set_param(port, 'StartFcn', 'disp(1);');
verify_fringe_fork(test, path, original);
test.verifyEqual(get_param(port, 'StartFcn'), 'disp(1);');
end

function testFringeMaskCallbackIsPreserved(test)
[path, original, cleanup] = editable_fringe(test, 'finedelay_fstop_prog', 'inactive');
mask = Simulink.Mask.get(path);
mask.getParameter('fft_len').Callback = 'disp(1);';
verify_fringe_fork(test, path, original);
test.verifyEqual(strtrim(mask.getParameter('fft_len').Callback), 'disp(1);');
end

function testFringePortDesignRangeIsPreserved(test)
[path, original, cleanup] = editable_fringe(test, 'finedelay_fstop_prog', 'inactive');
port = [path '/theta_fract'];
set_param(port, 'OutMin', '-1');
verify_fringe_fork(test, path, original);
test.verifyEqual(get_param(port, 'OutMin'), '-1');
clear cleanup

[path, original, cleanup] = editable_fringe(test, 'finedelay_fstop_prog', 'inactive');
port = [path '/theta_fract'];
set_param(port, 'OutMax', '1');
verify_fringe_fork(test, path, original);
test.verifyEqual(get_param(port, 'OutMax'), '1');
end

function testStockUnlinkedLutIsPreserved(test)
[path, original, cleanup] = editable_fringe(test, 'finedelay_fstop_prog', 'inactive');
set_param(path, 'LinkStatus', 'none');
test.assertEqual(get_param(path, 'StaticLinkStatus'), 'none');
verify_fringe_fork(test, path, original);
test.verifyEqual(get_param(path, 'StaticLinkStatus'), 'none');
end

function testMalformedCordicDoesNotStopSiblingUpgrade(test)
[path, original, cleanup] = editable_fringe(test, 'finedelay_fstop_prog_cordic', 'none');
pe = [path '/CORDIC_SINCOS1/CORDIC Fine Angle PE'];
delete_block_lines(pe);
delete_block(pe);
gain = add_block('built-in/Gain', pe, 'Gain', '1.25');
verify_fringe_fork_and_upgrade_sibling(test, path, original);
test.verifyEqual(get_param(pe, 'Handle'), gain);
test.verifyEqual(get_param(pe, 'Gain'), '1.25');
end

function testHugeCordicStagesDoNotStopSiblingUpgrade(test)
[path, original, cleanup] = editable_fringe(test, 'finedelay_fstop_prog_cordic', 'none');
parent = get_param(path, 'Parent');
template = [parent '/FrozenTemplate'];
source = 'casper_library_delays/finedelay_fstop_prog_cordic';
template_handle = add_block(source, template);
if ~strcmp(get_param(template, 'StaticLinkStatus'), 'none')
    set_param(template, 'LinkStatus', 'none');
end
set_param(template, 'MaskInitialization', '');
test.assertEqual(get_param(template, 'fft_len'), '1024');
test.assertEqual(fringe_library_source(template), source);
set_param(path, 'stages', '2^45');
set_param(template, 'stages', '2^45');
test.assertEmpty(fringe_library_source(template));
verify_fringe_fork_and_upgrade_sibling(test, path, original);
test.verifyEqual(get_param(path, 'stages'), '2^45');
test.verifyEqual(get_param(template, 'Handle'), template_handle);
test.verifyEqual(get_param(template, 'stages'), '2^45');
end

function verify_fringe_fork_and_upgrade_sibling(test, path, original)
parent = get_param(path, 'Parent');
pipe = legacy_pipeline(parent, 'Pipe', '3');
test.assertFalse(ismember('csp_latency', get_param(pipe, 'MaskNames')));
verify_fringe_fork(test, path, original);
test.verifyEqual(get_param(pipe, 'csp_latency'), '3');
end

function testRedrawnLutLaneCountsAreStock(test)
source = 'casper_library_delays/finedelay_fstop_prog';
for lanes = [1 2 4]
    path = sprintf('%s/Lut%d', test.TestData.model, lanes);
    fft_len = 8;
    if lanes == 4, fft_len = 16; end
    add_block(source, path);
    set_param(path, 'LinkStatus', 'inactive');
    set_param(path, 'n_input', num2str(lanes), 'fft_len', num2str(fft_len));
    get_param(path, 'MaskWSVariables');
    ports = get_param(path, 'PortHandles');
    test.assertNumElements(ports.Inport, 5 + lanes);
    test.assertNumElements(ports.Outport, 1 + lanes);
    test.assertEqual(get_param(path, 'StaticLinkStatus'), 'inactive');
    test.verifyEqual(fringe_library_source(path), source);
    test.verifyEqual(fringe_library_source(path, source), source);
end
end

function testCustomizedInactiveLutFringeIsPreserved(test)
[path, original, cleanup] = editable_fringe(test, 'finedelay_fstop_prog', 'inactive');
delete_line(path, 'ri_to_c1/1', 'out0/1');
calibration = add_block('built-in/Gain', [path '/Calibration'], 'Gain', '1.25');
add_line(path, 'ri_to_c1/1', 'Calibration/1');
add_line(path, 'Calibration/1', 'out0/1');
verify_fringe_fork(test, path, original);
test.verifyEqual(get_param(path, 'StaticLinkStatus'), 'inactive');
test.verifyEqual(get_param([path '/Calibration'], 'Handle'), calibration);
test.verifyEqual(get_param(calibration, 'Gain'), '1.25');
end

function [path, original, cleanup] = editable_fringe(test, type, status, stages)
if nargin < 4, stages = 9; end
parent = [test.TestData.model '/Parent'];
add_block('built-in/Subsystem', parent);
cleanup = onCleanup(@() delete_block(parent));
path = [parent '/Fringe'];
source = ['casper_library_delays/' type];
original = add_block(source, path);
if ~strcmp(get_param(path, 'StaticLinkStatus'), status)
    set_param(path, 'LinkStatus', status);
end
if strcmp(type, 'finedelay_fstop_prog_cordic')
    set_param(path, 'fft_len', '8', 'stages', num2str(stages));
    get_param(path, 'MaskWSVariables');
    if stages ~= 9
        get_param([path '/CORDIC_SINCOS1'], 'MaskWSVariables');
        get_param([path '/CORDIC_SINCOS2'], 'MaskWSVariables');
    end
end
set_param(path, 'MaskInitialization', '');
test.assertEqual(fringe_library_source(path), source);
end

function verify_fringe_fork(test, path, original)
test.assertEmpty(fringe_library_source(path));
wiring = input_wiring(path);
update_casper_block(path);
test.verifyEqual(get_param(path, 'Handle'), original);
test.verifyEqual(input_wiring(path), wiring);
update_casper_blocks(get_param(path, 'Parent'));
test.verifyEqual(get_param(path, 'Handle'), original);
test.verifyEqual(input_wiring(path), wiring);
end

function testCustomizedInactiveFringeSubBlkIsPreserved(test)
mdl = test.TestData.model;
parent = [mdl '/Parent'];
add_block('built-in/Subsystem', parent);
path = [parent '/Fringe'];
original = add_block('casper_library_delays/finedelay_fstop_prog_cordic', path);
if ~strcmp(get_param(path, 'StaticLinkStatus'), 'none')
    set_param(path, 'LinkStatus', 'none');
end
set_param(path, 'n_input', '2', 'fft_len', '8');
get_param(path, 'MaskWSVariables');
set_param(path, 'MaskInitialization', '');
test.assertNotEmpty(fringe_library_source(path));
sub = [path '/Fringe_sub_blk1'];
if ~strcmp(get_param(sub, 'StaticLinkStatus'), 'inactive')
    set_param(sub, 'LinkStatus', 'inactive');
end
dly = [sub '/Delay3'];
delete_line(sub, 'Fringe_Theta_Cnt/1', 'Delay3/1');
delete_line(sub, 'Delay3/1', 'Reinterpret/1');
delete_block(dly);
calibration = add_block('built-in/Subsystem', dly);
add_block('built-in/Inport', [dly '/in']);
add_block('built-in/Gain', [dly '/gain'], 'Gain', '2');
add_block('built-in/Outport', [dly '/out']);
add_line(dly, 'in/1', 'gain/1');
add_line(dly, 'gain/1', 'out/1');
add_line(sub, 'Fringe_Theta_Cnt/1', 'Delay3/1');
add_line(sub, 'Delay3/1', 'Reinterpret/1');
wiring = input_wiring(sub);
test.verifyEmpty(fringe_library_source(path));

for bulk = [false true]
    if bulk, update_casper_blocks(parent); else, update_casper_block(path); end
    test.verifyEqual(get_param(path, 'Handle'), original);
    test.verifyEqual(get_param(dly, 'Handle'), calibration);
    test.verifyEqual(get_param([dly '/gain'], 'Gain'), '2');
    test.verifyEqual(input_wiring(sub), wiring);
end
end

function testBulkCanonicalFringeDefinitionIsPreserved(test)
for type = {'finedelay_fstop_prog', 'finedelay_fstop_prog_cordic'}
    path = ['casper_library_delays/' type{1}];
    names = get_param(path, 'Blocks');
    children = strcat([path '/'], names);
    handles = get_param(children, 'Handle');
    wiring = input_wiring(path);
    dirty = get_param(bdroot(path), 'Dirty');
    update_casper_blocks(get_param(path, 'Handle'));
    test.verifyEqual(get_param(path, 'Blocks'), names);
    test.verifyEqual(get_param(children, 'Handle'), handles);
    test.verifyEqual(input_wiring(path), wiring);
    test.verifyEqual(get_param(bdroot(path), 'Dirty'), dirty);
end
end

function testInactivePipelineProvenanceInBothUpdaters(test)
mdl = test.TestData.model;
source = 'casper_library_delays/pipeline';
for bulk = [false true]
    parent = sprintf('%s/Parent%d', mdl, bulk);
    add_block('built-in/Subsystem', parent);
    pipe = linked_legacy_pipeline(parent, 'Pipe');
    test.assertEqual(get_param(pipe, 'StaticLinkStatus'), 'inactive');
    ancestor = get_param(pipe, 'AncestorBlock');
    test.assertEqual(inactive_casper_source(pipe, ancestor), source);
    % Exercise the fallback whenever this release exposes SourceBlock on
    % the saved fixture, including when it also exposes AncestorBlock.
    saved = '';
    if isfield(get_param(pipe, 'ObjectParameters'), 'SourceBlock'), saved = get_param(pipe, 'SourceBlock'); end
    test.verifyEqual(inactive_casper_source(pipe, '', '', ''), '');
    test.verifyEqual(inactive_casper_source(pipe, [], '', ''), source);
    test.verifyEqual(inactive_casper_source(pipe, '', '', saved), casper_library_forwarding_table(saved));
    sources = drive_inputs(pipe, {'d'});
    sinks = branch_outputs(pipe, {'q'});
    if bulk
        update_casper_blocks(parent);
    else
        update_casper_block(pipe);
    end
    test.verifyEqual(get_param(pipe, 'csp_latency'), '3');
    verify_ports(test, pipe, {'d'}, sources, {'q'}, sinks);
end
end

function testSourceOnlyLegacyPipelineInBothUpdaters(test)
exercise_source_only_pipeline(test, 'latency', false);
end

function testSourceOnlyModernPipelineInBothUpdaters(test)
exercise_source_only_pipeline(test, 'csp_latency', false);
end

function testSourceOnlyPipelineRestoresMaskedParentExpression(test)
exercise_source_only_pipeline(test, 'latency', true);
end

function testSourceOnlyModernPipelineRestoresMaskedParentExpression(test)
exercise_source_only_pipeline(test, 'csp_latency', true);
end

function testSourceOnlyModernPipelineSiblingsStageTogether(test)
mdl = test.TestData.model;
[historical, library_cleanup] = temporary_historical_delay('pipeline');
set_param(historical, 'MaskInitialization', '');
[filename, model_cleanup] = temporary_model_file(mdl);
parent = [mdl '/Parent'];
add_block('built-in/Subsystem', parent);
mask = Simulink.Mask.create(parent);
mask.SelfModifiable = 'on';
mask.Initialization = 'tap1 = uint8(3); tap2 = uint8(4);';
names = {'Pipe1', 'Pipe2'};
for k = 1:2
    pipe = [parent '/' names{k}];
    add_block(historical, pipe, 'csp_latency', sprintf('tap%d', k));
    drive_inputs(pipe, {'d'});
    branch_outputs(pipe, {'q'});
end
init = [mask.Initialization ' p1 = [gcb ''/Pipe1'']; p2 = [gcb ''/Pipe2'']; ' ...
    'modern1 = ismember(''csp_latency'', get_param(p1, ''MaskNames'')); ' ...
    'modern2 = ismember(''csp_latency'', get_param(p2, ''MaskNames'')); ' ...
    'if modern1 || modern2, assert(modern1 && modern2, ''Stage both pipelines together.''); ' ...
    'if ~same_state(gcb, ''taps'', [tap1 tap2]), ' ...
    'set_param(p1, ''csp_latency'', ''uint8(3)''); set_param(p2, ''csp_latency'', ''uint8(4)''); ' ...
    'save_state(gcb, ''taps'', [tap1 tap2]); end; end'];
save_state(parent, 'taps', uint8([3 4]));
mask.Initialization = init;
save_system(mdl, filename);
close_system(mdl, 0);
delete_block(historical);
load_system(filename);
for k = 1:2, assert_source_only(test, [parent '/' names{k}], historical); end
wiring = input_wiring(parent);
update_casper_blocks(parent, 'Name', '^Pipe[12]$');
test.verifyEqual(input_wiring(parent), wiring);
test.verifyEqual(get_param(parent, 'MaskInitialization'), init);
for k = 1:2
    pipe = [parent '/' names{k}];
    test.verifyEqual(get_param(pipe, 'csp_latency'), sprintf('tap%d', k));
    test.verifyEqual(mask_workspace_value(pipe, 'csp_latency'), uint8(k+2));
    verify_edge(test, pipe, sprintf('Register%d', k+1), 1, 'q', 1);
end
clear model_cleanup library_cleanup
end

function exercise_source_only_pipeline(test, field, masked)
mdl = test.TestData.model;
[historical, library_cleanup] = temporary_historical_delay('pipeline');
if strcmp(field, 'latency'), make_latency_only(historical, '1'); end
set_param(historical, 'MaskInitialization', '');
[filename, model_cleanup] = temporary_model_file(mdl);
expression = '3';
init = '';
if masked
    expression = 'localTap';
    init = ['localTap = uint8(3); p = [gcb ''/Pipe'']; ' ...
        'if ismember(''csp_latency'', get_param(p, ''MaskNames'')), ' ...
        'if ~same_state(gcb, ''localTap'', localTap), set_param(p, ''csp_latency'', ''uint8(3)''); ' ...
        'save_state(gcb, ''localTap'', localTap); end; end'];
end
for bulk = [false true]
    parent = sprintf('%s/Parent%d', mdl, bulk);
    add_block('built-in/Subsystem', parent);
    pipe = [parent '/Pipe'];
    add_block(historical, pipe);
    if masked
        mask = Simulink.Mask.create(parent);
        mask.SelfModifiable = 'on';
        % Establish the saved expression before enabling the writing callback.
        mask.Initialization = 'localTap = uint8(3);';
    end
    mask_param_set(pipe, field, expression);
    test.assertEqual(get_param(pipe, 'StaticLinkStatus'), 'resolved');
    drive_inputs(pipe, {'d'});
    branch_outputs(pipe, {'q'});
    if masked
        save_state(parent, 'localTap', uint8(3));
        mask.Initialization = init;
    end
end
save_system(mdl, filename);
close_system(mdl, 0);
delete_block(historical);
load_system(filename);
for bulk = [false true]
    parent = sprintf('%s/Parent%d', mdl, bulk);
    pipe = [parent '/Pipe'];
    assert_source_only(test, pipe, historical);
    [~, saved_names, saved_values] = unresolved_casper_mask(pipe);
    test.assertEqual(saved_values(strcmp(saved_names, field)), {expression});
    sources = get_param([pipe '_d_source'], 'PortHandles');
    first = get_param([pipe '_q_sink1'], 'PortHandles');
    second = get_param([pipe '_q_sink2'], 'PortHandles');
    if bulk, update_casper_blocks(parent); else, update_casper_block(pipe); end
    test.verifyEqual(get_param(pipe, 'csp_latency'), expression);
    if masked
        test.verifyEqual(mask_workspace_value(pipe, 'csp_latency'), uint8(3));
        test.verifyEqual(get_param(parent, 'MaskInitialization'), init);
    else
        test.verifyEqual(mask_workspace_value(pipe, 'csp_latency'), 3);
    end
    verify_edge(test, pipe, 'Register2', 1, 'q', 1);
    verify_ports(test, pipe, {'d'}, sources.Outport, {'q'}, [first.Inport second.Inport]);
end
clear model_cleanup library_cleanup
end

function testSourceOnlyPipelineMissingLatencyIsPreserved(test)
mdl = test.TestData.model;
[historical, library_cleanup] = temporary_historical_delay('pipeline');
set_param(historical, 'MaskInitialization', '');
mask = Simulink.Mask.get(historical);
mask.removeParameter('csp_latency');
mask.addParameter('Type', 'edit', 'Name', 'other', 'Value', '1');
[filename, model_cleanup] = temporary_model_file(mdl);
parent = [mdl '/Parent'];
add_block('built-in/Subsystem', parent);
pipe = [parent '/Pipe'];
add_block(historical, pipe, 'other', '2');
drive_inputs(pipe, {'d'});
branch_outputs(pipe, {'q'});
save_system(mdl, filename);
close_system(mdl, 0);
delete_block(historical);
load_system(filename);
assert_source_only(test, pipe, historical);
original = get_param(pipe, 'Handle');
wiring = input_wiring(parent);
test.verifyError(@() update_casper_block(pipe), 'casper:pipelineUpgradeIncomplete');
test.verifyError(@() update_casper_blocks(parent), 'casper:pipelineUpgradeIncomplete');
test.verifyEqual(get_param(pipe, 'Handle'), original);
test.verifyEqual(input_wiring(parent), wiring);
clear model_cleanup library_cleanup
end

function testSourceOnlyFringeUsesSavedGeometry(test)
mdl = test.TestData.model;
[historical, library_cleanup] = temporary_historical_delay('finedelay_fstop_prog');
set_param(historical, 'MaskInitialization', '');
[filename, model_cleanup] = temporary_model_file(mdl);
parent = [mdl '/Parent'];
add_block('built-in/Subsystem', parent);
mask = Simulink.Mask.create(parent);
mask.Initialization = 'bins = uint16(6);';
path = [parent '/Fringe'];
add_block(historical, path, 'fft_len', 'bins', 'n_input', 'uint8(2)');
save_system(mdl, filename);
close_system(mdl, 0);
delete_block(historical);
load_system(filename);
assert_source_only(test, path, historical);
original = get_param(path, 'Handle');
test.verifyError(@() update_casper_block(path), 'casper:fringeGeometry');
test.verifyError(@() update_casper_blocks(parent), 'casper:fringeGeometry');
test.verifyEqual(get_param(path, 'Handle'), original);
clear model_cleanup library_cleanup
end

function testCleaningParentRedraw(test)
exercise_parent_redraw(test, 'all');
end

function testFailedParentRedrawRestoresGraph(test)
exercise_parent_redraw(test, 'failure');
end

function testRejectsSourcePreCopyBeforeRedraw(test)
exercise_parent_redraw(test, 'precopy-reject');
end

function testRejectsLinkedPreCopyWithoutRefreshingSibling(test)
exercise_parent_redraw(test, 'linked-precopy-reject');
end

function testFilteredStructuralSiblings(test)
exercise_parent_redraw(test, 'filtered');
end

function testFilteredStructuralSiblingsWithExplicitWrites(test)
exercise_parent_redraw(test, 'filtered-configure');
end

function testDirectStructuralSibling(test)
exercise_parent_redraw(test, 'direct');
end

function testDirectFortyGbePipeline(test)
load_system('xps_library');
parent = [test.TestData.model '/Net'];
add_block('xps_library/IO/forty_gbe', parent, 'input_pipeline_delay', '3', ...
    'debug_dis_all', 'on', 'rxsnaplen', '0 - no snap', 'txsnaplen', '0 - no snap');
get_param(parent, 'MaskWSVariables');
mask = Simulink.Mask.get(parent);
delay_param = mask.getParameter('input_pipeline_delay');
test.assertEqual(delay_param.Tunable, 'off');
forty_gbe_mask(parent);
pipe = [parent '/pipeline_led_up'];
if ismember('csp_latency', get_param(pipe, 'MaskNames'))
    make_latency_only(pipe, get_param(pipe, 'csp_latency'));
end
% get_param(pipe, 'latency') can resolve to the built-in subsystem parameter.
expression = mask_param_get(pipe, 'latency');
latency = mask_workspace_value(pipe, 'latency');
gateways = find_system(parent, 'SearchDepth', 1, 'LookUnderMasks', 'all', 'FollowLinks', 'on', ...
    'RegExp', 'on', 'MaskType', '^Gateway (In|Out) Block$');
handles = get_param(gateways, 'Handle');
led = clear_name([parent '_led_up']);
test.assertTrue(ismember([parent '/' led], gateways));
verify_edge(test, parent, led, 1, 'pipeline_led_up', 1);
before = input_wiring(parent);
% A different gateway on the same pipeline input is a real wiring change.
init = get_param(parent, 'MaskInitialization');
swap = ['if ~strcmp(bdroot(gcb),''' test.TestData.model '''), ' ...
    'delete_line(gcb,[clear_name([gcb ''_led_up'']) ''/1''],''pipeline_led_up/1''); ' ...
    'add_line(gcb,[clear_name([gcb ''_led_tx'']) ''/1''],''pipeline_led_up/1''); end'];
set_param(parent, 'MaskInitialization', sprintf('%s\n%s', init, swap));
try
    update_casper_block(pipe);
    test.assertFail('The trial connected LED TX to the link-up pipeline.');
catch failure
    test.assertEqual(failure.identifier, 'casper:parentRedraw');
    test.verifyEmpty(failure.cause); % topology mismatch after a successful callback
end
test.verifyEqual(mask_param_get(pipe, 'latency'), expression);
test.verifyEqual(input_wiring(parent), before);
set_param(parent, 'MaskInitialization', init);
update_casper_block(pipe);
test.verifyEqual(get_param(pipe, 'csp_latency'), expression);
test.verifyEqual(mask_workspace_value(pipe, 'csp_latency'), latency);
test.verifyEqual(get_param(gateways, 'Handle'), handles);
test.verifyEqual(input_wiring(parent), before);
end

function edges = input_wiring(parent)
% Snapshot live endpoint paths and ordinals, including every fan-out sink.
edges = cell(0, 4);
names = get_param(parent, 'Blocks');
for k = 1:numel(names)
    child = [parent '/' strrep(names{k}, '/', '//')];
    ports = get_param(child, 'PortHandles');
    for n = 1:numel(ports.Inport)
        source = line_driver(ports.Inport(n));
        if source ~= -1
            edges(end+1,:) = {get_param(source, 'Parent'), get_param(source, 'PortNumber'), child, n};
        end
    end
end
edges = sortrows(edges);
end

function testRejectsFilteredStructuralSiblings(test)
exercise_parent_redraw(test, 'filtered-reject');
end

function testRejectsDirectStructuralSibling(test)
exercise_parent_redraw(test, 'direct-reject');
end

function exercise_parent_redraw(test, selection)
mdl = test.TestData.model;
partial = startsWith(selection, 'filtered') || startsWith(selection, 'direct');
if partial, update_cleanup = attach_sysgen_hub(mdl); end
ws = get_param(mdl, 'ModelWorkspace');
assignin(ws, 'tapSetting', uint8(3));
assignin(ws, 'siblingGain', uint16(7));
sibling = add_block('built-in/Gain', [mdl '/Sibling'], 'Gain', 'siblingGain');
add_block('built-in/Constant', [mdl '/SiblingGround'], 'Value', 'uint16(0)', 'OutDataTypeStr', 'uint16');
add_block('built-in/Terminator', [mdl '/SiblingTerminator']);
add_line(mdl, 'SiblingGround/1', 'Sibling/1');
add_line(mdl, 'Sibling/1', 'SiblingTerminator/1');
outer = [mdl '/Outer'];
add_block('built-in/Subsystem', outer);
outer_mask = Simulink.Mask.create(outer);
outer_mask.addParameter('Type', 'edit', 'Name', 'outerTap', 'Value', 'tapSetting', 'Evaluate', 'on', 'Tunable', 'off');
template = [outer '/Template'];
add_block('built-in/Subsystem', template);
mask = Simulink.Mask.create(template);
mask.SelfModifiable = 'on';
mask.addParameter('Type', 'edit', 'Name', 'tap', 'Value', 'outerTap', 'Evaluate', 'on', 'Tunable', 'off');
mask.Initialization = 'localTap = tap;';
io = linked_legacy_pipeline(template, 'io_delay');
we = linked_legacy_pipeline(template, 'we_delay');
mask_param_set(io, 'latency', 'localTap');
mask_param_set(we, 'latency', 'double(localTap)+1');
% Force mask evaluation on copy, including during migration staging.
set_param(io, 'MaskRunInitForIconRedraw', 'on', 'CopyFcn', ...
    ['assert(isequal(mask_workspace_value(gcb,''latency''),uint8(3))); ' ...
     'assignin(get_param(bdroot(gcb),''ModelWorkspace''),''evaluated_copy'',true);']);
add_block('built-in/Inport', [template '/in']);
add_block('built-in/Outport', [template '/out']);
add_block('built-in/Terminator', [template '/branch']);
add_line(template, 'in/1', 'io_delay/1');
add_line(template, 'io_delay/1', 'we_delay/1');
add_line(template, 'we_delay/1', 'out/1');
add_line(template, 'io_delay/1', 'branch/1');
action = 'add_line(gcb,''io_delay/1'',''branch/1''); clean_blocks(gcb);';
if ismember(selection, {'failure', 'precopy-reject'})
    action = 'clean_blocks(gcb); error(''test:redraw'', ''failed after cleaning'');';
end
compatible = ismember(selection, {'filtered', 'direct', 'filtered-configure'});
if strcmp(selection, 'filtered-configure')
    configure = ['set_param(p,''csp_latency'',''localTap''); ' ...
        'set_param(w,''MaskValues'',{''double(localTap)+1''}); '];
elseif compatible
    configure = '';
else
    configure = ['set_param(p,''csp_latency'',''3''); set_param(w,''csp_latency'',''4''); ' ...
        'delete_block(p); add_block(''casper_library_delays/pipeline'',p,''csp_latency'',''3''); '];
end
callback = ['localTap = tap; p = [gcb ''/io_delay'']; w = [gcb ''/we_delay'']; ' ...
    'if ~same_state(gcb,''tap'',tap) && (ismember(''csp_latency'',get_param(p,''MaskNames'')) || ' ...
    'ismember(''csp_latency'',get_param(w,''MaskNames''))), delete_lines(gcb); ' ...
    'assignin(get_param(bdroot(gcb),''ModelWorkspace''),''did_redraw'',true); ' ...
    'assignin(get_param(bdroot(gcb),''ModelWorkspace''),''siblingGain'',uint16(29)); ' configure ...
    'add_line(gcb,''in/1'',''io_delay/1''); add_line(gcb,''io_delay/1'',''we_delay/1''); ' ...
    'add_line(gcb,''we_delay/1'',''out/1''); ' action ' end; save_state(gcb,''tap'',tap);'];
mask.Initialization = callback;
parent = [outer '/Parent'];
add_block(template, parent);
delete_block(template);
io = [parent '/io_delay'];
we = [parent '/we_delay'];
original = get_param(parent, 'Handle');
original_io = get_param(io, 'Handle');
ports = get_param(io, 'PortHandles');
set_param(ports.Outport, 'TestPoint', 'on');
outside_in = drive_inputs(parent, {'in'}, partial);
outside_out = branch_outputs(parent, {'out'});
original_we = get_param(we, 'Handle');
branch = get_param([parent '/branch'], 'Handle');
sid = Simulink.ID.getSID(branch);
assignin(ws, 'evaluated_copy', false);
assignin(ws, 'did_redraw', false);
io_field = 'csp_latency';
we_field = 'latency';
save_state(parent, 'tap', uint8(3));
models = loaded_models();
switch selection
    case 'precopy-reject'
        set_param(io, 'PreCopyFcn', 'assignin(get_param(bdroot(gcb),''ModelWorkspace''),''siblingGain'',uint16(29));');
        test.verifyError(@() update_casper_blocks(parent), 'casper:sourcePreCopy');
        test.verifyEqual(get_param(io, 'Handle'), original_io);
        io_field = 'latency';
    case 'linked-precopy-reject'
        [~, name] = fileparts(tempname);
        lib = new_system(matlab.lang.makeValidName(['user_' name]), 'Library');
        [lib_file, cleanup] = temporary_model_file(getfullname(lib));
        set_param(lib, 'Lock', 'off');
        source = [getfullname(lib) '/Sibling'];
        add_block('built-in/Subsystem', source);
        add_block('built-in/Gain', [source '/Original'], 'PreCopyFcn', ...
            ['if getSimulinkBlockHandle(gcb) ~= -1, root = bdroot(gcb); ' ...
             'if ~bdIsLibrary(root), assignin(get_param(root,''ModelWorkspace''),''siblingGain'',uint16(29)); end, end']);
        save_system(lib, lib_file);
        linked = add_block(source, [parent '/Linked']);
        test.assertEqual(get_param(linked, 'StaticLinkStatus'), 'resolved');
        child = [parent '/Linked/Original'];
        child_handle = get_param(child, 'Handle');
        child_sid = Simulink.ID.getSID(child);
        contents = get_param(linked, 'Blocks');
        test.assertEqual(contents, {'Original'});
        add_block('built-in/Ground', [source '/New']);
        test.assertEqual(get_param(linked, 'Blocks'), contents);
        test.assertEqual(getVariable(ws, 'siblingGain'), uint16(7));
        test.verifyError(@() update_casper_block(io), 'casper:sourcePreCopy');
        test.verifyEqual(get_param(linked, 'Blocks'), contents);
        test.verifyEqual(get_param([parent '/Linked'], 'Handle'), linked);
        test.verifyEqual(get_param(child, 'Handle'), child_handle);
        test.verifyEqual(Simulink.ID.getHandle(child_sid), child_handle);
        test.verifyEqual(get_param(io, 'Handle'), original_io);
        io_field = 'latency';
    case 'failure'
        try
            update_casper_blocks(parent);
            test.assertFail('The structural initializer should have failed.');
        catch ex
            test.assertTrue(contains(getReport(ex), 'failed after cleaning'), ex.message);
        end
        test.verifyEqual(get_param(io, 'Handle'), original_io);
        io_field = 'latency';
    case 'all'
        update_casper_blocks(parent);
        we_field = 'csp_latency';
    otherwise
        if startsWith(selection, 'filtered')
            update = @() update_casper_blocks(parent, 'Name', '^io_delay$');
        else
            update = @() update_casper_block(io);
        end
        if compatible
            update();
        else
            test.verifyError(update, 'casper:parentRedraw');
            test.verifyEqual(get_param(io, 'Handle'), original_io);
            io_field = 'latency';
        end
end
test.verifyEqual(loaded_models(), models);
test.verifyEqual(get_param(parent, 'Handle'), original);
test.verifyEqual(Simulink.ID.getHandle(sid), branch);
if strcmp(we_field, 'latency')
    test.verifyEqual(get_param(we, 'Handle'), original_we);
    test.verifyFalse(ismember('csp_latency', get_param(we, 'MaskNames')));
end
test.verifyEqual(getSimulinkBlockHandle([parent ' (original)']), -1);
test.verifyEqual(getSimulinkBlockHandle([parent ' (upgrade)']), -1);
test.verifyFalse(evalin(ws, 'evaluated_copy'));
test.verifyFalse(evalin(ws, 'did_redraw'));
test.verifyEqual(getVariable(ws, 'siblingGain'), uint16(7));
test.verifyEqual(slResolve(get_param(sibling, 'Gain'), sibling), uint16(7));
test.verifyEqual(get_param(parent, 'MaskInitialization'), callback);
test.verifyEqual(mask_param_get(io, io_field), 'localTap');
test.verifyEqual(mask_workspace_value(io, io_field), uint8(3));
test.verifyEqual(mask_param_get(we, we_field), 'double(localTap)+1');
test.verifyEqual(mask_workspace_value(we, we_field), 4);
verify_parent_wiring(test, parent, outside_in, outside_out);
if partial
    % Both a successful mixed upgrade and a rejected selection must leave
    % a parent that can redraw on its next ordinary parameter edit.
    assignin(ws, 'did_redraw', false);
    set_param(parent, 'tap', 'uint8(5)');
    set_param(mdl, 'SimulationCommand', 'update');
    test.verifyEqual(loaded_models(), models);
    test.verifyEqual(evalin(ws, 'did_redraw'), compatible);
    test.verifyEqual(get_param(parent, 'Handle'), original);
    test.verifyEqual(get_param(we, 'Handle'), original_we);
    test.verifyEqual(Simulink.ID.getHandle(sid), branch);
    test.verifyEqual(mask_workspace_value(io, io_field), uint8(5));
    test.verifyEqual(mask_workspace_value(we, we_field), 6);
    verify_edge(test, io, 'Register4', 1, 'q', 1);
    verify_edge(test, we, 'Register5', 1, 'q', 1);
    verify_parent_wiring(test, parent, outside_in, outside_out);
end
ports = get_param(io, 'PortHandles');
test.verifyEqual(get_param(ports.Outport, 'TestPoint'), 'on');
end

function verify_parent_wiring(test, parent, outside_in, outside_out)
verify_edge(test, parent, 'in', 1, 'io_delay', 1);
verify_edge(test, parent, 'io_delay', 1, 'we_delay', 1);
verify_edge(test, parent, 'we_delay', 1, 'out', 1);
verify_edge(test, parent, 'io_delay', 1, 'branch', 1);
verify_ports(test, parent, {'in'}, outside_in, {'out'}, outside_out);
end

function models = loaded_models()
models = sort(find_system('SearchDepth', 0, 'Type', 'block_diagram', 'BlockDiagramType', 'model'));
end

function path = linked_legacy_pipeline(parent, name)
path = [parent '/' name];
add_block('casper_library_delays/pipeline', path);
make_latency_only(path, '3');
end

function make_latency_only(path, depth)
if ~strcmp(get_param(path, 'StaticLinkStatus'), 'none')
    set_param(path, 'LinkStatus', 'inactive');
end
init = 'pipeline_init(gcb, ''latency'', latency);';
if strcmp(get_param(path, 'Mask'), 'on'), set_param(path, 'MaskInitialization', ''); end
try
    % Use the saved-mask interface for the historical parameter name.
    set_param(path, 'Mask', 'on', 'MaskType', 'pipeline', ...
        'MaskPrompts', {'Latency'}, 'MaskStyles', {'edit'}, ...
        'MaskVariables', 'latency=@1;', 'MaskValues', {depth}, ...
        'MaskInitialization', init);
catch failure
    if ~strcmp(failure.identifier, 'Simulink:Masking:ParameterNameClash') && ...
            ~contains(getReport(failure), 'already has a built-in parameter')
        rethrow(failure);
    end
    load_saved_latency_mask(path, depth, init);
end
assert(isequal(get_param(path, 'MaskNames'), {'latency'}), 'The legacy fixture must have exactly one latency parameter.');
end

function load_saved_latency_mask(path, depth, init)
% Serialize a one-block scratch diagram so Simulink can load the legacy
% mask as saved data even when it forbids creating that name interactively.
[~, name] = fileparts(tempname);
model = matlab.lang.makeValidName(['legacy_' name]);
new_system(model);
[model_file, cleanup] = temporary_model_file(model);
source = 'casper_library_delays/pipeline';
fixture = [model '/Pipe'];
status = get_param(path, 'StaticLinkStatus');
if strcmp(status, 'none')
    add_block(source, fixture, 'CopyOption', 'nolink');
else
    assert(strcmp(inactive_casper_source(path, get_param(path, 'AncestorBlock')), source), ...
        'Unexpected source for the legacy pipeline fixture.');
    add_block(source, fixture);
    set_param(fixture, 'LinkStatus', 'inactive');
end
set_param(fixture, 'MaskInitialization', '');
save_system(model, model_file);
close_system(model, 0);

folder = fileparts(model_file);
package = fullfile(folder, 'package');
unzip(model_file, package);
files = dir(fullfile(package, 'simulink', '**', '*.xml'));
for k = 1:numel(files)
    filename = fullfile(files(k).folder, files(k).name);
    xml = fileread(filename);
    if contains(xml, 'csp_latency')
        fid = fopen(filename, 'w', 'n', 'UTF-8');
        assert(fid ~= -1, 'Could not write the scratch mask fixture.');
        close_file = onCleanup(@() fclose(fid));
        fprintf(fid, '%s', strrep(xml, 'csp_latency', 'latency'));
        clear close_file
    end
end
entries = dir(package);
names = {entries.name};
archive = fullfile(folder, 'legacy.zip');
zip(archive, names(~ismember(names, {'.', '..'})), package);
legacy_dir = fullfile(folder, 'legacy');
mkdir(legacy_dir);
legacy_file = fullfile(legacy_dir, [model '.slx']);
movefile(archive, legacy_file);
load_system(legacy_file);

% The parent and all its other children keep their handles and wiring.
[disconnect, reconnect] = subsystem_port_connections(path);
position = get_param(path, 'Position');
orientation = get_param(path, 'Orientation');
parent = get_param(path, 'Parent');
restore_parent = [];
if strcmp(get_param(parent, 'Type'), 'block') && ...
        ismember(get_param(parent, 'MaskType'), {'fft_wideband_real', 'forty_gbe'})
    callback = get_param(parent, 'MaskInitialization');
    if ~isempty(callback)
        set_param(parent, 'MaskInitialization', '');
        restore_parent = onCleanup(@() set_param(parent, 'MaskInitialization', callback));
    end
end
disconnect();
delete_block(path);
add_block(fixture, path, 'Position', position, 'Orientation', orientation);
set_param(path, 'MaskValues', {depth}, 'MaskInitialization', init);
reconnect(path);
clear restore_parent
assert(strcmp(get_param(path, 'StaticLinkStatus'), status), 'The saved fixture changed link provenance.');
end

function testWidebandFftRenewsOwnedPipeline(test)
exercise_wideband_pipeline(test, 'off');
end

function testWidebandFftRenewsCommentedPipeline(test)
exercise_wideband_pipeline(test, 'through');
end

function exercise_wideband_pipeline(test, mode)
[fft, original] = wideband_fft(test.TestData.model);
child = [fft '/in_del_sync_4x'];
test.assertNotEqual(getSimulinkBlockHandle(child), -1);
make_latency_only(child, '1');
test.assertEqual(get_param(child, 'StaticLinkStatus'), 'inactive');
set_param(child, 'Commented', mode);
ports = get_param(child, 'PortHandles');
set_param(ports.Outport, 'TestPoint', 'on');
verify_edge(test, fft, 'sync', 1, 'in_del_sync_4x', 1);
verify_edge(test, fft, 'in00', 1, 'in_del_4x_pol0', 1);
force_reuse(test);
for depth = [3 2]
    set_param(fft, 'input_latency', sprintf('uint8(%d)', depth));
    get_param(fft, 'MaskWSVariables');
    test.verifyEqual(getSimulinkBlockHandle(fft), original);
    test.verifyEqual(get_param(child, 'csp_latency'), num2str(depth));
    test.verifyEqual(get_param(child, 'Commented'), mode);
    ports = get_param(child, 'PortHandles');
    test.verifyEqual(get_param(ports.Outport, 'TestPoint'), 'on');
    previous = 'd';
    for k = 0:depth-1
        reg = sprintf('Register%d', k);
        verify_edge(test, child, previous, 1, reg, 1);
        previous = reg;
    end
    verify_edge(test, child, previous, 1, 'q', 1);
    test.verifyEqual(getSimulinkBlockHandle(sprintf('%s/Register%d', child, depth)), -1);
    verify_wideband_inputs(test, fft);
end
end

function testWidebandFftMigratesDrawKey(test)
fft = wideband_fft(test.TestData.model);
% Keep the old key and missing edge in place until the explicit redraw.
set_param(fft, 'MaskInitialization', '');
args = {'FFTSize', 6, 'n_inputs', 2, 'n_streams', 1, 'input_latency', 1};
fft_wideband_real_init(fft, args{:});
data = get_param(fft, 'UserData');
defaults = data.parameters.defaults;
version = find(strcmp(defaults(1:2:end), 'block_version'));
test.assertNumElements(version, 1);
old_defaults = defaults;
old_defaults(2*version-1:2*version) = [];
delete_line(fft, 'sync/1', 'in_del_sync_4x/1');
old_key = data.state_snapshot;
old_key{2} = old_defaults;
save_state(fft, old_key{:});
test.assertTrue(same_state(fft, old_key{:}));
ports = get_param([fft '/in_del_sync_4x'], 'PortHandles');
test.assertEqual(get_param(ports.Inport, 'Line'), -1);
fft_wideband_real_init(fft, args{:});
verify_wideband_inputs(test, fft);
test.assertTrue(same_state(fft, data.state_snapshot{:}));
test.verifyEqual(get_param(fft, 'UserData').state, data.state);
end

function testWidebandFftRecoversDrawState(test)
[fft, original] = wideband_fft(test.TestData.model);
% Seed the saved vector with an ordinary mask edit, then use the lookup
% from fft_wideband_real_test, as on a block upgraded from that mask.
spec = [0 1 2 0 2 1];
set_param(fft, 'mult_spec', mat2str(spec));
get_param(fft, 'MaskWSVariables');
expression = 'getfield( getfield( get_param( gcb,''UserData'' ), ''parameters''),''mult_spec'')';
set_param(fft, 'mult_spec', expression);
test.assertEqual(mask_workspace_value(fft, 'mult_spec'), spec);
baseline = get_param(fft, 'UserData');
test.assertEqual(baseline.parameters.mult_spec, spec);
test.assertNotEmpty(baseline.state);

% Reserve the of path so both the async edit and Simulink's synchronous
% rollback fail after the pipeline swap and before rebuilding the wires.
child = [fft '/in_del_sync_4x'];
make_latency_only(child, '1');
ports = get_param(child, 'PortHandles');
set_param(get_param(ports.Outport, 'Line'), 'Name', 'legacy_sync');
set_param(ports.Outport, 'TestPoint', 'on', 'DataLogging', 'on', ...
    'DataLoggingNameMode', 'Custom', 'DataLoggingName', 'logged_sync');
fault = add_block('built-in/Ground', [fft '/en']);
set_param(fault, 'Commented', 'on');
delete_block_lines([fft '/of']);
delete_block([fft '/of']);
of_fault = add_block('built-in/Ground', [fft '/of']);
set_param(of_fault, 'Commented', 'on');
for attempt = 1:2
    failed = false;
    try
        set_param(fft, 'async', 'on', 'input_latency', num2str(attempt+1));
        get_param(fft, 'MaskWSVariables');
    catch ex
        diagnostic = getReport(ex);
        test.assertTrue(contains(diagnostic, [fft '/of']) && ...
            contains(lower(diagnostic), 'already exists'), diagnostic);
        failed = true;
    end
    test.assertTrue(failed);
    test.assertTrue(ismember('csp_latency', get_param(child, 'MaskNames')));
    ports = get_param(child, 'PortHandles');
    test.assertEqual(get_param(ports.Inport, 'Line'), -1);
    pending = get_param(fft, 'UserData');
    test.assertEmpty(pending.state);
    test.assertEqual(pending.parameters, baseline.parameters);
    test.assertNotEmpty(pending.pending_pipeline_signals);
end
delete_block(fault);
delete_block(of_fault);
% The failed edit may have restored the original dialog strings.
set_param(fft, 'async', 'off', 'input_latency', '(1)');
set_param(fft, 'async', 'off', 'input_latency', '1');
test.verifyEqual(mask_workspace_value(fft, 'mult_spec'), spec);
test.verifyEqual(get_param(fft, 'mult_spec'), expression);
test.verifyEqual(mask_workspace_value([fft '/fft_biplex_real_4x'], 'mult_spec'), spec(1:4));
test.verifyEqual(mask_workspace_value([fft '/fft_direct'], 'mult_spec'), spec(5:6));
test.verifyEqual(get_param(fft, 'Handle'), original);
verify_wideband_inputs(test, fft);
verify_edge(test, fft, 'of_or', 1, 'of', 1);
verify_edge(test, child, 'd', 1, 'Register0', 1);
verify_edge(test, child, 'Register0', 1, 'q', 1);
ports = get_param(child, 'PortHandles');
test.verifyEqual(get_param(ports.Outport, 'TestPoint'), 'on');
test.verifyEqual(get_param(ports.Outport, 'DataLogging'), 'on');
test.verifyEqual(get_param(ports.Outport, 'DataLoggingNameMode'), 'Custom');
test.verifyEqual(get_param(ports.Outport, 'DataLoggingName'), 'logged_sync');
test.verifyEqual(get_param(get_param(ports.Outport, 'Line'), 'Name'), 'legacy_sync');
test.verifyEqual(get_param(fft, 'UserData'), baseline);
end

function [fft, original] = wideband_fft(mdl)
load_system('casper_library_ffts');
fft = [mdl '/FFT'];
original = add_block('casper_library_ffts/fft_wideband_real', fft, ...
    'FFTSize', '6', 'n_inputs', '2', 'n_streams', '1', 'input_latency', '1', 'async', 'off');
get_param(fft, 'MaskWSVariables');
end

function verify_wideband_inputs(test, fft)
verify_edge(test, fft, 'sync', 1, 'in_del_sync_4x', 1);
verify_edge(test, fft, 'in_del_sync_4x', 1, 'fft_biplex_real_4x', 1);
for k = 0:3
    delay = sprintf('in_del_4x_pol%d', k);
    verify_edge(test, fft, sprintf('in0%d', k), 1, delay, 1);
    verify_edge(test, fft, delay, 1, 'fft_biplex_real_4x', k+3);
end
end

function testForcedFftGrowth(test)
mdl = test.TestData.model;
load_system('casper_library_ffts_internal');
fft = [mdl '/FFT'];
add_block('casper_library_ffts_internal/bi_real_unscr_4x', fft, ...
    'FFTSize', '6', 'n_inputs', '1', 'bram_delays', 'off', 'async', 'off');
bi_real_unscr_4x_init(fft, 'FFTSize', 6, 'n_inputs', 1, 'bram_delays', 'off', 'async', 'off');
for k = 0:1
    test.verifyEqual(get_param(sprintf('%s/delay%d', fft, k), 'MaskType'), 'delay_srl');
end
force_reuse(test);
set_param(fft, 'FFTSize', '7');
bi_real_unscr_4x_init(fft, 'FFTSize', 7, 'n_inputs', 1, 'bram_delays', 'off', 'async', 'off');
for k = 0:1
    child = sprintf('%s/delay%d', fft, k);
    test.verifyEqual(get_param(child, 'MaskType'), 'delay_bram');
    test.verifyEqual(get_param(child, 'DelayLen'), '64');
end
verify_fft_outputs(test, fft);
end

function testFftSavedLatencyExpression(test)
mdl = test.TestData.model;
ws = get_param(mdl, 'ModelWorkspace');
assignin(ws, 'i', 3);
load_system('casper_library_ffts_internal');
fft = [mdl '/FFT'];
add_block('casper_library_ffts_internal/bi_real_unscr_4x', fft, ...
    'FFTSize', '7', 'n_inputs', '1', 'bram_delays', 'off', 'async', 'on', 'bram_latency', 'real(i)');
args = {'FFTSize', 7, 'n_inputs', 1, 'bram_delays', 'off', 'async', 'on', 'bram_latency', 3};
bi_real_unscr_4x_init(fft, args{:});
for k = 0:1
    set_param(sprintf('%s/delay%d', fft, k), 'bram_latency', 'uint8(2)');
end
set_param(fft, 'UserData', []);
bi_real_unscr_4x_init(fft, args{:});
for k = 0:1
    child = sprintf('%s/delay%d', fft, k);
    test.verifyEqual(get_param(fft, 'bram_latency'), 'real(i)');
    test.verifyEqual(get_param(child, 'bram_latency'), '3');
    test.verifyEqual(mask_workspace_value(child, 'bram_latency'), 3);
    verify_edge(test, child, 'ram', 1, 'd1', 1);
    verify_edge(test, child, 'd1', 1, 'd2', 1);
    verify_edge(test, child, 'd2', 1, 'dout', 1);
    verify_edge(test, child, 'en', 1, 'd1', 2);
    verify_edge(test, child, 'en', 1, 'd2', 2);
end
verify_fft_outputs(test, fft);
end

function testSameBackendFftOutputSettings(test)
exercise_fft_output_settings(test, 'off');
end

function testAsyncFftLatencyExpressionKeepsRam(test)
exercise_fft_output_settings(test, 'on');
end

function exercise_fft_output_settings(test, async)
[fft, ~] = synchronous_fft(test.TestData.model);
expression = '2';
if strcmp(async, 'on')
    ws = get_param(test.TestData.model, 'ModelWorkspace');
    assignin(ws, 'ramLatency', uint8(2));
    set_param(fft, 'async', 'on');
    expression = 'ramLatency';
    % VMC validates cnt_to as double when the legacy expression is installed.
    assignin(ws, 'ramLatency', 2);
end
children = {[fft '/delay0'], [fft '/delay1']};
for k = 1:2
    child = children{k};
    set_param(child, 'bram_latency', expression);
    test.assertEqual(get_param(child, 'bram_latency'), expression);
    set_param([child '/counter'], 'cnt_to', 'DelayLen - bram_latency - 1');
    set_param([child '/ram'], 'depth', '64', 'write_mode', 'Read Before Write');
    if strcmp(async, 'off')
        constant = [child '/constant'];
        try
            set_param(constant, 'gui_display_data_type', 'Fixed-point', 'arith_type', 'Boolean', ...
                'const', '1', 'explicit_period', 'on', 'period', '1');
            test.assertEqual(get_param(constant, 'gui_display_data_type'), 'Fixed-point');
        catch ex
            if ~strcmp(ex.identifier, 'SimulinkBlock:Foundation:BadSetParamValue'), rethrow(ex); end
            set_param(constant, 'gui_display_data_type', 'Boolean', 'arith_type', 'Boolean', ...
                'const', '1', 'explicit_period', 'on', 'period', '1');
            test.assertEqual(get_param(constant, 'gui_display_data_type'), 'Boolean');
        end
        test.assertEqual(get_param(constant, 'arith_type'), 'Boolean');
        verify_edge(test, child, 'constant', 1, 'ram', 3);
    end
    original(k) = get_param(child, 'Handle');
    sid{k} = Simulink.ID.getSID(child);
    ram_handle(k) = get_param([child '/ram'], 'Handle');
    ram_sid{k} = Simulink.ID.getSID(ram_handle(k));
    set_param(ram_handle(k), 'Description', 'Instrumented FFT RAM');
    ram = get_param(ram_handle(k), 'PortHandles');
    set_param(ram.Outport, 'TestPoint', 'on');
    ram_line(k) = get_param(ram.Outport, 'Line');
    test.assertNotEqual(ram_line(k), -1);
    test.assertEqual(get_param([child '/counter'], 'cnt_to'), 'DelayLen - bram_latency - 1');
    test.assertEqual(get_param([child '/ram'], 'depth'), '64');
    test.assertEqual(get_param([child '/ram'], 'write_mode'), 'Read Before Write');
end
if strcmp(async, 'on')
    assignin(ws, 'ramLatency', uint8(2));
end
ports = get_param(children{1}, 'PortHandles');
set_param(get_param(ports.Outport, 'Line'), 'Name', 'fft_samples');
set_param(ports.Outport, 'TestPoint', 'on', 'DataLogging', 'on', ...
    'DataLoggingNameMode', 'Custom', 'DataLoggingName', 'delay_samples');
% Each edit gives the expected BRAM latency and depth for both delays.
edits = {'add_latency', '2', 2, 64; 'bram_delays', 'on', 2, 64; ...
    'bram_latency', '3', 3, 64; 'bram_latency', '2', 2, 64; ...
    'FFTSize', '8', 2, 128; 'FFTSize', '7', 2, 64};
for n = 1:size(edits, 1)
    set_param(fft, edits{n,1}, edits{n,2});
    get_param(fft, 'MaskWSVariables');
    latency = edits{n,3};
    depth = edits{n,4};
    for k = 1:2
        child = children{k};
        test.verifyEqual(get_param(child, 'bram_latency'), num2str(latency));
        test.verifyEqual(double(mask_workspace_value(child, 'bram_latency')), latency);
        test.verifyEqual(double(mask_workspace_value(child, 'DelayLen')), depth);
        counter = [child '/counter'];
        test.verifyEqual(get_param(counter, 'cnt_to'), 'double(DelayLen) - double(bram_latency) - 1');
        test.verifyEqual(str2double(get_param(counter, 'n_bits')), log2(depth));
        test.verifyEqual(double(slResolve(get_param(counter, 'cnt_to'), counter)), depth - latency - 1);
        ram_path = [child '/ram'];
        test.verifyEqual(double(slResolve(get_param(ram_path, 'depth'), ram_path)), depth);
        ram_latency = double(slResolve(get_param(ram_path, 'latency'), ram_path));
        if strcmp(async, 'on')
            test.verifyEqual(ram_latency, 1);
            test.verifyEqual(get_param([child '/d1'], 'latency'), '1');
            verify_edge(test, child, 'ram', 1, 'd1', 1);
            verify_edge(test, child, 'en', 1, 'd1', 2);
            if latency == 3
                test.verifyEqual(get_param([child '/d2'], 'latency'), '1');
                verify_edge(test, child, 'd1', 1, 'd2', 1);
                verify_edge(test, child, 'en', 1, 'd2', 2);
                verify_edge(test, child, 'd2', 1, 'dout', 1);
            else
                test.verifyEqual(getSimulinkBlockHandle([child '/d2']), -1);
                verify_edge(test, child, 'd1', 1, 'dout', 1);
            end
            verify_edge(test, child, 'en', 1, 'counter', 1);
            verify_edge(test, child, 'en', 1, 'ram', 3);
            verify_edge(test, child, 'en', 1, 'ram', 4);
        else
            test.verifyEqual(ram_latency, latency);
            verify_edge(test, child, 'constant', 1, 'ram', 3);
            verify_edge(test, child, 'ram', 1, 'dout', 1);
        end
        test.verifyEqual(Simulink.ID.getHandle(sid{k}), original(k));
        test.verifyEqual(get_param(child, 'Handle'), original(k));
        test.verifyEqual(Simulink.ID.getHandle(ram_sid{k}), ram_handle(k));
        test.verifyEqual(get_param(ram_path, 'Handle'), ram_handle(k));
        test.verifyEqual(get_param(ram_path, 'Description'), 'Instrumented FFT RAM');
        ram = get_param(ram_path, 'PortHandles');
        test.verifyEqual(get_param(ram.Outport, 'Line'), ram_line(k));
        test.verifyEqual(get_param(ram.Outport, 'TestPoint'), 'on');
    end
    ports = get_param(children{1}, 'PortHandles');
    test.verifyEqual(get_param(ports.Outport, 'TestPoint'), 'on');
    test.verifyEqual(get_param(ports.Outport, 'DataLogging'), 'on');
    test.verifyEqual(get_param(ports.Outport, 'DataLoggingName'), 'delay_samples');
    test.verifyEqual(get_param(get_param(ports.Outport, 'Line'), 'Name'), 'fft_samples');
    verify_fft_outputs(test, fft);
end
end

function testRepairsOneDamagedBram(test)
[fft, ~] = synchronous_fft(test.TestData.model);
intact = get_param([fft '/delay0'], 'Handle');
child = [fft '/delay1'];
damaged = get_param(child, 'Handle');
delete_line(child, 'ram/1', 'dout/1');
set_param(fft, 'add_latency', '3');
get_param(fft, 'MaskWSVariables');
verify_edge(test, child, 'ram', 1, 'dout', 1);
test.verifyNotEqual(get_param(child, 'Handle'), damaged);
damaged = get_param(child, 'Handle');
set_param([child '/constant'], 'const', '0');
set_param(fft, 'FFTSize', '8');
get_param(fft, 'MaskWSVariables');
test.verifyNotEqual(get_param(child, 'Handle'), damaged);
test.verifyEqual(get_param([child '/constant'], 'const'), '1');
verify_edge(test, child, 'constant', 1, 'ram', 3);
test.verifyEqual(get_param([fft '/delay0'], 'Handle'), intact);
verify_fft_outputs(test, fft);
end

function testLegacyCounterWithSaturatingLatency(test)
child = [test.TestData.model '/MixedBram'];
add_block('casper_library_delays/delay_bram', child, 'DelayLen', '1024', ...
    'bram_latency', '2', 'use_dsp48', 'off', 'async', 'on');
get_param(child, 'MaskWSVariables');
set_param([child '/ram'], 'depth', '1024');
counter = [child '/counter'];
set_param(counter, 'cnt_to', 'DelayLen - bram_latency - 1');
ram = get_param([child '/ram'], 'PortHandles');
line = get_param(ram.Outport, 'Line');
test.assertNotEqual(line, -1);
set_param(ram.Outport, 'TestPoint', 'on');
test.assertEqual(double(slResolve(get_param(counter, 'cnt_to'), counter)), 1021);
set_param(child, 'bram_latency', 'uint8(2)');
test.assertEqual(mask_workspace_value(child, 'bram_latency'), uint8(2));
test.verifyEqual(get_param(counter, 'cnt_to'), 'double(DelayLen) - double(bram_latency) - 1');
test.verifyEqual(double(slResolve(get_param(counter, 'cnt_to'), counter)), 1021);
current = get_param([child '/ram'], 'PortHandles');
test.assertEqual(current.Outport, ram.Outport, 'The legacy counter upgrade must preserve the RAM output port.');
test.verifyEqual(get_param(ram.Outport, 'Line'), line);
test.verifyEqual(get_param(ram.Outport, 'TestPoint'), 'on');
end

function testFirstUpdateMigratesStage2DrawKeys(test)
mdl = test.TestData.model;
load_system('casper_library_ffts_internal');
cases = {
    'casper_library_delays', 'delay_bram', 3, 'bram_latency', 3, {'DelayLen', '64'}, ...
        'ram', 'latency', 'bram_latency', 'double(bram_latency)';
    'casper_library_delays', 'delay_slr', [], 'DelayLen', 5, {'async', 'off'}, ...
        'dly', 'latency', 'DelayLen', 'double(DelayLen)';
    'casper_library_ffts_internal', 'bi_real_unscr_4x', 4, 'FFTSize', 7, {'n_inputs', '1'}, ...
        'count', 'n_bits', 'FFTSize', 'double(FFTSize)';
    'casper_library_delays', 'finedelay_fstop_prog', 1, 'fft_bits', 18, {'fft_len', '8'}, ...
        'Convert2', 'n_bits', 'fft_bits', 'double(fft_bits)';
    'casper_library_delays', 'finedelay_fstop_prog_cordic', 1, 'fft_bits', 18, {'fft_len', '8'}, ...
        'Convert2', 'n_bits', 'fft_bits', 'double(fft_bits)';
};
for k = 1:size(cases, 1)
    [lib, type, version, typed_field, value, extra, child, field, old, expected] = cases{k,:};
    path = [mdl '/' type];
    add_block([lib '/' type], path, typed_field, num2str(value), extra{:});
    names = get_param(path, 'MaskNames');
    args = evaluated_mask_args(path, names);
    initialize = str2func([type '_init']);
    initialize(path, args{:});
    current = get_param(path, 'UserData');
    previous = current.parameters.defaults;
    index = find(strcmp(previous(1:2:end), 'block_version'), 1);
    if isempty(version)
        previous(2*index-1:2*index) = [];
    else
        test.assertGreaterThan(previous{2*index}, version);
        previous{2*index} = version;
    end
    if ~strcmp(get_param(path, 'StaticLinkStatus'), 'none')
        set_param(path, 'LinkStatus', 'inactive');
    end
    set_param(path, 'MaskInitialization', '');
    block = [path '/' child];
    set_param(block, field, old);
    is_bram = strcmp(type, 'delay_bram');
    if is_bram, set_legacy_bram_bindings(path); end

    set_param(path, typed_field, sprintf('uint8(%d)', value));
    raw = get_param(path, 'MaskValues');
    args = evaluated_mask_args(path, names);
    test.assertEqual(mask_workspace_value(path, typed_field), uint8(value));
    old_key = [{'defaults', previous}, args];
    if is_bram
        old_key = [{'defaults', previous, 'tap_child', false}, args, ...
            {'exact_bram_timing', {[64 value], 'double', 'uint8'}}];
    elseif strcmp(type, 'bi_real_unscr_4x')
        old_key = [{'defaults', previous, 'draw_version', 4, 'vmc_parameter_version', 1}, args];
    end
    save_state(path, old_key{:});
    test.assertTrue(same_state(path, old_key{:}));
    test.assertEqual(get_param(block, field), old);
    initialize(path, args{:});
    test.verifyEqual(get_param(path, 'MaskValues'), raw);
    test.verifyFalse(same_state(path, old_key{:}));
    test.verifyEqual(get_param(block, field), expected);
    if is_bram, verify_bram_bindings(test, path, 64, value); end
end
end

function args = evaluated_mask_args(path, names)
args = cell(1, 2*numel(names));
for k = 1:numel(names)
    args(2*k-1:2*k) = {names{k}, mask_workspace_value(path, names{k})};
end
end

function testBramDepthWriteFailureRollsBackGeometry(test)
mdl = test.TestData.model;
depths = [32 128 128];
for k = 1:numel(depths)
    target = depths(k);
    fail_recovery = k == 3;
    path = sprintf('%s/Bram%d', mdl, k);
    add_block('casper_library_delays/delay_bram', path, 'DelayLen', '64', ...
        'bram_latency', '3', 'async', 'off');
    get_param(path, 'MaskWSVariables');
    if ~strcmp(get_param(path, 'StaticLinkStatus'), 'none')
        set_param(path, 'LinkStatus', 'inactive');
    end
    set_param(path, 'MaskInitialization', '');
    set_legacy_bram_bindings(path);
    counter = [path '/counter'];
    ram = [path '/ram'];
    set_param(ram, 'depth', '2^6');
    ram_handle = get_param(ram, 'Handle');
    set_param(ram_handle, 'Tag', 'instrumented_ram');
    set_param(counter, 'Tag', 'instrumented_counter');
    sources = drive_inputs(path, {'din'});
    sinks = branch_outputs(path, {'dout'});
    edges = input_wiring(path);

    set_param(path, 'DelayLen', num2str(target), 'bram_latency', 'uint8(3)');
    test.assertEqual(mask_workspace_value(path, 'bram_latency'), uint8(3));
    test.assertEqual(slResolve('bram_latency', ram), uint8(3));
    test.assertEqual(slResolve('DelayLen - bram_latency - 1', counter), uint8(target-4));
    [matches, resize] = delay_bram_graph(path, target, 3, 'off', 'off', true, @fail_depth_write);
    test.assertFalse(matches);
    test.assertNotEmpty(resize);
    failure = [];
    try
        resize();
    catch caught
        failure = caught;
    end
    test.assertNotEmpty(failure);
    test.verifyEqual(failure.identifier, 'test:depthWrite');
    if fail_recovery
        test.assertNumElements(failure.cause, 1);
        test.verifyEqual(failure.cause{1}.identifier, 'test:depthRecovery');
    else
        test.verifyEmpty(failure.cause);
    end
    test.verifyEqual(get_param(counter, 'n_bits'), '6');
    test.verifyEqual(get_param(ram, 'depth'), '2^6');
    test.verifyEqual(get_param(ram, 'latency'), 'double(bram_latency)');
    if target == 32
        test.verifyEqual(get_param(counter, 'cnt_to'), 'double(DelayLen) - double(bram_latency) - 1');
        test.verifyFalse(isfield(get_param(path, 'UserData'), 'rollback_pending'));
    else
        test.verifyEqual(get_param(counter, 'cnt_to'), '1');
        data = get_param(path, 'UserData');
        test.verifyEqual(data.rollback_pending.rollback_width, '6');
    end
    terminal = slResolve(get_param(counter, 'cnt_to'), counter);
    test.verifyClass(terminal, 'double');
    test.verifyGreaterThanOrEqual(terminal, 1);
    test.verifyLessThan(terminal, 2^6);
    test.verifyEqual(input_wiring(path), edges);
    verify_ports(test, path, {'din'}, sources, {'dout'}, sinks);

    set_param(path, 'DelayLen', '64', 'bram_latency', '3');
    delay_bram_init(path, 'DelayLen', 64, 'bram_latency', 3, 'use_dsp48', 'off', 'async', 'off');
    verify_bram_bindings(test, path, 64, 3);
    test.verifyEqual(get_param(ram, 'Handle'), ram_handle);
    test.verifyEqual(get_param(ram, 'Tag'), 'instrumented_ram');
    test.verifyEqual(get_param(counter, 'Tag'), 'instrumented_counter');
    test.verifyEqual(input_wiring(path), edges);
    test.verifyFalse(isfield(get_param(path, 'UserData'), 'rollback_pending'));

    set_param(counter, 'cnt_to', '1');
    [matches, resize, mismatch] = delay_bram_graph(path, 64, 3, 'off', 'off', true);
    test.verifyFalse(matches);
    test.verifyEmpty(resize);
    test.verifyEqual(mismatch, 'counter/cnt_to');
end

    function fail_depth_write(block, depth)
        set_param(block, 'depth', depth);
        if strcmp(depth, '2^6')
            if fail_recovery
                error('test:depthRecovery', 'RAM depth recovery failed after the write.');
            end
            return
        end
        test.assertEqual(get_param(counter, 'n_bits'), num2str(log2(target)));
        error('test:depthWrite', 'RAM depth write failed after changing the geometry.');
    end
end

function testForeignCounterIsRejectedAndReplaced(test)
mdl = test.TestData.model;
path = [mdl '/Bram'];
add_block('casper_library_delays/delay_bram', path, 'DelayLen', '64', 'bram_latency', '3');
get_param(path, 'MaskWSVariables');
if ~strcmp(get_param(path, 'StaticLinkStatus'), 'none')
    set_param(path, 'LinkStatus', 'inactive');
end
set_param(path, 'MaskInitialization', '');
[~, name] = fileparts(tempname);
lib = new_system(matlab.lang.makeValidName(['hdlCustom_' name]), 'Library');
lib_name = getfullname(lib);
[filename, cleanup] = temporary_model_file(lib_name);
set_param(lib, 'Lock', 'off');
counter = [path '/counter'];
foreign = [lib_name '/Counter'];
add_block('built-in/SubSystem', foreign);
add_block('built-in/Constant', [foreign '/value'], 'Value', '0');
add_block('built-in/Outport', [foreign '/out'], 'Port', '1');
add_line(foreign, 'value/1', 'out/1');
mask = Simulink.Mask.create(foreign);
mask.Type = 'Counter Block';
settings = {
    'cnt_type', 'Count Limited';
    'operation', 'Up';
    'cnt_to', '60';
    'start_count', '0';
    'cnt_by_val', '1';
    'en', 'off';
    'use_behavioral_HDL', 'on';
    'n_bits', '6';
    'bin_pt', '0';
    'use_rpm', 'off';
    'implementation', 'Fabric';
};
for k = 1:size(settings, 1)
    mask.addParameter('Type', 'edit', 'Name', settings{k,1}, 'Value', settings{k,2}, 'Evaluate', 'off');
end
save_system(lib, filename);
folder = fileparts(filename);
fid = fopen(fullfile(folder, 'xlcalibration.m'), 'w');
test.assertNotEqual(fid, -1);
close_file = onCleanup(@() fclose(fid));
fprintf(fid, '%s\n', ...
    'function [sys,x0,str,ts] = xlcalibration(~,~,~,flag)', ...
    'x0 = []; str = []; ts = [1 0];', ...
    'switch flag', ...
    '    case 0', ...
    '        sizes = simsizes;', ...
    '        sizes.NumOutputs = 1;', ...
    '        sizes.NumSampleTimes = 1;', ...
    '        sys = simsizes(sizes);', ...
    '    case 3', ...
    '        sys = 0;', ...
    '    otherwise', ...
    '        sys = [];', ...
    'end', ...
    'end');
clear close_file
addpath(folder);
restore_path = onCleanup(@() rmpath(folder));
for selection = 1:4
    delete_line(path, 'counter/1', 'ram/1');
    delete_block(counter);
    if selection == 4
        bad = add_block('built-in/S-Function', counter, 'FunctionName', 'xlcalibration');
        embedded = Simulink.Mask.create(counter);
        embedded.Type = 'Counter Block';
        for k = 1:size(settings, 1)
            embedded.addParameter('Type', 'edit', 'Name', settings{k,1}, ...
                'Value', settings{k,2}, 'Evaluate', 'off');
        end
        set_param(counter, 'cnt_to', 'double(DelayLen) - double(bram_latency) - 1');
        test.assertEqual(get_param(counter, 'BlockType'), 'S-Function');
    else
        options = {};
        if selection > 1, options = {'CopyOption', 'nolink'}; end
        bad = add_block(foreign, counter, options{:}, ...
            'cnt_to', 'double(DelayLen) - double(bram_latency) - 1');
        test.assertEqual(get_param(counter, 'BlockType'), 'SubSystem');
    end
    add_line(path, 'counter/1', 'ram/1');
    if selection == 1
        test.assertEqual(get_param(counter, 'ReferenceBlock'), foreign);
    else
        test.assertEqual(get_param(counter, 'StaticLinkStatus'), 'none');
        test.assertEmpty(get_param(counter, 'ReferenceBlock'));
        test.assertEmpty(get_param(counter, 'AncestorBlock'));
    end
    if selection == 3
        embedded = Simulink.Mask.get(counter);
        embedded.addParameter('Type', 'edit', 'Name', 'block_type', 'Value', 'constant', 'Evaluate', 'off');
    end
    test.assertEqual(get_param(counter, 'MaskType'), 'Counter Block');
    [matches, resize, mismatch] = delay_bram_graph(path, 64, 3, 'off', 'off', true);
    test.verifyFalse(matches);
    test.verifyEmpty(resize);
    test.verifyEqual(mismatch, 'counter source');
    set_param(path, 'UserData', []);
    delay_bram_init(path, 'DelayLen', 64, 'bram_latency', 3, 'use_dsp48', 'off', 'async', 'off');
    test.verifyNotEqual(get_param(counter, 'Handle'), bad);
    test.verifyTrue(delay_bram_graph(path, 64, 3, 'off', 'off', true));
    verify_edge(test, path, 'counter', 1, 'ram', 1);
end
clear restore_path
end

function testBramDepthRecoveryRetriesBeforeReplacement(test)
[fft, args] = synchronous_fft(test.TestData.model);
cleanup = onCleanup(@() delete_block(fft));
path = [fft '/delay0'];
set_param(path, 'MaskInitialization', '');
ram = [path '/ram'];
counter = [path '/counter'];
original = get_param(path, 'Handle');
ram_handle = get_param(ram, 'Handle');
counter_handle = get_param(counter, 'Handle');
set_param(ram, 'Tag', 'depth_recovery_probe');
ports = get_param(ram, 'PortHandles');
set_param(ports.Outport(1), 'TestPoint', 'on');
wiring = input_wiring(path);
set_param(path, 'DelayLen', '32');
latency = double(mask_workspace_value(path, 'bram_latency'));
dsp = get_param(path, 'use_dsp48');
[matches, resize] = delay_bram_graph(path, 32, latency, dsp, 'off', true, @fail_depth_write);
test.assertFalse(matches);
test.assertNotEmpty(resize);
test.verifyError(resize, 'test:depthWrite');
data = get_param(path, 'UserData');
test.assertTrue(isfield(data, 'rollback_pending'));
test.verifyEmpty(data.state);
test.verifyEqual(data.rollback_pending.rollback_capacity, '2^6');
test.verifyEqual(data.rollback_pending.rollback_width, '6');
test.verifyEqual(get_param(ram, 'depth'), '2^5');
test.verifyEqual(get_param(counter, 'n_bits'), '6');
test.verifyEqual(get_param(counter, 'cnt_to'), data.rollback_pending.rollback_terminal);
test.verifyEqual(input_wiring(path), wiring);

set_param(path, 'DelayLen', '64');
bi_real_unscr_4x_init(fft, args{:}, 'async', 'off');
test.verifyEqual(get_param(path, 'Handle'), original);
test.verifyEqual(get_param(ram, 'Handle'), ram_handle);
test.verifyEqual(get_param(counter, 'Handle'), counter_handle);
test.verifyEqual(get_param(ram, 'Tag'), 'depth_recovery_probe');
test.verifyEqual(get_param(ports.Outport(1), 'TestPoint'), 'on');
test.verifyEqual(get_param(ram, 'depth'), '2^6');
test.verifyEqual(input_wiring(path), wiring);
test.verifyFalse(isfield(get_param(path, 'UserData'), 'rollback_pending'));
verify_bram_bindings(test, path, 64, latency);
verify_fft_outputs(test, fft);

    function fail_depth_write(block, depth)
        if strcmp(depth, '2^6')
            error('test:depthRecovery', 'Injected failure before restoring RAM depth.');
        end
        set_param(block, 'depth', depth);
        error('test:depthWrite', 'Injected failure after changing RAM depth.');
    end
end

function testResetCounterIsRejected(test)
path = [test.TestData.model '/Bram'];
add_block('casper_library_delays/delay_bram', path, 'DelayLen', '64', ...
    'bram_latency', '3', 'use_dsp48', 'off', 'async', 'off');
cleanup = onCleanup(@() delete_block(path));
get_param(path, 'MaskWSVariables');
set_param(path, 'MaskInitialization', '');
test.assertTrue(delay_bram_graph(path, 64, 3, 'off', 'off', true));
set_param([path '/counter'], 'rst', 'on');
add_line(path, 'constant/1', 'counter/1');
verify_edge(test, path, 'constant', 1, 'counter', 1);
[matches, resize, mismatch] = delay_bram_graph(path, 64, 3, 'off', 'off', true);
test.verifyFalse(matches);
test.verifyEmpty(resize);
test.verifyEqual(mismatch, 'counter/rst');
end

function testDirectBramUpdateRequiresPhysicalRecovery(test)
path = [test.TestData.model '/Bram'];
cleanup = onCleanup(@() delete_block(path));
pending = make_pending_bram_recovery(test, path);
ram = [path '/ram'];
original = get_param(path, 'Handle');
ram_handle = get_param(ram, 'Handle');
ports = get_param(ram, 'PortHandles');
set_param(ram, 'Tag', 'depth_recovery_probe');
set_param(ports.Outport(1), 'TestPoint', 'on');
set_param(path, 'DelayLen', '64');
broken = corrupt_bram_recovery(path, pending);

test.verifyError(@() update_casper_block(path), 'casper:bramGeometryRecovery');
test.verifyEqual(get_param(path, 'Handle'), original);
test.verifyEqual(get_param(ram, 'Handle'), ram_handle);
test.verifyEqual(get_param(ram, 'depth'), '2^5');
test.verifyEqual(get_param(ram, 'Tag'), 'depth_recovery_probe');
test.verifyEqual(get_param(ports.Outport(1), 'TestPoint'), 'on');
test.verifyEqual(get_param(path, 'UserData').rollback_pending, broken.rollback_pending);

set_param(path, 'UserData', pending);
update_casper_block(path);
test.verifyNotEqual(get_param(path, 'Handle'), original);
get_param(path, 'MaskWSVariables');
test.verifyFalse(isfield(get_param(path, 'UserData'), 'rollback_pending'));
test.verifyTrue(delay_bram_graph(path, 64, 3, 'off', 'off', true));
verify_bram_bindings(test, path, 64, 3);
end

function testZeroDepthBramTeardownRequiresPhysicalRecovery(test)
path = [test.TestData.model '/Bram'];
cleanup = onCleanup(@() delete_block(path));
pending = make_pending_bram_recovery(test, path);
blocks = get_param(path, 'Blocks');
lines = get_param(path, 'Lines');
set_param(path, 'DelayLen', '0');
broken = corrupt_bram_recovery(path, pending);
reset = @() delay_bram_init(path, 'DelayLen', 0, 'bram_latency', 3, 'use_dsp48', 'off', 'async', 'off');

test.verifyError(reset, 'casper:bramGeometryRecovery');
test.verifyEqual(get_param(path, 'UserData').rollback_pending, broken.rollback_pending);
test.verifyEqual(get_param(path, 'Blocks'), blocks);
test.verifyEqual(get_param(path, 'Lines'), lines);
test.verifyEqual(get_param([path '/ram'], 'depth'), '2^5');

set_param(path, 'UserData', pending);
reset();
test.verifyFalse(isfield(get_param(path, 'UserData'), 'rollback_pending'));
test.verifyEmpty(get_param(path, 'Blocks'));
test.verifyEmpty(get_param(path, 'Lines'));
end

function testZeroDepthBramRecoveryCastsLegacyLatency(test)
path = [test.TestData.model '/Bram'];
cleanup = onCleanup(@() delete_block(path));
pending = make_pending_bram_recovery(test, path);
ram = [path '/ram'];
set_param(ram, 'latency', 'bram_latency');
pending.rollback_pending.rollback_latency = 'bram_latency';
set_param(path, 'UserData', pending, 'DelayLen', '0', 'bram_latency', 'uint8(3)');
test.assertEqual(slResolve(get_param(ram, 'latency'), ram), uint8(3));

delay_bram_graph(path, 0, uint8(3), 'off', 'off', true);
test.verifyEqual(get_param(ram, 'latency'), 'double(bram_latency)');
test.verifyEqual(get_param(ram, 'depth'), '2^6');
test.verifyEqual(get_param([path '/counter'], 'n_bits'), '6');
test.verifyFalse(isfield(get_param(path, 'UserData'), 'rollback_pending'));

delay_bram_init(path, 'DelayLen', 0, 'bram_latency', uint8(3), 'use_dsp48', 'off', 'async', 'off');
test.verifyEmpty(get_param(path, 'Blocks'));
test.verifyEmpty(get_param(path, 'Lines'));
end

function pending = make_pending_bram_recovery(test, path)
add_block('casper_library_delays/delay_bram', path, 'DelayLen', '64', ...
    'bram_latency', '3', 'use_dsp48', 'off', 'async', 'off');
get_param(path, 'MaskWSVariables');
set_param(path, 'MaskInitialization', '');
set_param(path, 'DelayLen', '32');
[matches, resize] = delay_bram_graph(path, 32, 3, 'off', 'off', true, @fail_depth_write);
test.assertFalse(matches);
test.assertNotEmpty(resize);
test.assertError(resize, 'test:depthWrite');
pending = get_param(path, 'UserData');
test.assertTrue(isfield(pending, 'rollback_pending'));
test.assertEqual(pending.rollback_pending.rollback_capacity, '2^6');
test.assertEqual(get_param([path '/ram'], 'depth'), '2^5');

    function fail_depth_write(block, depth)
        if strcmp(depth, '2^6')
            error('test:depthRecovery', 'Injected failure before restoring RAM depth.');
        end
        set_param(block, 'depth', depth);
        error('test:depthWrite', 'Injected failure after changing RAM depth.');
    end
end

function broken = corrupt_bram_recovery(path, pending)
% The RAM mask setter rejects a structure, so the journal cannot be replayed.
broken = pending;
broken.rollback_pending.rollback_capacity = struct('invalid', true);
set_param(path, 'UserData', broken);
end

function testAsyncBramNumericLatencyResizesInPlace(test)
path = [test.TestData.model '/Bram'];
add_block('casper_library_delays/delay_bram', path, 'DelayLen', '64', ...
    'bram_latency', '3', 'use_dsp48', 'off', 'async', 'on');
cleanup = onCleanup(@() delete_block(path));
get_param(path, 'MaskWSVariables');
set_param(path, 'MaskInitialization', '');
ram = [path '/ram'];
counter = [path '/counter'];
ram_handle = get_param(ram, 'Handle');
counter_handle = get_param(counter, 'Handle');
set_param(ram, 'latency', '1.0');
test.assertEqual(get_param(ram, 'latency'), '1.0');
test.assertTrue(delay_bram_graph(path, 64, 3, 'off', 'on', true));
set_param(path, 'DelayLen', '128');
delay_bram_init(path, 'DelayLen', 128, 'bram_latency', 3, 'use_dsp48', 'off', 'async', 'on');
test.verifyEqual(get_param(ram, 'Handle'), ram_handle);
test.verifyEqual(get_param(counter, 'Handle'), counter_handle);
test.verifyEqual(slResolve(get_param(ram, 'depth'), ram), 128);
test.verifyEqual(get_param(counter, 'n_bits'), '7');
test.verifyEqual(get_param(ram, 'latency'), '1.0');
test.verifyFalse(isfield(get_param(path, 'UserData'), 'rollback_pending'));
test.verifyTrue(delay_bram_graph(path, 128, 3, 'off', 'on', true));
end

function testAsyncBramShrinkPreservesTappedStage(test)
path = [test.TestData.model '/Bram'];
add_block('casper_library_delays/delay_bram', path, 'DelayLen', '64', ...
    'bram_latency', '3', 'use_dsp48', 'off', 'async', 'on');
cleanup = onCleanup(@() delete_block(path));
get_param(path, 'MaskWSVariables');
set_param(path, 'MaskInitialization', '');
add_block('built-in/Terminator', [path '/Monitor']);
add_line(path, 'd2/1', 'Monitor/1');
stage = get_param([path '/d2'], 'Handle');
wiring = input_wiring(path);
test.assertTrue(delay_bram_graph(path, 64, 3, 'off', 'on', true));
set_param(path, 'bram_latency', '2');
test.verifyError(@() delay_bram_graph(path, 64, 2, 'off', 'on', true), 'casper:bramTappedStage');
test.verifyError(@() delay_bram_init(path, 'DelayLen', 64, 'bram_latency', 2, ...
    'use_dsp48', 'off', 'async', 'on'), 'casper:bramTappedStage');
test.verifyEqual(get_param([path '/d2'], 'Handle'), stage);
test.verifyEqual(input_wiring(path), wiring);
verify_edge(test, path, 'd2', 1, 'dout', 1);
verify_edge(test, path, 'd2', 1, 'Monitor', 1);
end

function testAsyncBramRedrawPreservesTappedStage(test)
path = [test.TestData.model '/Bram'];
add_block('casper_library_delays/delay_bram', path, 'DelayLen', '64', ...
    'bram_latency', '3', 'use_dsp48', 'off', 'async', 'on');
cleanup = onCleanup(@() delete_block(path));
get_param(path, 'MaskWSVariables');
set_param(path, 'MaskInitialization', '');
monitor = add_block('built-in/Terminator', [path '/Monitor']);
add_line(path, 'd2/1', 'Monitor/1');
stage = get_param([path '/d2'], 'Handle');
lines = get_param(path, 'Lines');
test.assertTrue(delay_bram_graph(path, 64, 3, 'off', 'on', true));
targets = {64, 2, 'on', 'on'; 64, 3, 'off', 'off'; 0, 3, 'off', 'on'};
for k = 1:size(targets, 1)
    [depth, latency, dsp, async] = targets{k, :};
    set_param(path, 'DelayLen', num2str(depth), 'bram_latency', num2str(latency), ...
        'use_dsp48', dsp, 'async', async);
    test.verifyError(@() delay_bram_graph(path, depth, latency, dsp, async, true), 'casper:bramTappedStage');
    test.verifyError(@() delay_bram_init(path, 'DelayLen', depth, 'bram_latency', latency, ...
        'use_dsp48', dsp, 'async', async), 'casper:bramTappedStage');
    test.verifyEqual(get_param([path '/d2'], 'Handle'), stage);
    test.verifyEqual(get_param([path '/Monitor'], 'Handle'), monitor);
    test.verifyEqual(get_param(path, 'Lines'), lines);
    verify_edge(test, path, 'd2', 1, 'dout', 1);
    verify_edge(test, path, 'd2', 1, 'Monitor', 1);
end
end

function testAsyncBramRedrawPreservesRetainedStageTap(test)
path = [test.TestData.model '/BramRetained'];
add_block('casper_library_delays/delay_bram', path, 'DelayLen', '64', ...
    'bram_latency', '3', 'use_dsp48', 'off', 'async', 'on');
cleanup = onCleanup(@() delete_block(path));
get_param(path, 'MaskWSVariables');
set_param(path, 'MaskInitialization', '');
monitor = add_block('built-in/Terminator', [path '/Monitor']);
add_line(path, 'd1/1', 'Monitor/1');
stage = get_param([path '/d1'], 'Handle');
lines = get_param(path, 'Lines');
set_param(path, 'bram_latency', '2', 'use_dsp48', 'on');
test.verifyError(@() delay_bram_graph(path, 64, 2, 'on', 'on', true), 'casper:bramTappedStage');
test.verifyError(@() delay_bram_init(path, 'DelayLen', 64, 'bram_latency', 2, ...
    'use_dsp48', 'on', 'async', 'on'), 'casper:bramTappedStage');
test.verifyEqual(get_param([path '/d1'], 'Handle'), stage);
test.verifyEqual(get_param([path '/Monitor'], 'Handle'), monitor);
test.verifyEqual(get_param(path, 'Lines'), lines);
verify_edge(test, path, 'd1', 1, 'Monitor', 1);
end

function testLegacyTwoFieldJournalAllowsZeroDepthTeardown(test)
path = [test.TestData.model '/BramLegacyJournal'];
cleanup = onCleanup(@() delete_block(path));
pending = make_pending_bram_recovery(test, path);
pending.rollback_pending = struct('rollback_width', '6', ...
    'rollback_terminal', pending.rollback_pending.rollback_terminal);
set_param(path, 'UserData', pending, 'UserDataPersistent', 'on', 'DelayLen', '0');
delay_bram_graph(path, 0, 3, 'off', 'off', true);
test.verifyEqual(get_param([path '/ram'], 'depth'), '2^6');
test.verifyEqual(get_param([path '/counter'], 'n_bits'), '6');
after = get_param(path, 'UserData');
test.verifyFalse(isstruct(after) && isfield(after, 'rollback_pending'));
delay_bram_init(path, 'DelayLen', 0, 'bram_latency', 3, 'use_dsp48', 'off', 'async', 'off');
test.verifyEmpty(get_param(path, 'Blocks'));
test.verifyEmpty(get_param(path, 'Lines'));
end

function testLegacyTwoFieldJournalRejectsPositiveDepthWithoutMutation(test)
path = [test.TestData.model '/BramLegacyPositive'];
add_block('casper_library_delays/delay_bram', path, 'DelayLen', '64', ...
    'bram_latency', '3', 'use_dsp48', 'off', 'async', 'on');
cleanup = onCleanup(@() delete_block(path));
get_param(path, 'MaskWSVariables');
set_param(path, 'MaskInitialization', '');
ram = [path '/ram'];
test.assertEqual(get_param(ram, 'latency'), '1');
lines = get_param(path, 'Lines');
legacy = struct('rollback_width', '6', ...
    'rollback_terminal', 'double(DelayLen) - double(bram_latency) - 1');
data = get_param(path, 'UserData');
data.rollback_pending = legacy;
set_param(path, 'UserData', data, 'UserDataPersistent', 'on');
set_param(path, 'DelayLen', '128', 'bram_latency', '3', 'async', 'off');
test.verifyError(@() delay_bram_init(path, 'DelayLen', 128, 'bram_latency', 3, ...
    'use_dsp48', 'off', 'async', 'off'), 'casper:bramGeometryRecovery');
test.verifyEqual(get_param(ram, 'latency'), '1');
test.verifyEqual(get_param(path, 'Lines'), lines);
test.verifyNotEqual(getSimulinkBlockHandle([path '/d1']), -1);
test.verifyNotEqual(getSimulinkBlockHandle([path '/d2']), -1);
after = get_param(path, 'UserData');
test.verifyEqual(after.rollback_pending, legacy);
end

function testRejectedFftShrinkKeepsBram(test)
[fft, args] = synchronous_fft(test.TestData.model);
set_param(fft, 'FFTSize', '8');
get_param(fft, 'MaskWSVariables');
% The parent requires 64 clocks on both branches. Only the 128-entry draw fits.
set_param(fft, 'bram_delays', 'on', 'bram_latency', '64');
get_param(fft, 'MaskWSVariables');
args{end} = 'on';
args = [args, {'bram_latency', 64}];
original = get_param(fft, 'UserData');
wiring = input_wiring(fft);
for k = 1:2
    child = sprintf('%s/delay%d', fft, k-1);
    expressions{k} = get_param(child, 'bram_latency');
    test.assertEqual(expressions{k}, '64');
    ram = [child '/ram'];
    sid{k} = Simulink.ID.getSID(ram);
    ports = get_param(ram, 'PortHandles');
    lines(k) = get_param(ports.Outport, 'Line');
    set_param(ports.Outport, 'TestPoint', 'on');
end
failed = false;
try
    bi_real_unscr_4x_init(fft, args{:}, 'async', 'off');  % FFTSize 7
catch failure
    report = regexprep(getReport(failure, 'extended', 'hyperlinks', 'off'), '\s+', ' ');
    test.assertTrue(contains(report, ...
        'delay value (64) must exceed BRAM latency (64) by at least two clocks.'), report);
    failed = true;
end
test.assertTrue(failed);
test.verifyEqual(get_param(fft, 'UserData'), original);
test.verifyEqual(input_wiring(fft), wiring);
for k = 1:2
    child = sprintf('%s/delay%d', fft, k-1);
    test.verifyEqual(mask_workspace_value(child, 'DelayLen'), 128);
    test.verifyEqual(get_param(child, 'bram_latency'), expressions{k});
    ram = [child '/ram'];
    test.verifyEqual(Simulink.ID.getSID(ram), sid{k});
    test.verifyEqual(double(slResolve(get_param(ram, 'depth'), ram)), 128);
    counter = [child '/counter'];
    test.verifyEqual(get_param(counter, 'n_bits'), '7');
    test.verifyEqual(double(slResolve(get_param(counter, 'cnt_to'), counter)), ...
        128 - double(mask_workspace_value(child, 'bram_latency')) - 1);
    ports = get_param(ram, 'PortHandles');
    test.verifyEqual(get_param(ports.Outport, 'Line'), lines(k));
    test.verifyEqual(get_param(ports.Outport, 'TestPoint'), 'on');
end
verify_fft_outputs(test, fft);
end

function testRejectedFftShrinkRestoresResolvedLibraryBram(test)
mdl = test.TestData.model;
[model_fft, args] = synchronous_fft(mdl);
set_param(model_fft, 'FFTSize', '8');
get_param(model_fft, 'MaskWSVariables');
set_param(model_fft, 'MaskInitialization', '');
library = [mdl '_user'];
new_system(library, 'Library');
cleanup = onCleanup(@() close_test_model(library));
set_param(library, 'Lock', 'off');
fft = [library '/FFT'];
add_block(model_fft, fft, 'CopyOption', 'nolink');
test.assertEqual(get_param(fft, 'StaticLinkStatus'), 'none');

[historical, library_cleanup] = temporary_historical_delay('delay_bram');
set_param(historical, 'MaskInitialization', '', 'DelayLen', '128', ...
    'bram_latency', '3', 'use_dsp48', 'on', 'async', 'off');
delay_bram_init(historical, 'DelayLen', 128, 'bram_latency', 3, 'use_dsp48', 'on', 'async', 'off');
child = [fft '/delay0'];
[disconnect, reconnect] = subsystem_port_connections(child);
disconnect();
delete_block(child);
original = add_block(historical, child, 'bram_latency', 'double(3)');
reconnect(child);
test.assertEqual(get_param(child, 'StaticLinkStatus'), 'resolved');
test.assertEqual(get_param(child, 'ReferenceBlock'), historical);
test.assertTrue(delay_bram_graph(child, 128, 3, 'on', 'off', true));
overrides = get_param(child, 'MaskValues');
second = [fft '/delay1'];
if strcmp(get_param(second, 'StaticLinkStatus'), 'resolved')
    set_param(second, 'LinkStatus', 'inactive');
end
set_param(second, 'bram_latency', '64');
wiring = input_wiring(fft);
args{end} = 'on';
args = [args, {'bram_latency', 64}];
failed = false;
try
    bi_real_unscr_4x_init(fft, args{:}, 'async', 'off');
catch failure
    report = regexprep(getReport(failure, 'extended', 'hyperlinks', 'off'), '\s+', ' ');
    test.assertTrue(contains(report, 'delay value (64) must exceed BRAM latency (64)'), report);
    failed = true;
end
test.assertTrue(failed);
test.verifyEqual(get_param(child, 'Handle'), original);
test.verifyEqual(get_param(child, 'StaticLinkStatus'), 'resolved');
test.verifyEqual(get_param(child, 'LinkStatus'), 'resolved');
test.verifyEqual(get_param(child, 'ReferenceBlock'), historical);
test.verifyEqual(get_param(child, 'MaskValues'), overrides);
test.verifyEqual(get_param(second, 'bram_latency'), '64');
test.verifyEqual(input_wiring(fft), wiring);
verify_bram_bindings(test, child, 128, 3);
clear cleanup library_cleanup
end

function testFftTargetLatencyAndSparseEnables(test)
mdl = test.TestData.model;
[fft, args] = synchronous_fft(mdl);
child = [fft '/delay0'];
expression = sprintf('1 + strcmp(get_param(''%s'',''async''),''on'')', child);
set_param(child, 'bram_latency', expression);
set_param([fft '/delay1'], 'bram_latency', 'true');
test.verifyEqual(mask_workspace_value(child, 'bram_latency'), 1);
set_param(fft, 'async', 'on');
bi_real_unscr_4x_init(fft, args{:}, 'async', 'on');
test.verifyEqual(get_param(child, 'bram_latency'), '2');
test.verifyEqual(mask_workspace_value(child, 'bram_latency'), 2);
verify_edge(test, child, 'ram', 1, 'd1', 1);
verify_edge(test, child, 'en', 1, 'd1', 2);
verify_edge(test, child, 'd1', 1, 'dout', 1);
second = [fft '/delay1'];
test.verifyEqual(get_param(second, 'bram_latency'), '2');
verify_edge(test, second, 'ram', 1, 'd1', 1);
verify_edge(test, second, 'en', 1, 'd1', 2);
verify_edge(test, second, 'd1', 1, 'dout', 1);
verify_fft_outputs(test, fft);

% Run the two generated graphs with the same sparse clock enable. Freeze
% their mask callbacks so simulation cannot repair a stale register chain.
harness = getfullname(new_system);
cleanup = attach_sysgen_hub(harness);
t = (0:240).';
en = mod(t, 3) == 0 | mod(t, 7) == 1;
enabled = find(en);
samples = zeros(size(t));
samples(enabled(4)) = 19;
add_block('simulink/Sources/From Workspace', [harness '/tag'], ...
    'VariableName', mat2str([t samples]), 'SampleTime', '1', 'Interpolate', 'off', ...
    'OutputAfterFinalValue', 'Holding final value');
add_block('simulink/Sources/From Workspace', [harness '/gate'], ...
    'VariableName', mat2str([t double(en)]), 'SampleTime', '1', 'Interpolate', 'off', ...
    'OutputAfterFinalValue', 'Holding final value');
add_block('xbsIndex_r4/Gateway In', [harness '/data'], ...
    'gui_display_data_type', 'Fixed-point', 'arith_type', 'Unsigned', ...
    'n_bits', '8', 'bin_pt', '0', 'period', '1');
add_block('xbsIndex_r4/Gateway In', [harness '/enable'], ...
    'gui_display_data_type', 'Boolean', 'arith_type', 'Boolean', 'period', '1');
add_line(harness, 'tag/1', 'data/1');
add_line(harness, 'gate/1', 'enable/1');
% Retain a one-clock control alongside the two parent-configured copies.
for k = 0:2
    name = sprintf('delay%d', k);
    if k < 2
        set_param([fft '/' name], 'MaskInitialization', '');
        add_block([fft '/' name], [harness '/' name]);
    else
        control = [harness '/' name];
        add_block('casper_library_delays/delay_bram', control, ...
            'DelayLen', '64', 'async', 'on', 'bram_latency', '1');
        get_param(control, 'MaskWSVariables');
        verify_edge(test, control, 'ram', 1, 'dout', 1);
        set_param(control, 'MaskInitialization', '');
    end
    gw = sprintf('out%d', k);
    log = sprintf('observed%d', k);
    add_block('xbsIndex_r4/Gateway Out', [harness '/' gw]);
    add_block('simulink/Sinks/To Workspace', [harness '/' log], 'VariableName', log, 'SaveFormat', 'Array');
    add_line(harness, 'data/1', [name '/1']);
    add_line(harness, 'enable/1', [name '/2']);
    add_line(harness, [name '/1'], [gw '/1']);
    add_line(harness, [gw '/1'], [log '/1']);
end
result = sim(harness, 'Solver', 'FixedStepDiscrete', 'FixedStep', '1', ...
    'StopTime', num2str(t(end)), 'ReturnWorkspaceOutputs', 'on');
expected = zeros(size(enabled));
expected(4 + 64) = 19;
for k = 0:2
    observed = result.get(sprintf('observed%d', k));
    test.assertNumElements(observed, numel(t));
    test.verifyEqual(double(observed(enabled)), expected);
end
end

function testRejectedTargetLatencyKeepsFftWiring(test)
mdl = test.TestData.model;
[fft, args] = synchronous_fft(mdl);
original = get_param([fft '/delay0'], 'Handle');
child = [fft '/delay1'];
expression = sprintf('1 + 63*strcmp(get_param(''%s'',''async''),''on'')', child);
set_param(child, 'bram_latency', expression);
before = get_param(child, 'Handle');
args{end} = 'on';
args = [args, {'bram_latency', 64}];
failed = false;
try
    bi_real_unscr_4x_init(fft, args{:}, 'async', 'on');
catch ex
    report = regexprep(getReport(ex, 'extended', 'hyperlinks', 'off'), '\s+', ' ');
    test.assertTrue(contains(report, ...
        'delay value (64) must exceed BRAM latency (64) by at least two clocks.'), report);
    failed = true;
end
test.verifyTrue(failed);
test.verifyEqual(get_param(child, 'Handle'), before);
test.verifyEqual(get_param([fft '/delay0'], 'Handle'), original);
test.verifyEqual(get_param(child, 'async'), 'off');
test.verifyEqual(get_param(child, 'bram_latency'), expression);
verify_fft_outputs(test, fft);
end

function testForwardedBramSettings(test)
% Disable Simulink's forwarding for the fixture so the FFT initializer
% receives an inactive link whose ancestor is the historical path.
lib = 'casper_library';
was_loaded = bdIsLoaded(lib);
load_system(lib);
mdl = test.TestData.model;
if ~was_loaded, test.addTeardown(@() close_historical_library(lib, mdl)); end
historical = 'casper_library/Delays/delay_bram';
lock = get_param(lib, 'Lock');
dirty = get_param(lib, 'Dirty');
forwarding = get_param(lib, 'ForwardingTable');
add_historical = ~ismember('delay_bram', get_param([lib '/Delays'], 'Blocks'));
cleanup = onCleanup(@() restore_historical_bram(lib, historical, forwarding, lock, dirty, add_historical));
set_param(lib, 'Lock', 'off');
set_param(lib, 'ForwardingTable', {});
if add_historical
    add_block('casper_library_delays/delay_bram', historical, 'CopyOption', 'nolink');
end
[fft, args] = synchronous_fft(mdl);
child = [fft '/delay0'];
[disconnect, reconnect] = subsystem_port_connections(child);
disconnect();
delete_block(child);
original = add_block(historical, child);
set_param(child, 'LinkStatus', 'inactive');
test.assertEqual(get_param(child, 'AncestorBlock'), historical);
set_param(child, 'DelayLen', '64', 'bram_latency', '3', 'use_dsp48', 'on');
get_param(child, 'MaskWSVariables');
init = get_param(child, 'MaskInitialization');
set_param(child, 'MaskInitialization', '');
set_legacy_bram_bindings(child);
reconnect(child);
before = input_wiring(child);
counter = [child '/counter'];
ram = [child '/ram'];
test.assertEqual(get_param(counter, 'cnt_to'), 'DelayLen - bram_latency - 1');
test.assertEqual(get_param(ram, 'latency'), 'bram_latency');
set_param(child, 'bram_latency', 'uint8(3)');
test.assertEqual(mask_workspace_value(child, 'bram_latency'), uint8(3));
test.assertEqual(slResolve('bram_latency', ram), uint8(3));

force_reuse(test);
set_param(fft, 'UserData', []);
bi_real_unscr_4x_init(fft, args{:}, 'async', 'off', 'bram_latency', uint8(3));
test.verifyEqual(get_param(child, 'Handle'), original);
test.verifyEqual(get_param(child, 'AncestorBlock'), historical);
test.verifyEqual(get_param(child, 'bram_latency'), '3');
test.verifyEqual(get_param(child, 'use_dsp48'), 'on');
test.verifyEqual(mask_workspace_value(child, 'bram_latency'), 3);
test.verifyEqual(get_param(fft, 'UserData').parameters.bram_latency, uint8(3));
verify_bram_bindings(test, child, 64, 3);
test.verifyEqual(input_wiring(child), before);
verify_fft_outputs(test, fft);
set_param(child, 'MaskInitialization', init);
end

function testSourceOnlyBramSettingsAndSignal(test)
mdl = test.TestData.model;
[historical, library_cleanup] = temporary_historical_delay('delay_bram');
set_param(historical, 'MaskInitialization', '');
[filename, model_cleanup] = temporary_model_file(mdl);
[fft, args] = synchronous_fft(mdl);
args = [args, {'async', 'off', 'bram_latency', 3}];
set_param(fft, 'MaskInitialization', '');
child = [fft '/delay0'];
[disconnect, reconnect] = subsystem_port_connections(child);
disconnect();
delete_block(child);
add_block(historical, child, 'DelayLen', '64', 'bram_latency', 'uint8(3)', 'use_dsp48', 'on');
test.assertEqual(get_param(child, 'StaticLinkStatus'), 'resolved');
reconnect(child);
ports = get_param(child, 'PortHandles');
set_param(get_param(ports.Outport, 'Line'), 'Name', 'bram_sig');
set_param(ports.Outport, 'TestPoint', 'on', 'DataLogging', 'on');
save_previous_draw_key(fft, 4, args);
save_system(mdl, filename);
close_system(mdl, 0);
delete_block(historical);
load_system(filename);
assert_source_only(test, child, historical);

bi_real_unscr_4x_init(fft, args{:});
test.verifyEqual(get_param(child, 'bram_latency'), '3');
test.verifyEqual(get_param(child, 'use_dsp48'), 'on');
verify_bram_bindings(test, child, 64, 3);
ports = get_param(child, 'PortHandles');
test.verifyEqual(get_param(get_param(ports.Outport, 'Line'), 'Name'), 'bram_sig');
test.verifyEqual(get_param(ports.Outport, 'TestPoint'), 'on');
test.verifyEqual(get_param(ports.Outport, 'DataLogging'), 'on');
verify_fft_outputs(test, fft);
clear model_cleanup library_cleanup
end

function testDirectUnreadableSourceOnlyBramIsPreserved(test)
mdl = test.TestData.model;
[historical, library_cleanup] = temporary_historical_delay('delay_bram');
% A plain saved reference has a source and ports but no saved dialog data.
delete_block(historical);
add_block('built-in/Subsystem', historical);
add_block('built-in/Inport', [historical '/din']);
add_block('built-in/Outport', [historical '/dout']);
add_line(historical, 'din/1', 'dout/1');
[filename, model_cleanup] = temporary_model_file(mdl);
path = [mdl '/Bram'];
add_block(historical, path);
drive_inputs(path, {'din'});
branch_outputs(path, {'dout'});
save_system(mdl, filename);
close_system(mdl, 0);
delete_block(historical);
load_system(filename);
assert_source_only(test, path, historical);
[~, saved_names] = unresolved_casper_mask(path);
test.assertFalse(any(ismember({'DelayLen', 'bram_latency', 'use_dsp48', 'async'}, saved_names)));
test.assertEmpty(get_param(path, 'MaskNames'));
verify_unresolved_bram_preserved(test, mdl, path);
clear model_cleanup library_cleanup
end

function testDirectUnreadableSavedBramIsPreserved(test)
mdl = test.TestData.model;
[historical, library_cleanup] = temporary_historical_delay('delay_bram');
set_param(historical, 'MaskInitialization', '', 'DelayLen', '32', ...
    'bram_latency', '2', 'use_dsp48', 'off', 'async', 'off');
delay_bram_init(historical, 'DelayLen', 32, 'bram_latency', 2, 'use_dsp48', 'off', 'async', 'off');
[filename, model_cleanup] = temporary_model_file(mdl);
path = [mdl '/Bram'];
add_block(historical, path, 'DelayLen', '64', 'bram_latency', '3', 'use_dsp48', 'on', 'async', 'off');
drive_inputs(path, {'din'});
branch_outputs(path, {'dout'});
save_system(mdl, filename);
close_system(mdl, 0);
delete_block(historical);
load_system(filename);
assert_source_only(test, path, historical);
[~, names, values, readable] = unresolved_casper_mask(path);
test.assertTrue(readable);
test.assertEqual(values(strcmp(names, 'DelayLen')), {'64'});
test.assertEqual(values(strcmp(names, 'bram_latency')), {'3'});
test.assertEqual(values(strcmp(names, 'use_dsp48')), {'on'});
test.assertEmpty(get_param(path, 'MaskNames'));

folder = tempname;
mkdir(folder);
old_dir = cd(folder);
shadow_cleanup = onCleanup(@() restore_bram_mask_reader(old_dir, folder));
shadow = fullfile(folder, 'unresolved_casper_mask.m');
fid = fopen(shadow, 'w');
test.assertNotEqual(fid, -1);
file_cleanup = onCleanup(@() fclose(fid));
fprintf(fid, '%s\n', 'function [type, names, values, readable] = unresolved_casper_mask(~)', ...
    'type = ''delay_bram''; names = {}; values = {}; readable = false;', 'end');
clear file_cleanup
rehash;
clear('unresolved_casper_mask', 'update_casper_block');
test.assertEqual(which('unresolved_casper_mask'), shadow);
[~, ~, ~, readable] = unresolved_casper_mask(path);
test.assertFalse(readable);
verify_unresolved_bram_preserved(test, mdl, path);
clear shadow_cleanup model_cleanup library_cleanup
end

function verify_unresolved_bram_preserved(test, mdl, path)
original = get_param(path, 'Handle');
wiring = input_wiring(mdl);
test.verifyError(@() update_casper_block(path), 'casper:unreadableInstanceData');
test.verifyEqual(get_param(path, 'Handle'), original);
test.verifyEqual(input_wiring(mdl), wiring);
end

function restore_bram_mask_reader(old_dir, folder)
cd(old_dir);
rehash;
clear('unresolved_casper_mask', 'update_casper_block');
if exist(folder, 'dir'), rmdir(folder, 's'); end
end

function testForwardedBramSavedModelUpdate(test)
exercise_forwarded_bram_saved_update(test, 'off');
end

function testForwardedAsyncBramSavedModelUpdate(test)
exercise_forwarded_bram_saved_update(test, 'on');
end

function exercise_forwarded_bram_saved_update(test, async)
mdl = test.TestData.model;
[historical, library_cleanup] = temporary_historical_delay('delay_bram');
hub_cleanup = attach_sysgen_hub(mdl);
filename = get_param(mdl, 'FileName');
if isempty(filename), [filename, model_cleanup] = temporary_model_file(mdl); end
[fft, ~] = synchronous_fft(mdl);
outputs = {'sync_out', 'pol1_out', 'pol2_out', 'pol3_out', 'pol4_out'};
if strcmp(async, 'on')
    set_param(fft, 'async', 'on');
    get_param(fft, 'MaskWSVariables');
    outputs{end+1} = 'dvalid';
end
set_param(fft, 'bram_latency', 'uint8(3)');
get_param(fft, 'MaskWSVariables');
fft_init = get_param(fft, 'MaskInitialization');
fft_args = evaluated_mask_args(fft, get_param(fft, 'MaskNames'));
fft_data = get_param(fft, 'UserData');
set_param(fft, 'MaskInitialization', '');
drive_fft_inputs(fft);
branch_outputs(fft, outputs);
child = [fft '/delay0'];
[disconnect, reconnect] = subsystem_port_connections(child);
disconnect();
delete_block(child);
add_block(historical, child);
set_param(child, 'LinkStatus', 'inactive');
set_param(child, 'DelayLen', '64', 'bram_latency', '3', 'use_dsp48', 'on', 'async', async);
get_param(child, 'MaskWSVariables');
child_init = get_param(child, 'MaskInitialization');
child_data = get_param(child, 'UserData');
set_param(child, 'MaskInitialization', '');
ram_latency = '1';
if strcmp(async, 'off')
    set_legacy_bram_bindings(child);
    ram_latency = 'bram_latency';
else
    set_param([child '/counter'], 'cnt_to', 'DelayLen - bram_latency - 1');
end
get_param([child '/counter'], 'MaskWSVariables');
get_param([child '/ram'], 'MaskWSVariables');
test.assertEqual(get_param([child '/ram'], 'latency'), ram_latency);
set_param(child, 'bram_latency', 'uint8(3)');
child_args = evaluated_mask_args(child, {'DelayLen', 'bram_latency', 'use_dsp48', 'async'});
reconnect(child);

% Restoring the callbacks can evaluate the masks. Give them current keys
% before reinstalling the callbacks, then persist the Stage 2 keys.
timing = {'exact_bram_timing', {[64 3], 'double', 'uint8'}};
save_state(child, 'defaults', child_data.parameters.defaults, 'tap_child', false, child_args{:}, timing{:});
save_state(fft, 'defaults', fft_data.parameters.defaults, 'draw_version', 4, ...
    'vmc_parameter_version', 1, fft_args{:});
set_param(child, 'MaskInitialization', child_init);
set_param(fft, 'MaskInitialization', fft_init);
save_previous_draw_key(child, 3, child_args, timing{:});
save_previous_draw_key(fft, 4, fft_args);
test.assertEqual(get_param([child '/counter'], 'cnt_to'), 'DelayLen - bram_latency - 1');
test.assertEqual(get_param([child '/ram'], 'latency'), ram_latency);
tagged = {'ram', 'counter'};
if strcmp(async, 'on'), tagged = [tagged, {'d1', 'd2'}]; end
for name = tagged
    set_param([child '/' name{1}], 'Tag', ['saved_orig_' name{1}]);
end
before_wiring = input_wiring(child);

save_system(mdl, filename);
% Confirm the saved .slx XML persists the unmigrated legacy child bindings.
unpacked = tempname;
mkdir(unpacked);
unpack_cleanup = onCleanup(@() rmdir(unpacked, 's'));
unzip(filename, unpacked);
xml_files = dir(fullfile(unpacked, 'simulink', 'systems', '*.xml'));
has_counter_xml = false;
has_ram_xml = strcmp(async, 'on');
for xml_idx = 1:numel(xml_files)
    doc = xmlread(fullfile(xml_files(xml_idx).folder, xml_files(xml_idx).name));
    has_counter_xml = has_counter_xml || saved_block_property(doc, 'saved_orig_counter', ...
        'cnt_to', 'DelayLen - bram_latency - 1');
    has_ram_xml = has_ram_xml || saved_block_property(doc, 'saved_orig_ram', 'latency', ram_latency);
    if has_counter_xml && has_ram_xml, break, end
end
clear unpack_cleanup
test.assertTrue(has_counter_xml);
test.assertTrue(has_ram_xml);

close_system(mdl, 0);
load_system(filename);
test.assertEqual(get_param(fft, 'MaskInitialization'), fft_init);
test.assertEqual(get_param(child, 'MaskInitialization'), child_init);
before_child = get_param(child, 'Handle');
set_param(mdl, 'SimulationCommand', 'update');
test.verifyEqual(get_param(child, 'Handle'), before_child);
for name = tagged
    test.verifyEqual(get_param([child '/' name{1}], 'Tag'), ['saved_orig_' name{1}]);
end
test.verifyEqual(input_wiring(child), before_wiring);
test.verifyEqual(get_param(child, 'AncestorBlock'), historical);
test.verifyEqual(get_param(fft, 'bram_latency'), 'uint8(3)');
test.verifyEqual(get_param(child, 'bram_latency'), '3');
test.verifyEqual(get_param(child, 'use_dsp48'), 'on');
verify_bram_bindings(test, child, 64, 3);
verify_fft_outputs(test, fft);
clear model_cleanup hub_cleanup library_cleanup
end

function found = saved_block_property(doc, tag, name, value)
found = false;
blocks = doc.getElementsByTagName('Block');
for i = 0:blocks.getLength()-1
    block = blocks.item(i);
    props = block.getElementsByTagName('P');
    tagged = false;
    has_value = false;
    for j = 0:props.getLength()-1
        prop = props.item(j);
        owner = prop.getParentNode();
        if strcmp(char(owner.getNodeName()), 'InstanceData'), owner = owner.getParentNode(); end
        if ~owner.isSameNode(block), continue, end
        field = char(prop.getAttribute('Name'));
        raw = char(prop.getTextContent());
        tagged = tagged || strcmp(field, 'Tag') && strcmp(raw, tag);
        has_value = has_value || strcmp(field, name) && strcmp(raw, value);
    end
    if tagged && has_value, found = true; return, end
end
end

function drive_fft_inputs(fft)
model = bdroot(fft);
inputs = {'sync', 'even', 'odd'};
if strcmp(get_param(fft, 'async'), 'on'), inputs{end+1} = 'en'; end
for input = inputs
    name = input{1};
    source = [name '_source'];
    gateway = [name '_gateway'];
    add_block('built-in/Ground', [model '/' source]);
    if ismember(name, {'sync', 'en'})
        params = {'gui_display_data_type', 'Boolean', 'arith_type', 'Boolean'};
    else
        params = {'gui_display_data_type', 'Fixed-point', 'arith_type', 'Unsigned', 'n_bits', '36', 'bin_pt', '0'};
    end
    add_block('xbsIndex_r4/Gateway In', [model '/' gateway], 'period', '1', params{:});
    add_line(model, [source '/1'], [gateway '/1']);
    ports = get_param(fft, 'PortHandles');
    from = get_param([model '/' gateway], 'PortHandles');
    add_line(model, from.Outport, ports.Inport(port_number(fft, name)));
end
end

function save_previous_draw_key(path, version, args, varargin)
data = get_param(path, 'UserData');
defaults = data.parameters.defaults;
index = find(strcmp(defaults(1:2:end), 'block_version'), 1);
defaults{2*index} = version;
save_state(path, 'defaults', defaults, args{:}, varargin{:});
end

function assert_source_only(test, block, historical)
test.assertEqual(get_param(block, 'StaticLinkStatus'), 'unresolved');
test.assertEmpty(get_param(block, 'ReferenceBlock'));
test.assertEmpty(get_param(block, 'AncestorBlock'));
test.assertEqual(get_param(block, 'SourceBlock'), historical);
end

function [historical, cleanup] = temporary_historical_delay(type)
lib = 'casper_library';
was_loaded = bdIsLoaded(lib);
restore_needed = false;
load_system(lib);
cleanup = onCleanup(@restore_library);
historical = [lib '/Delays/' type];
assert(~ismember(type, get_param([lib '/Delays'], 'Blocks')), ...
    'The historical fixture needs an unused library path.');
lock = get_param(lib, 'Lock');
dirty = get_param(lib, 'Dirty');
forwarding = get_param(lib, 'ForwardingTable');
restore_needed = true;
set_param(lib, 'Lock', 'off');
set_param(lib, 'ForwardingTable', {});
add_block(['casper_library_delays/' type], historical, 'CopyOption', 'nolink');

    function restore_library()
        if ~was_loaded, close_library = onCleanup(@() close_test_model(lib)); end
        if restore_needed
            restore_historical_bram(lib, historical, forwarding, lock, dirty, true);
        end
    end
end

function set_legacy_bram_bindings(child)
set_param([child '/counter'], 'cnt_to', 'DelayLen - bram_latency - 1');
set_param([child '/ram'], 'latency', 'bram_latency');
end

function verify_bram_bindings(test, child, depth, latency)
counter = [child '/counter'];
ram = [child '/ram'];
terminal = get_param(counter, 'cnt_to');
ram_latency = get_param(ram, 'latency');
test.verifyEqual(terminal, 'double(DelayLen) - double(bram_latency) - 1');
test.verifyEqual(slResolve(terminal, counter), depth - latency - 1);
if strcmp(get_param(child, 'async'), 'on')
    test.verifyEqual(ram_latency, '1');
    test.verifyEqual(slResolve(ram_latency, ram), 1);
else
    test.verifyEqual(ram_latency, 'double(bram_latency)');
    test.verifyEqual(slResolve(ram_latency, ram), latency);
end
end

function close_historical_library(lib, model)
close_test_model(model);
close_test_model(lib);
end

function restore_historical_bram(lib, historical, forwarding, lock, dirty, remove_historical)
set_param(lib, 'Lock', 'off');
if remove_historical && getSimulinkBlockHandle(historical) ~= -1
    delete_block(historical);
end
set_param(lib, 'ForwardingTable', forwarding);
set_param(lib, 'Lock', lock, 'Dirty', dirty);
end

function [fft, args] = synchronous_fft(mdl)
load_system('casper_library_ffts_internal');
fft = [mdl '/FFT'];
add_block('casper_library_ffts_internal/bi_real_unscr_4x', fft, ...
    'FFTSize', '7', 'n_inputs', '1', 'bram_delays', 'off', 'async', 'off');
args = {'FFTSize', 7, 'n_inputs', 1, 'bram_delays', 'off'};
bi_real_unscr_4x_init(fft, args{:}, 'async', 'off');
end

function verify_fft_outputs(test, fft)
for k = 0:1
    src = sprintf('delay%d', k);
    verify_edge(test, fft, src, 1, 'mirror_spectrum', 2+2*k);
    verify_edge(test, fft, src, 1, 'reorder_out', 3+k);
end
for k = 1:4
    verify_edge(test, fft, 'mirror_spectrum', k+1, sprintf('pol%d_out', k), 1);
end
end

function path = add_reversed_srl(parent, name)
path = [parent '/' name];
add_block('casper_library_delays/delay_srl', path, 'DelayLen', '3', 'async', 'on');
delay_srl_init(path, 'DelayLen', 3, 'async', 'on');
set_param([path '/en'], 'Port', '1');
end

function path = legacy_pipeline(parent, name, expression)
path = [parent '/' name];
add_block('built-in/Subsystem', path);
add_block('built-in/Inport', [path '/d']);
add_block('built-in/Outport', [path '/q']);
add_line(path, 'd/1', 'q/1');
make_latency_only(path, expression);
end

function value = mask_param_get(blk, name)
values = get_param(blk, 'MaskValues');
value = values{strcmp(get_param(blk, 'MaskNames'), name)};
end

function mask_param_set(blk, name, value)
values = get_param(blk, 'MaskValues');
values{strcmp(get_param(blk, 'MaskNames'), name)} = value;
set_param(blk, 'MaskValues', values);
end

function [filename, cleanup] = temporary_model_file(model)
folder = tempname;
mkdir(folder);
cleanup = onCleanup(@() remove_temporary_model(model, folder));
filename = fullfile(folder, [model '.slx']);
end

function remove_temporary_model(model, folder)
close_test_model(model);
rmdir(folder, 's');
end

function close_test_model(model)
if bdIsLoaded(model), close_system(model, 0); end
end

function cleanup = attach_sysgen_hub(model)
set_param(model, 'Solver', 'FixedStepDiscrete', 'FixedStep', '1');
has_hub = (exist('vmchub_set_param', 'file') || exist('vmchub_set_param', 'builtin')) && ...
    (bdIsLoaded('vmcUtilities') || exist('vmcUtilities', 'file') == 4);
if has_hub
    load_system('vmcUtilities');
    [filename, cleanup] = temporary_model_file(model);
    hub = [model '/Vitis Model Composer Hub'];
    add_block('vmcUtilities/Vitis Model Composer Hub', hub);
    save_system(model, filename);
    vmchub_set_param(hub, model, 'SelectHardware', 'xczu48dr-ffvg1517-2-e');
else
    cleanup = onCleanup(@() close_test_model(model));
    add_block('xbsIndex_r4/ System Generator', [model '/System Generator'], 'simulink_period', '1');
end
end

function n = port_number(path, name)
n = str2double(get_param([path '/' name], 'Port'));
end

function sources = drive_inputs(path, names, sysgen)
if nargin < 3, sysgen = false; end
parent = get_param(path, 'Parent');
ports = get_param(path, 'PortHandles');
sources = zeros(size(names));
for k = 1:numel(names)
    block = [path '_' names{k} '_source'];
    add_block('built-in/Ground', block);
    src = get_param(block, 'PortHandles');
    if sysgen
        gateway = add_block('xbsIndex_r4/Gateway In', [block '_gateway'], ...
            'gui_display_data_type', 'Fixed-point', 'arith_type', 'Unsigned', ...
            'n_bits', '8', 'bin_pt', '0', 'period', '1');
        gateway_ports = get_param(gateway, 'PortHandles');
        add_line(parent, src.Outport, gateway_ports.Inport);
        src = gateway_ports;
    end
    sources(k) = src.Outport;
    add_line(parent, src.Outport, ports.Inport(port_number(path, names{k})));
end
end

function sinks = branch_outputs(path, names)
parent = get_param(path, 'Parent');
ports = get_param(path, 'PortHandles');
sinks = zeros(numel(names), 2);
for k = 1:numel(names)
    for j = 1:2
        block = sprintf('%s_%s_sink%d', path, names{k}, j);
        add_block('built-in/Terminator', block);
        dst = get_param(block, 'PortHandles');
        sinks(k,j) = dst.Inport;
        add_line(parent, ports.Outport(port_number(path, names{k})), dst.Inport);
    end
end
end

function verify_ports(test, path, inputs, sources, outputs, sinks)
ports = get_param(path, 'PortHandles');
for k = 1:numel(inputs)
    test.verifyEqual(port_number(path, inputs{k}), k);
    test.verifyEqual(line_driver(ports.Inport(k)), sources(k));
end
for k = 1:numel(outputs)
    test.verifyEqual(port_number(path, outputs{k}), k);
    destinations = get_param(get_param(ports.Outport(k), 'Line'), 'DstPortHandle');
    test.verifyEqual(sort(destinations(:)), sort(sinks(k,:).'));
end
end

function verify_edge(test, parent, src, output, dst, input)
from = get_param([parent '/' src], 'PortHandles');
to = get_param([parent '/' dst], 'PortHandles');
test.verifyEqual(line_driver(to.Inport(input)), from.Outport(output));
end

function src = line_driver(port)
line = get_param(port, 'Line');
src = -1;
while line ~= -1 && src == -1
    src = get_param(line, 'SrcPortHandle');
    line = get_param(line, 'LineParent');
end
end

function force_reuse(test)
if evalin('base', 'exist(''casper_force_reuse_block'', ''var'')')
    old = evalin('base', 'casper_force_reuse_block');
    test.addTeardown(@() assignin('base', 'casper_force_reuse_block', old));
else
    test.addTeardown(@() evalin('base', 'clear casper_force_reuse_block'));
end
assignin('base', 'casper_force_reuse_block', true);
end
