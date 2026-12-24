function test_correlator_initializers()
% Run in a CASPER/Vitis Model Composer session. All test instances are in memory.
if evalin('base', 'exist(''casper_force_reuse_block'', ''var'')')
    previous_force_reuse = evalin('base', 'casper_force_reuse_block');
    restore_force_reuse = onCleanup(@() assignin('base', 'casper_force_reuse_block', previous_force_reuse));
else
    restore_force_reuse = onCleanup(@() evalin('base', 'clear casper_force_reuse_block'));
end
evalin('base', 'clear casper_force_reuse_block');
% Shadow any function of the same name outside the function-specific test.
assignin('base', 'casper_force_reuse_block', false);
[~, model] = fileparts(tempname);
model = matlab.lang.makeValidName(['init_' model]);
new_system(model);
cleanup = onCleanup(@() close_system(model, 0));
load_system('casper_library_correlator');
load_system('casper_library_accumulators');
check_cross_multiplier_migration(model);
check_resetless_retry(model);

xeng = [model '/xeng'];
add_block('casper_library_correlator/xeng', xeng);
for antennas = [6 8]
    xeng_init(xeng, 'n_ants', antennas, 'acc_len', 128, 'demux_factor', 1);
    assert(strcmp(get_param([xeng '/xeng_descramble'], 'num_ants'), num2str(antennas)));
    assert_connected(xeng, 'xeng_descramble', 'acc');
end

% Read ownership and ship_el_del >= 0 (acc_len >= num_taps * demux_factor).
xeng_init(xeng, 'n_ants', 6, 'acc_len', 8, 'demux_factor', 2);
assert_connected(xeng, 'xeng_descramble', 'acc');
good = snapshot(xeng);
expect_failure(@() xeng_init(xeng, 'n_ants', 6, 'acc_len', 7, 'demux_factor', 2), 'casper:xengDescrambleOutputSpace');
assert(isequal(snapshot(xeng), good));
xeng_init(xeng, 'n_ants', 4, 'acc_len', 24, 'demux_factor', 8);
assert_connected(xeng, 'xeng_descramble_4ant', 'acc');
good = snapshot(xeng);
expect_failure(@() xeng_init(xeng, 'n_ants', 4, 'acc_len', 20, 'demux_factor', 8), 'casper:xengDescrambleOutputSpace');
assert(isequal(snapshot(xeng), good));
% The tap bus and both x_cast masks must agree across the log2 boundary.
for antennas = [4 6]
    child = 'xeng_descramble';
    if antennas == 4, child = 'xeng_descramble_4ant'; end
    for len = [6 8 9 128]
        xeng_init(xeng, 'n_ants', antennas, 'n_bits', 4, 'acc_len', len, 'demux_factor', 1);
        width = 9 + ceil(log2(len));
        assert_double_parameter([xeng '/Constant'], 'n_bits', 8 * width);
        assert_double_parameter([xeng '/' child '/x_cast'], 'n_bits_in', width);
    end
end

% Saved pre-v5 xeng designs with stale inactive descrambler diagrams must migrate,
% while second redraw hits cache and custom non-library children are preserved.
mig_xeng = [model '/mig_xeng'];
add_block('casper_library_correlator/xeng', mig_xeng, ...
    'n_ants', '6', 'n_bits', '4', 'acc_len', '6', 'demux_factor', '1');
xeng_init(mig_xeng, 'n_ants', 6, 'n_bits', 4, 'acc_len', 6, 'demux_factor', 1);
stale_child = [mig_xeng '/xeng_descramble'];
old_init = strrep(get_param(stale_child, 'MaskInitialization'), 'ceil(log2(acc_len))', 'floor(log2(acc_len))');
set_param(stale_child, 'MaskInitialization', old_init);
delete_block_lines([stale_child '/ReadArmed']);
delete_block([stale_child '/ReadArmed']);
v4_state = {'block_version', 4, 'n_ants', 6, 'n_bits', 4, 'acc_len', 6, ...
    'demux_factor', 1, 'add_latency', 1, 'mult_latency', 1, ...
    'bram_latency', 2, 'use_ded_mult', 1, 'mult_type', 1, 'use_bram_delay', 1};
save_state(mig_xeng, v4_state, v4_state{:});
xeng_init(mig_xeng, 'n_ants', 6, 'n_bits', 4, 'acc_len', 6, 'demux_factor', 1);
assert(getSimulinkBlockHandle([stale_child '/ReadArmed']) ~= -1);
assert(~isempty(strfind(get_param(stale_child, 'MaskInitialization'), 'ceil(log2(acc_len))')));
assert_double_parameter([stale_child '/x_cast'], 'n_bits_in', 9 + ceil(log2(6)));
migrated_handle = get_param(stale_child, 'Handle');
xeng_init(mig_xeng, 'n_ants', 6, 'n_bits', 4, 'acc_len', 6, 'demux_factor', 1);
assert(get_param(stale_child, 'Handle') == migrated_handle);

% Exercise the standalone dual-pol mask, including integer input data.
dual = [model '/dual_point'];
add_block('casper_library_correlator/dual_pol_cmac', dual);
for point = [0 2 3]
    set_param(dual, 'n_bits_in', '4', 'bin_pt_in', num2str(point));
    get_param(dual, 'MaskWSVariables');
    for name = {'cmac', 'cmac1', 'cmac2', 'cmac3'}
        assert_double_parameter([dual '/' name{1}], 'bin_pt_a', point);
        assert_double_parameter([dual '/' name{1}], 'bin_pt_b', point);
    end
end
xeng_init(xeng, 'n_ants', 4, 'acc_len', 22, 'demux_factor', 2);
good = snapshot(xeng);
expect_failure(@() xeng_init(xeng, 'n_ants', 4, 'acc_len', 22, 'demux_factor', 4), 'wide address 9');
assert(isequal(snapshot(xeng), good));
check_xeng_preflight(xeng);
draw = @(add, mult) xeng_init(xeng, 'n_ants', 4, 'acc_len', 128, 'demux_factor', 1, ...
    'add_latency', add, 'mult_latency', mult);
check_latencies(xeng, draw, 'auto_tap');
assert_connected(xeng, 'xeng_descramble_4ant', 'acc');

% Force fresh draws in both directions, then switch classes on cache hits.
for typed = [true false]
    blk = [model '/typed' num2str(typed)];
    add_block('casper_library_correlator/xeng', blk);
    if typed
        width = uint8(16);
        latency = uint8(1);
    else
        width = 16;
        latency = 1;
    end
    draw = @(bits, add) xeng_init(blk, 'n_ants', 2, 'n_bits', bits, 'acc_len', 256, ...
        'demux_factor', 1, 'add_latency', add, 'mult_latency', 1);
    draw(width, latency);
    assert_mask_class(blk, 'n_bits', width);
    assert_mask_class(blk, 'add_latency', latency);
    assert(strcmp(get_param([blk '/Constant'], 'gui_display_data_type'), 'Fixed-point'));
    assert(strcmp(get_param([blk '/Constant1'], 'gui_display_data_type'), 'Boolean'));
    assert(strcmp(get_param([blk '/Constant1'], 'n_bits'), '1'));
    assert(strcmp(get_param(blk, 'n_ants'), '4'));
    assert(strcmp(get_param([blk '/window_delay'], 'delay'), '262'));
    auto = [blk '/auto_tap'];
    expand = [auto '/dual_pol_cmac/cmac/cmult*/a_expand'];
    assert(isequal(slResolve(get_param(expand, 'outputWidth'), expand, 'expression'), [16 16 16 16]));
    tap_params = get_mask_params(auto);
    auto_tap_init(auto, tap_params{:});
    assert(strcmp(get_param([auto '/sync_delay'], 'DelayLen'), '262'));
    assert(strcmp(get_param([blk '/Constant'], 'n_bits'), '328'));
    assert_connected(blk, 'xeng_descramble_4ant', 'acc');
    good = snapshot(blk);
    expect_failure(@() draw(width, 0.5), 'add_latency');
    assert(isequal(snapshot(blk), good));
    draw(width, latency);
    assert(isequal(snapshot(blk), good));
    if typed
        draw(16, 1);
        assert_mask_class(blk, 'n_bits', 16);
    else
        draw(uint8(16), uint8(1));
        assert_mask_class(blk, 'n_bits', uint8(16));
    end
    assert(isequal(snapshot(blk), good));
end
check_legacy_bus_expand(model);

tap = [model '/tap'];
add_block('casper_library_correlator/baseline_tap', tap, 'acc_len', '2^5');
params = get_mask_params(tap);
baseline_tap_init(tap, params{:});
check_selection(tap, '32', '32', '127', '7');
delay = get_param([tap '/delay'], 'Handle');
baseline_tap_init(tap, 'acc_len', 64, 'ant_sep', 2);
assert(strcmp(get_param([tap '/delay/counter'], 'n_bits'), '6'));
assert(strcmp(get_param([tap '/delay/ram'], 'depth'), '2^6'));
assert_double_parameter([tap '/delay/ram'], 'depth', 64);
check_selection(tap, '64', '128', '255', '8');
assert(get_param([tap '/delay'], 'Handle') == delay);
assert_connected(tap, 'a_del', 'delay');
assert_connected(tap, 'delay', 'Delay3');
assert(isequal(get_mask_params(tap), params));
baseline_tap_init(tap, params{:});
check_selection(tap, '32', '32', '127', '7');
before = snapshot(tap);
expect_failure(@() baseline_tap_init(tap, 'n_ants', 1, 'acc_len', 1), ...
    'casper:baselineTapAccumulationLength');
assert(isequal(snapshot(tap), before) && isequal(get_mask_params(tap), params));
check_selection(tap, '32', '32', '127', '7');
check_delay_switch(tap, @baseline_tap_init, 'a_del', 'Delay3', [32 64]);

workspace = get_param(model, 'ModelWorkspace');
tap_acc = [model '_acc'];
workspace.assignin(tap_acc, 32);
auto = [model '/auto'];
add_block('casper_library_correlator/auto_tap', auto, 'acc_len', '32');
check_delay_switch(auto, @auto_tap_init, 'a_loop', 'a_end_out', [62 126]);
set_param(auto, 'acc_len', tap_acc);
set_param(tap, 'acc_len', tap_acc);
for samples = [32 64]
    workspace.assignin(tap_acc, samples);
    for instance = {tap, auto}
        blk = instance{1};
        init = str2func([get_param(blk, 'MaskType') '_init']);
        params = get_mask_params(blk);
        init(blk, params{:});
        assert(strcmp(get_param(blk, 'acc_len'), tap_acc));
        assert(strcmp(get_param([blk '/dual_pol_cmac'], 'acc_len'), num2str(samples)));
        delay = [blk '/delay'];
        delay_expr = get_param(delay, 'DelayLen');
        marker = ['(' delay_expr ')'];
        set_param(delay, 'DelayLen', marker);
        good = snapshot(blk);
        delay_handle = get_param(delay, 'Handle');
        init(blk, params{:});
        assert(isequal(snapshot(blk), good) && get_param(delay, 'Handle') == delay_handle);
        assert(strcmp(get_param(delay, 'DelayLen'), marker));
        set_param(delay, 'DelayLen', delay_expr);
    end
end
instances = {tap, auto};
before_clear = cellfun(@snapshot, instances, 'UniformOutput', false);
workspace.evalin(['clear ' tap_acc]);
for k = 1:numel(instances)
    blk = instances{k};
    init = str2func([get_param(blk, 'MaskType') '_init']);
    params = get_mask_params(blk);
    expect_failure(@() init(blk, params{:}), 'casper:tapMaskExpression');
    assert(isequal(snapshot(blk), before_clear{k}));
end
workspace.assignin(tap_acc, 64);
check_parent_mask_scope(model, workspace);
check_latencies(tap, @(a,m) baseline_tap_init(tap, 'add_latency', a, 'mult_latency', m), 'dual_pol_cmac');
check_latencies(auto, @(a,m) auto_tap_init(auto, 'add_latency', a, 'mult_latency', m), 'dual_pol_cmac');
check_legacy_migration(model);
check_deferred_bram_resize(model);
check_async_migration(model);
check_linear_mask(model, 'simple_bram_vacc', 2);
check_linear_mask(model, 'addr_bram_vacc', 4);
check_partial_v3_migration(model);
check_direct_accumulator_overrides(model);
check_round10_regressions(model);
check_round14_selector_resize(model);
check_round14_cmac(model);
check_round14_bram(model);

simple = [model '/simple'];
add_block('casper_library_accumulators/simple_bram_vacc', simple, 'n_bits', '4096', 'bin_pt', '0');
configure = @(width) simple_bram_vacc_init(simple, 'vec_len', 8, 'arith_type', 'Signed', 'n_bits', width, 'bin_pt', 0);
configure(4096);
good = snapshot(simple);
expect_failure(@() configure(4097), 'n_bits');
assert(isequal(snapshot(simple), good));
logical_vacc = [model '/logical_vacc'];
add_block('casper_library_accumulators/simple_bram_vacc', logical_vacc);
set_param(logical_vacc, 'vec_len', '8', 'arith_type', 'Unsigned', 'n_bits', 'true', 'bin_pt', 'false');
run_linear_callback(logical_vacc);
state = get_param(logical_vacc, 'UserData');
assert(islogical(state.parameters.n_bits) && isequal(state.parameters.n_bits, true));
assert(islogical(state.parameters.bin_pt) && isequal(state.parameters.bin_pt, false));
check_accumulator_format(logical_vacc, 1, 0);
end

function check_xeng_preflight(blk)
% Use a populated graph. A rebuilt line with the same endpoints also fails.
good = snapshot(blk);
draw = @(bits, latency) xeng_init(blk, 'n_ants', 4, 'acc_len', 22, 'demux_factor', 2, ...
    'use_bram_delay', 1, 'n_bits', bits, 'bram_latency', latency);
expect_failure(@() draw(uint8(0), 2), 'casper:tapBitWidth');
assert(isequal(snapshot(blk), good));
expect_failure(@() draw(4, uint8(0)), 'casper:tapBramDelayLength');
assert(isequal(snapshot(blk), good));
% Only the shorter baseline delay is infeasible at this boundary.
expect_failure(@() draw(4, uint8(21)), 'casper:tapBramDelayLength');
assert(isequal(snapshot(blk), good));
fprintf('PASS X-engine tap preflight preserved all %d lines and state\n', numel(good{2}));
end

function check_cross_multiplier_migration(model)
blk = [model '/legacy_cross'];
add_block('casper_library_correlator/cross_multiplier', blk, 'streams', '1', ...
    'aggregation', '2', 'bit_width_in', 'uint8(4)', 'binary_point_in', 'uint8(3)');
get_param(blk, 'MaskWSVariables');
cache = get_param(blk, 'UserData');
args = cache.state_snapshot(3:end);
assert(isa(cache.parameters.bit_width_in, 'uint8'));
% Recreate Step 14's expressions and empty defaults with identical inputs.
pack = [blk '/pack0_0'];
unpack = [blk '/unpack0'];
converter = [blk '/cvrt0_0_0_real'];
set_param(pack, 'inputNum', 'aggregation');
set_param(unpack, 'outputNum', 'aggregation', 'outputWidth', 'bit_width_in*2');
set_param(converter, 'bit_width_i', 'uint8(9)');
save_state(blk, 'defaults', {}, args{:});
assert(same_state(blk, 'defaults', {}, args{:}));
assert(strcmp(get_param(pack, 'inputNum'), 'aggregation'));
assert(strcmp(get_param(unpack, 'outputNum'), 'aggregation'));
assert(strcmp(get_param(converter, 'bit_width_i'), 'uint8(9)'));
cross_multiplier_init(blk, args{:});
assert(strcmp(get_param(pack, 'inputNum'), 'double(aggregation)'));
assert(strcmp(get_param(unpack, 'outputNum'), 'double(aggregation)'));
assert(strcmp(get_param(unpack, 'outputWidth'), 'double(bit_width_in)*2'));
assert(strcmp(get_param(converter, 'bit_width_i'), '9'));
good = snapshot(blk);
cross_multiplier_init(blk, args{:});
assert(isequal(snapshot(blk), good));
disp('PASS Step 14 cross_multiplier migration and subsequent cache hit');
end

function check_resetless_retry(model)
load_system('casper_library_delays');
delay = [model '/fixed_port_bram'];
add_block('casper_library_delays/delay_bram', delay);
set_param(delay, 'LinkStatus', 'inactive', 'MaskInitialization', '', ...
    'DelayLen', '16', 'bram_latency', '2', 'async', 'off', 'UserData', []);
counter = [delay '/counter'];
if getSimulinkBlockHandle(counter) ~= -1, delete_block(counter); end
handle = add_resetless_counter(counter, 'off');
previous = evalin('base', 'casper_force_reuse_block');
cleanup = onCleanup(@() assignin('base', 'casper_force_reuse_block', previous));
assignin('base', 'casper_force_reuse_block', true);
draw = @(len, mode) delay_bram_init(delay, 'DelayLen', len, 'bram_latency', 2, 'async', mode);
draw(16, 'off');
before = snapshot_lines(delay);
values = get_param(counter, 'MaskValues');
assert(strcmp(get_param(counter, 'cnt_to'), '13') && strcmp(get_param(counter, 'en'), 'off'));
expect_failure(@() draw(32, 'on'), 'casper:bramCounterPorts');
assert(isequal(snapshot_lines(delay), before) && isequal(get_param(counter, 'MaskValues'), values));
cache = get_param(delay, 'UserData');
assert(isempty(cache.state));
draw(16, 'off');
assert(get_param(counter, 'Handle') == handle);
assert(strcmp(get_param(counter, 'cnt_to'), '13') && strcmp(get_param(counter, 'en'), 'off'));
assert_wires(delay, {'din/1', 'ram/2'; 'counter/1', 'ram/1'; 'constant/1', 'ram/3'; 'ram/1', 'dout/1'});
disp('PASS resetless 16/off -> rejected 32/on -> 16/off terminal=13 enable=off');
end

function check_legacy_bus_expand(model)
blk = [model '/legacy_bus_expand'];
add_block('casper_library_correlator/cmac/cmult*/a_expand', blk);
assert(any(strcmp(get_param(blk, 'MaskCallbacks'), 'bus_expand_callback();')));
set_param(blk, 'mode', 'divisions of arbitrary size', 'outputWidth', '[4 12 16 32]', ...
    'outputBinaryPt', '[0 4 8 16]', 'outputArithmeticType', '[0 1 0 1]', ...
    'outputToModelAsWell', 'on', 'outputToWorkspace', 'off');
get_param(blk, 'MaskWSVariables');

widths = {'4', '12', '16', '32'};
offsets = {'0', '-4', '-16', '-32'};
points = {'0', '4', '8', '16'};
types = {'Unsigned', 'Signed  (2''s comp)', 'Unsigned', 'Signed  (2''s comp)'};
outputs = {'msb_out4', 'out3', 'out2', 'lsb_out1'};
ports = get_param(blk, 'PortHandles');
assert(numel(ports.Outport) == numel(outputs));
for k = 1:numel(outputs)
    slice = sprintf('slice%d', 5 - k);
    reinterpret = sprintf('reinterpret%d', 5 - k);
    assert(strcmp(get_param([blk '/' slice], 'mode'), 'Upper Bit Location + Width'));
    assert(strcmp(get_param([blk '/' slice], 'base1'), 'MSB of Input'));
    assert(strcmp(get_param([blk '/' slice], 'nbits'), widths{k}));
    assert(strcmp(get_param([blk '/' slice], 'bit1'), offsets{k}));
    format = [blk '/' reinterpret];
    assert(strcmp(get_param(format, 'arith_type'), types{k}));
    assert(strcmp(get_param(format, 'bin_pt'), points{k}));
    assert(strcmp(get_param(format, 'force_arith_type'), 'on'));
    assert(strcmp(get_param(format, 'force_bin_pt'), 'on'));
    assert(strcmp(get_param([blk '/' outputs{k}], 'Port'), num2str(k)));
    assert_connected(blk, 'bus_in', slice);
    assert_connected(blk, slice, reinterpret);
    assert_connected(blk, reinterpret, outputs{k});
end
end

function check_delay_switch(tap, init, source, destination, lengths)
delay = [tap '/delay'];
connections = {[source '/1'], 'delay/1'; 'delay/1', [destination '/1']};
params = {'acc_len', 32, 'use_bram_delay', 1};
common = {'n_bits', 4, 'acc_len', 32, 'add_latency', 1, 'mult_latency', 2, ...
    'bram_latency', 2, 'mult_type', 1, 'use_bram_delay', 1};
if strcmp(get_param(tap, 'MaskType'), 'baseline_tap')
    round1 = [{'block_version', 4, 'n_ants', 4, 'ant_sep', 1}, common];
else
    round1 = [{'block_version', 3, 'n_ants', 4}, common];
end
init(tap, params{:});
assert(same_state(tap, round1{:}));
assert(strcmp(get_param(delay, 'MaskType'), 'delay_bram'));
assert_double_parameter(delay, 'DelayLen', lengths(1));
assert_double_parameter(delay, 'bram_latency', 2);
assert_wires(tap, connections);

if strcmp(get_param(tap, 'LinkStatus'), 'resolved')
    set_param(tap, 'LinkStatus', 'inactive');
end

% Both invalid BRAM requests must leave the healthy drawing and caches intact.
if strcmp(get_param(tap, 'MaskType'), 'baseline_tap')
    watched = {'Constant', 'const'; 'Constant', 'n_bits'; 'Counter', 'cnt_to'; 'Counter', 'n_bits'};
    short_bram = {'acc_len', 2, 'bram_latency', 2, 'use_bram_delay', 1};
    zero_latency = {'acc_len', 32, 'bram_latency', 0, 'use_bram_delay', 1};
else
    watched = {'sync_delay', 'DelayLen'};
    short_bram = {'n_ants', 2, 'acc_len', 2, 'bram_latency', 2, 'use_bram_delay', 1};
    zero_latency = {'n_ants', 4, 'acc_len', 32, 'bram_latency', 0, 'use_bram_delay', 1};
end
watched = [watched; {'dual_pol_cmac', 'acc_len'}];
read_children = @() cellfun(@(name, field) get_param([tap '/' name], field), ...
    watched(:,1), watched(:,2), 'UniformOutput', false);
read_drawing = @() {snapshot(tap), read_children(), get_mask_params(delay), ...
    get_param(delay, 'UserData'), get_param(delay, 'PortHandles')};
healthy = read_drawing();
expect_failure(@() init(tap, short_bram{:}), 'casper:tapBramDelayLength');
assert(isequal(read_drawing(), healthy));
expect_failure(@() init(tap, zero_latency{:}), 'casper:tapBramDelayLength');
assert(isequal(read_drawing(), healthy));

% Same-key child edits must be checked by value, including the CMAC options.
faults = {'dual_pol_cmac', 'bin_pt_in', '2', '3'; ...
    'dual_pol_cmac', 'multiplier_implementation', 'standard core', 'embedded multiplier core'};
if strcmp(get_param(tap, 'MaskType'), 'baseline_tap')
    faults = [faults; {'Constant', 'const', '31', '32'; 'Constant', 'n_bits', '6', '7'; ...
        'Counter', 'cnt_to', '126', '127'; 'Counter', 'n_bits', '6', '7'}];
    set_param([tap '/Constant'], 'const', '(32)');
    init(tap, params{:});
    assert(strcmp(get_param([tap '/Constant'], 'const'), '(32)'));
else
    faults = [faults; {'sync_delay', 'DelayLen', '1', '39'}];
end
cache = get_param(tap, 'UserData');
for k = 1:size(faults, 1)
    child = [tap '/' faults{k,1}];
    field = faults{k,2};
    set_param(child, field, faults{k,3});
    assert(strcmp(get_param(child, field), faults{k,3}));
    assert(isequal(get_param(tap, 'UserData'), cache));
    init(tap, params{:});
    assert(strcmp(get_param(child, field), faults{k,4}));
    assert_wires(tap, connections);
end
if strcmp(get_param(tap, 'MaskType'), 'auto_tap')
    callback = get_param(delay, 'MaskInitialization');
    set_param(delay, 'MaskInitialization', '');
    before = snapshot(tap);
    delay_cache = get_param(delay, 'UserData');
    delay_params = get_mask_params(delay);
    ports = get_param(delay, 'PortHandles');
    expect_failure(@() init(tap, params{:}, 'n_ants', 0), 'casper:autoTapAntennaCount');
    assert(isequal(snapshot(tap), before) && isequal(get_param(delay, 'UserData'), delay_cache));
    assert(isequal(get_mask_params(delay), delay_params) && isequal(get_param(delay, 'PortHandles'), ports));
    set_param(delay, 'MaskInitialization', callback);
end

% Replay the saved Round 1 key with each data edge open in turn.
for k = 1:size(connections, 1)
    delete_line(tap, connections{k,:});
    save_state(tap, round1{:});
    target = fileparts(connections{k,2});
    ports = get_param([tap '/' target], 'PortConnectivity');
    assert(ports(1).SrcBlock == -1 && same_state(tap, round1{:}));
    init(tap, params{:});
    assert_wires(tap, connections);
end

% Repair a wrong driver while preserving branches on both source nets.
add_block('built-in/Constant', [tap '/wrong_driver']);
add_block('built-in/Terminator', [tap '/wrong_fanout']);
add_block('built-in/Terminator', [tap '/data_fanout']);
delete_line(tap, connections{1,:});
fanout = {'wrong_driver/1', 'wrong_fanout/1'; [source '/1'], 'data_fanout/1'};
for k = 1:size(fanout, 1), add_line(tap, fanout{k,:}, 'autorouting', 'on'); end
add_line(tap, 'wrong_driver/1', 'delay/1', 'autorouting', 'on');
data_line = get_param([tap '/' source], 'LineHandles');
set_param(data_line.Outport(1), 'Name', 'healthy_fanout');
assert_wires(tap, {'wrong_driver/1', 'delay/1'});
assert(same_state(tap, round1{:}));
init(tap, params{:});
assert_wires(tap, [connections; fanout]);
data_line = get_param([tap '/' source], 'LineHandles');
assert(strcmp(get_param(data_line.Outport(1), 'Name'), 'healthy_fanout'));

set_param(tap, 'use_bram_delay', '0');
params = get_mask_params(tap);
init(tap, params{:});
assert(strcmp(get_param(delay, 'MaskType'), 'delay_slr'));
assert_sync_delay(delay);
assert_double_parameter(delay, 'DelayLen', lengths(1));
assert_wires(tap, connections);

% Keep the tap key unchanged while testing deferred SLR repairs.
cache = get_param(tap, 'UserData');
callback = get_param(delay, 'MaskInitialization');
set_param(delay, 'MaskInitialization', '');
dly = [delay '/dly'];
slr_connections = {'din/1', 'dly/1'; 'dly/1', 'dout/1'};
for target = {dly, delay}
    block = target{1};
    set_param(block, 'Commented', 'through');
    assert(strcmp(get_param(block, 'Commented'), 'through'));
    assert(isequal(get_param(tap, 'UserData'), cache));
    init(tap, params{:});
    assert(strcmp(get_param(block, 'Commented'), 'off'));
    assert_wires(delay, slr_connections);
    assert_wires(tap, connections);
end
set_param(dly, 'latency', '1');
assert_sync_delay(delay);
assert(isequal(get_param(tap, 'UserData'), cache));
init(tap, params{:});
assert(strcmp(get_param(dly, 'latency'), 'double(DelayLen)'));
assert_double_parameter(dly, 'latency', lengths(1));
assert_wires(tap, connections);

% A model variable shadows MATLAB's builtin pi in this custom expression.
workspace = get_param(bdroot(tap), 'ModelWorkspace');
workspace.assignin('pi', 8);
expr = 'DelayLen + round(pi) - 3';
set_param(dly, 'latency', expr);
get_param(delay, 'MaskWSVariables');
[value, resolved] = slResolve(expr, dly, 'expression');
assert(resolved && isa(value, 'double') && value == lengths(1) + 5);
assert(isequal(get_param(tap, 'UserData'), cache));
init(tap, params{:});
assert(strcmp(get_param(dly, 'latency'), 'double(DelayLen)'));
assert_double_parameter(dly, 'latency', lengths(1));
workspace.evalin('clear pi');

% Leave the delay block and its parameters in place but bypass its output.
delete_line(delay, 'dly/1', 'dout/1');
add_line(delay, 'din/1', 'dout/1', 'autorouting', 'on');
assert_wires(delay, {'din/1', 'dout/1'; 'din/1', 'dly/1'});
assert_wires(tap, connections);
assert(isequal(get_param(tap, 'UserData'), cache));
init(tap, params{:});
assert_wires(delay, {'din/1', 'dly/1'; 'dly/1', 'dout/1'});
assert_wires(tap, connections);

set_param(delay, 'async', 'on');
delay_slr_init(delay, 'DelayLen', lengths(1), 'async', 'on');
ports = get_param(delay, 'PortHandles');
assert(strcmp(get_param(delay, 'async'), 'on') && numel(ports.Inport) == 2);
assert(isequal(get_param(tap, 'UserData'), cache));
init(tap, params{:});
assert_sync_delay(delay);
assert_wires(tap, connections);
set_param(delay, 'MaskInitialization', callback);
get_param(delay, 'MaskWSVariables');
assert_double_parameter(dly, 'latency', lengths(1));

% Resize with the stock delay callback installed and a commented child.
assert(~isempty(get_param(delay, 'MaskInitialization')));
set_param(dly, 'Commented', 'through');
assert(strcmp(get_param(dly, 'Commented'), 'through'));
set_param(tap, 'acc_len', '64');
params = get_mask_params(tap);
init(tap, params{:});
assert(strcmp(get_param(dly, 'Commented'), 'off'));
assert_sync_delay(delay);
assert_double_parameter(dly, 'latency', lengths(2));
assert_wires(delay, slr_connections);
assert_wires(tap, connections);

set_param(tap, 'use_bram_delay', '1', 'acc_len', '64', 'bram_latency', '3');
params = get_mask_params(tap);
init(tap, params{:});
assert(strcmp(get_param(delay, 'MaskType'), 'delay_bram'));
assert_sync_delay(delay);
assert_double_parameter(delay, 'DelayLen', lengths(2));
assert_double_parameter(delay, 'bram_latency', 3);
assert_wires(tap, connections);

% Emulate a portless BRAM with deferred mask initialization.
callback = get_param(delay, 'MaskInitialization');
set_param(delay, 'MaskInitialization', '', 'DelayLen', '0');
delay_bram_init(delay, 'DelayLen', 0);
ports = get_param(delay, 'PortHandles');
assert(isempty(ports.Inport) && isempty(ports.Outport));
init(tap, params{:});
assert_sync_delay(delay);
assert_wires(tap, connections);
set_param(delay, 'MaskInitialization', callback);
get_param(delay, 'MaskWSVariables');
end

function check_deferred_bram_resize(model)
tap = [model '/deferred_bram'];
add_block('casper_library_correlator/baseline_tap', tap, ...
    'acc_len', '4', 'use_bram_delay', '1', 'bram_latency', '2');
params = get_mask_params(tap);
baseline_tap_init(tap, params{:});
delay = [tap '/delay'];
counter = [delay '/counter'];
ram = [delay '/ram'];
assert_sync_delay(delay);
assert(strcmp(get_param(counter, 'n_bits'), '2'));
assert(strcmp(get_param(ram, 'depth'), '2^2'));
assert_double_parameter(ram, 'depth', 4);
callback = get_param(delay, 'MaskInitialization');
set_param(delay, 'MaskInitialization', '');

set_param(tap, 'acc_len', '32');
params = get_mask_params(tap);
baseline_tap_init(tap, params{:});
assert_sync_delay(delay);
assert(strcmp(get_param(counter, 'n_bits'), '5'));
assert(strcmp(get_param(ram, 'depth'), '2^5'));
assert_double_parameter(ram, 'depth', 32);
% The stock counter and RAM keep live, double-valued mask bindings.
terminal = 'double(DelayLen) - double(bram_latency) - 1';
latency = 'double(bram_latency)';
assert(strcmp(get_param(counter, 'cnt_to'), terminal));
assert(strcmp(get_param(ram, 'latency'), latency));
assert_double_parameter(counter, 'cnt_to', 29);
assert_double_parameter(ram, 'latency', 2);
connections = {'a_del/1', 'delay/1'; 'delay/1', 'Delay3/1'};
assert_wires(tap, connections);

% Each fault leaves the tap cache and both external edges intact.
cache = get_param(tap, 'UserData');
set_param(counter, 'cnt_to', '29');
set_param(delay, 'DelayLen', '4');
assert(isequal(get_param(tap, 'UserData'), cache));
assert_wires(tap, connections);
baseline_tap_init(tap, params{:});
assert(strcmp(get_param(delay, 'DelayLen'), '32'));

faults = {delay, 'DelayLen', 'uint8(32)', '32', 32; ...
    counter, 'n_bits', '2', '5', 5; ram, 'depth', '4', '2^5', 32; ...
    counter, 'cnt_to', '1', terminal, 29; ...
    ram, 'latency', 'bram_latency + 1', latency, 2};
for k = 1:size(faults, 1)
    child = faults{k,1};
    field = faults{k,2};
    set_param(child, field, faults{k,3});
    assert(isequal(get_param(tap, 'UserData'), cache));
    assert_wires(tap, connections);
    baseline_tap_init(tap, params{:});
    assert(strcmp(get_param(child, field), faults{k,4}));
    assert_double_parameter(child, field, faults{k,5});
    assert_wires(tap, connections);
end

delete_line(delay, 'ram/1', 'dout/1');
add_line(delay, 'din/1', 'dout/1', 'autorouting', 'on');
ram_inputs = {'din/1', 'ram/2'; 'counter/1', 'ram/1'; 'constant/1', 'ram/3'};
assert_wires(delay, [ram_inputs; {'din/1', 'dout/1'}]);
assert_wires(tap, connections);
assert(isequal(get_param(tap, 'UserData'), cache));
baseline_tap_init(tap, params{:});
assert_wires(delay, [ram_inputs; {'ram/1', 'dout/1'}]);
assert_wires(tap, connections);

set_param(delay, 'MaskInitialization', callback);
get_param(delay, 'MaskWSVariables');
assert_double_parameter(delay, 'DelayLen', 32);
assert_double_parameter(counter, 'cnt_to', 29);
assert_double_parameter(ram, 'latency', 2);
end

function assert_sync_delay(delay)
assert(strcmp(get_param(delay, 'async'), 'off'));
ports = get_param(delay, 'PortHandles');
assert(numel(ports.Inport) == 1 && numel(ports.Outport) == 1);
for field = {'Enable', 'Trigger', 'Ifaction', 'Reset', 'State'}
    assert(~isfield(ports, field{1}) || isempty(ports.(field{1})));
end
end

function check_parent_mask_scope(model, workspace)
parent = [model '/masked_parent'];
add_block('built-in/SubSystem', parent);
mask = Simulink.Mask.create(parent);
for name = {'tap_acc', 'acc_len'}
    workspace.assignin(name{1}, 32);
    mask.addParameter('Type', 'edit', 'Name', name{1}, 'Value', '64');
end
tap = [parent '/tap'];
auto = [parent '/auto'];
add_block('casper_library_correlator/baseline_tap', tap, 'acc_len', 'acc_len');
add_block('casper_library_correlator/auto_tap', auto, 'acc_len', 'tap_acc');
for samples = [64 128]
    set_param(parent, 'acc_len', num2str(samples), 'tap_acc', num2str(samples));
    tap_params = get_mask_params(tap);
    auto_params = get_mask_params(auto);
    baseline_tap_init(tap, tap_params{:});
    auto_tap_init(auto, auto_params{:});
    for instance = {tap, auto}
        assert(strcmp(get_param([instance{1} '/dual_pol_cmac'], 'acc_len'), num2str(samples)));
    end
end

workspace.assignin('n_bits', 4);
mask.addParameter('Type', 'edit', 'Name', 'n_bits', 'Value', '8');
set_param(parent, 'acc_len', '64');
for instance = {tap, auto}
    blk = instance{1};
    init = str2func([get_param(blk, 'MaskType') '_init']);
    set_param(blk, 'acc_len', '32', 'n_bits', '4');
    vars = get_param(blk, 'MaskWSVariables');
    assert(isequal(vars(strcmp({vars.Name}, 'acc_len')).Value, 32));
    assert(isequal(vars(strcmp({vars.Name}, 'n_bits')).Value, 4));
    for override = {'acc_len', '(acc_len)'; 'n_bits', '(n_bits)'}
        init(blk, 'acc_len', override{1}, 'n_bits', override{2});
        assert(strcmp(get_param([blk '/dual_pol_cmac'], 'acc_len'), '64'));
        assert(strcmp(get_param([blk '/dual_pol_cmac'], 'n_bits_in'), '8'));
    end
end
workspace.evalin('clear tap_acc acc_len n_bits');
end

function assert_mask_class(blk, name, expected)
cache = get_param(blk, 'UserData');
actual = cache.parameters.(name);
assert(isa(actual, class(expected)) && isequal(actual, expected));
end

function check_latencies(blk, draw, child)
for add = [0 1]
    mult = 1 - add;
    draw(uint8(add), logical(mult));
    assert_mask_class(blk, 'add_latency', uint8(add));
    assert_mask_class(blk, 'mult_latency', logical(mult));
    assert(strcmp(get_param([blk '/' child], 'add_latency'), num2str(add)));
    assert(strcmp(get_param([blk '/' child], 'mult_latency'), num2str(mult)));
    good = snapshot(blk);
    for bad = {[-3 4], [4 -3], [0 0]}
        pair = bad{1};
        expect_failure(@() draw(pair(1), pair(2)), 'nonnegative add_latency and mult_latency');
        assert(isequal(snapshot(blk), good));
        draw(add, mult);
        assert_mask_class(blk, 'add_latency', add);
        assert_mask_class(blk, 'mult_latency', mult);
        assert(isequal(snapshot(blk), good));
    end
end
end

function check_legacy_migration(model)
legacy = fileread(fullfile(fileparts(mfilename('fullpath')), 'xeng_test.mdl'));
callback = regexp(legacy, 'MaskInitialization\s+"(baseline_tap_init\(gcb,[^"]+)"', 'tokens', 'once');
callback = strrep(callback{1}, '\n', newline);
tap = [model '/legacy'];
add_block('casper_library_correlator/baseline_tap', tap);
set_param(tap, 'LinkStatus', 'inactive', 'MaskInitialization', '');
mask = Simulink.Mask.get(tap);
mask.delete();
mask = Simulink.Mask.create(tap);
mask.Type = 'baseline_tap';
mask.SelfModifiable = 'on';
mask.addParameter('Type', 'edit', 'Name', 'ant_sep', 'Value', '2');
mask.addParameter('Type', 'edit', 'Name', 'use_ded_mult', 'Value', '0');
mask.addParameter('Type', 'edit', 'Name', 'use_bram_delay', 'Value', '1');
workspace = get_param(model, 'ModelWorkspace');
workspace.assignin('n_ants', 8);
workspace.assignin('n_bits', 4);
workspace.assignin('acc_len', 64);
workspace.assignin('add_latency', 1);
workspace.assignin('mult_latency', 1);
workspace.assignin('bram_latency', 1);

% Reproduce the saved unmasked subsystem, port order, fanout and placement.
cmac = [tap '/dual_pol_cmac'];
position = [405 98 480 172];
wires = {'Delay3/1', 'dual_pol_cmac/1'; 'Mux/1', 'dual_pol_cmac/2'; ...
    'acc_in/1', 'dual_pol_cmac/3'; 'Delay1/1', 'dual_pol_cmac/4'; ...
    'valid_in/1', 'dual_pol_cmac/5'; 'dual_pol_cmac/1', 'acc_out/1'; ...
    'dual_pol_cmac/2', 'valid_out/1'};
for k = 1:size(wires, 1), delete_line(tap, wires{k,:}); end
delete_block(cmac);
add_block('built-in/SubSystem', cmac);
for k = 1:5, add_block('built-in/Inport', [cmac '/in' num2str(k)]); end
for k = 1:2, add_block('built-in/Outport', [cmac '/out' num2str(k)]); end
% Simulink can resize the subsystem as its ports are created and snap its position.
set_param(cmac, 'Position', position);
position = get_param(cmac, 'Position');
for k = 1:size(wires, 1), add_line(tap, wires{k,:}, 'autorouting', 'on'); end
wires = [wires; {'Delay3/1', 'a_del_out/1'; 'Delay1/1', 'rst_out/1'}];
assert(strcmp(get_param(cmac, 'StaticLinkStatus'), 'none') && strcmp(get_param(cmac, 'Mask'), 'off'));
assert(isequal(get_param(cmac, 'Position'), position));
assert_wires(tap, wires);
names = get_param(tap, 'MaskNames');
assert(isequal(names(:), {'ant_sep'; 'use_ded_mult'; 'use_bram_delay'}));
mask.Initialization = callback;
implementations = {'behavioral HDL', 'embedded multiplier core', 'standard core'};
for selector = 0:2
    set_param(tap, 'use_ded_mult', num2str(selector));
    run_legacy_callback(tap, 2, selector, 1, callback);
    assert_wires(tap, wires);
    assert(isequal(get_param(cmac, 'Position'), position));
    assert(strcmp(get_param(cmac, 'multiplier_implementation'), implementations{selector+1}));
    check_selection(tap, '64', '128', '511', '9');
end
good = snapshot(tap);
baseline_tap_init(tap, 'mult_type', 2, 'ant_sep', 2, 'use_ded_mult', 0, 'use_bram_delay', 1);
assert(isequal(snapshot(tap), good));

% Replay the version-3 delete/add and seed its successful hash. The next
% callback with the same selector must repair even a previously saved tap.
mask.Initialization = '';
delete_block(cmac);
add_block('casper_library_correlator/dual_pol_cmac', cmac, 'Position', [700 400 775 474]);
assert(~isequal(get_param(cmac, 'Position'), position));
ports = get_param(cmac, 'PortConnectivity');
assert(all([ports(1:5).SrcBlock] == -1));
acc = get_param([tap '/acc_out'], 'PortConnectivity');
valid = get_param([tap '/valid_out'], 'PortConnectivity');
assert(acc(1).SrcBlock == -1 && valid(1).SrcBlock == -1);
params = good{1}.parameters;
params.block_version = 3;
args = namedargs2cell(params);
save_state(tap, args{:});
mask.Initialization = callback;
run_legacy_callback(tap, 2, 2, 1, callback);
assert_wires(tap, wires);
assert(isequal(get_param(cmac, 'Position'), position));
assert(strcmp(get_param(cmac, 'multiplier_implementation'), implementations{3}));

% The version-3 placement also wins when the disconnected CMAC needs replacement.
mask.Initialization = '';
delete_block(cmac);
add_block('casper_library_correlator/dual_pol_cmac', cmac, 'Position', [10 10 85 84]);
set_param(cmac, 'LinkStatus', 'none');
assert(strcmp(get_param(cmac, 'StaticLinkStatus'), 'none'));
assert(~isequal(get_param(cmac, 'Position'), position));
ports = get_param(cmac, 'PortConnectivity');
assert(all([ports(1:5).SrcBlock] == -1));
save_state(tap, args{:});
mask.Initialization = callback;
run_legacy_callback(tap, 2, 2, 1, callback);
assert_wires(tap, wires);
assert(isequal(get_param(cmac, 'Position'), position));
assert(strcmp(get_param(cmac, 'StaticLinkStatus'), 'inactive'));

for k = 8:9
    cache = get_param(tap, 'UserData');
    delete_line(tap, wires{k,:});
    assert(isequal(get_param(tap, 'UserData'), cache));
    run_legacy_callback(tap, 2, 2, 1, callback);
    assert_wires(tap, wires);
end

% Preserve placement for swapped outputs on both current and version-3 drawings.
mask.Initialization = '';
moved_position = [520 138 595 212];
set_param(cmac, 'Position', moved_position);
moved_position = get_param(cmac, 'Position');
assert(~isequal(moved_position, position));
swapped = {'dual_pol_cmac/2', 'acc_out/1'; 'dual_pol_cmac/1', 'valid_out/1'};
for version = [4 3]
    if version == 3
        save_state(tap, args{:});
        for k = 1:5, delete_line(tap, wires{k,:}); end
        ports = get_param(cmac, 'PortConnectivity');
        assert(all([ports(1:5).SrcBlock] == -1));
    end
    cache = get_param(tap, 'UserData');
    for k = 6:7, delete_line(tap, wires{k,:}); end
    for k = 1:size(swapped, 1), add_line(tap, swapped{k,:}, 'autorouting', 'on'); end
    assert_wires(tap, swapped);
    assert(isequal(get_param(tap, 'UserData'), cache));
    run_legacy_callback(tap, 2, 2, 1, callback);
    assert_wires(tap, wires);
    assert(isequal(get_param(cmac, 'Position'), moved_position));
end
check_legacy_bram_binding(tap);
mask.Initialization = callback;
end

function check_legacy_bram_binding(tap)
params = {'ant_sep', 2, 'use_ded_mult', 2, 'use_bram_delay', 1, 'acc_len', 16, 'bram_latency', 2};
baseline_tap_init(tap, params{:});
delay = [tap '/delay'];
mask = make_legacy_bram_delay(delay, 'on');
counter = [delay '/Counter'];
ram = [delay '/Single Port RAM'];
legacy_wires = {'In1/1', 'Single Port RAM/2'; 'Counter/1', 'Single Port RAM/1'; ...
    'Constant2/1', 'Single Port RAM/3'; 'Single Port RAM/1', 'Out1/1'};
assert_wires(delay, legacy_wires);
delay_handle = get_param(delay, 'Handle');
baseline_tap_init(tap, 'bram_latency', 3, params{:});
assert(get_param(delay, 'Handle') == delay_handle);
assert_double_parameter(ram, 'latency', 3);
assert_double_parameter(counter, 'cnt_to', 12);
baseline_tap_init(tap, params{:});
assert(get_param(delay, 'Handle') == delay_handle);
assert_wires(delay, legacy_wires);
assert_double_parameter(ram, 'latency', 2);
assert_double_parameter(counter, 'cnt_to', 13);
set_param(ram, 'initVector', 'zeros(1, 2^BitWidth)');
baseline_tap_init(tap, params{:});
assert(strcmp(get_param(ram, 'initVector'), 'zeros(1, 2^BitWidth)'));

% A modern child name can belong to an unrelated block in a legacy delay.
stray = [delay '/ram'];
add_block('built-in/Constant', stray, 'Commented', 'on');
set_param(counter, 'Commented', 'on');
set_param(delay, 'Commented', 'through');
assert(strcmp(get_param(counter, 'Commented'), 'on') && strcmp(get_param(delay, 'Commented'), 'through'));
baseline_tap_init(tap, params{:});
assert(get_param(delay, 'Handle') == delay_handle);
assert(strcmp(get_param(counter, 'Commented'), 'off') && strcmp(get_param(delay, 'Commented'), 'off'));
assert(strcmp(get_param(stray, 'Commented'), 'on'));
assert_wires(delay, legacy_wires);
assert_wires(tap, {'a_del/1', 'delay/1'; 'delay/1', 'Delay3/1'});

constant = [tap '/Constant'];
marker = ['(' get_param(constant, 'const') ')'];
set_param(constant, 'const', marker);
before = snapshot(tap);
baseline_tap_init(tap, params{:});
assert(isequal(snapshot(tap), before) && strcmp(get_param(constant, 'const'), marker));
assert_wires(delay, legacy_wires);
delete_block(stray);

% The width is numerically correct, but the owning workspace binds it as uint8.
mask.Initialization = 'BitWidth = uint8(4);';
mask_names = get_param(delay, 'MaskNames');
assert(isequal(mask_names(:), {'DelayLen'; 'bram_latency'}));
get_param(delay, 'MaskWSVariables');
[width, resolved] = slResolve('BitWidth', counter, 'expression');
assert(resolved && isa(width, 'uint8') && isequal(width, uint8(4)));
assert(isequal(snapshot(tap), before));
baseline_tap_init(tap, params{:});
assert_modern_bram_delay(tap, delay);

% A numeric dialog literal can still bind as text in the child workspace.
make_legacy_bram_delay(delay, 'off');
mask_vars = get_param(delay, 'MaskVariables');
assert(~isempty(regexp(mask_vars, '(?:^|;)\s*bram_latency\s*=\s*&', 'once')));
get_param(delay, 'MaskWSVariables');
[lat, resolved] = slResolve('bram_latency', ram, 'expression');
assert(resolved && ischar(lat) && strcmp(lat, '2'));
baseline_tap_init(tap, params{:});
assert_modern_bram_delay(tap, delay);

% A free-running counter has the right width and limit but ignores the limit.
counter = [delay '/counter'];
tap_cache = get_param(tap, 'UserData');
delay_cache = get_param(delay, 'UserData');
set_param(counter, 'cnt_type', 'Free Running');
assert(strcmpi(get_param(counter, 'cnt_type'), 'Free Running'));
assert(strcmp(get_param(counter, 'n_bits'), '4'));
assert(strcmp(get_param(counter, 'cnt_to'), 'double(DelayLen) - double(bram_latency) - 1'));
assert_double_parameter(counter, 'cnt_to', 13);
assert(isequal(get_param(tap, 'UserData'), tap_cache));
assert(isequal(get_param(delay, 'UserData'), delay_cache));
baseline_tap_init(tap, params{:});
assert_modern_bram_delay(tap, delay);

% A legacy BRAM callback that adds an extra first output during resize must
% be replaced rather than wired to the shifted output port.
mask = make_legacy_bram_delay(delay, 'on');
mask.Initialization = ['BitWidth = max(ceil(log2(DelayLen)), 2); ' ...
    'if bram_latency == 3 && getSimulinkBlockHandle([gcb ''/extra_out'']) == -1, ' ...
    'add_block(''built-in/Outport'', [gcb ''/extra_out''], ''Port'', ''1''); end'];
baseline_tap_init(tap, 'bram_latency', 3, params{:});
assert(getSimulinkBlockHandle([delay '/extra_out']) == -1);
assert_sync_delay(delay);
assert_double_parameter(delay, 'bram_latency', 3);
assert_wires(tap, {'a_del/1', 'delay/1'; 'delay/1', 'Delay3/1'});
assert_wires(delay, {'din/1', 'ram/2'; 'counter/1', 'ram/1'; 'constant/1', 'ram/3'; 'ram/1', 'dout/1'});

% A malformed delay mask missing a required field must be replaced cleanly.
set_param(delay, 'MaskInitialization', '');
mask = Simulink.Mask.get(delay);
mask.removeParameter('bram_latency');
assert(~any(strcmp('bram_latency', get_param(delay, 'MaskNames'))));
baseline_tap_init(tap, params{:});
assert_modern_bram_delay(tap, delay);

% A two-field BRAM mask over complete modern child names must uncomment its
% counter in place rather than replacing the delay block.
set_param(delay, 'MaskInitialization', '');
mask = Simulink.Mask.get(delay);
mask.delete();
mask = Simulink.Mask.create(delay);
mask.Type = 'delay_bram';
mask.SelfModifiable = 'on';
mask.addParameter('Type', 'edit', 'Name', 'DelayLen', 'Evaluate', 'on', 'Value', '16');
mask.addParameter('Type', 'edit', 'Name', 'bram_latency', 'Evaluate', 'on', 'Value', '2');
mask.Initialization = '';
delay_handle = get_param(delay, 'Handle');
counter = [delay '/counter'];
set_param(counter, 'Commented', 'on');
assert(strcmp(get_param(counter, 'Commented'), 'on'));
baseline_tap_init(tap, params{:});
assert(get_param(delay, 'Handle') == delay_handle);
assert(strcmp(get_param(counter, 'Commented'), 'off'));
assert_wires(tap, {'a_del/1', 'delay/1'; 'delay/1', 'Delay3/1'});
assert_wires(delay, {'din/1', 'ram/2'; 'counter/1', 'ram/1'; 'constant/1', 'ram/3'; 'ram/1', 'dout/1'});

% A third field rules out the saved two-field schema even with literal children.
cache = get_param(tap, 'UserData');
mask.addParameter('Type', 'checkbox', 'Name', 'use_dsp48', 'Evaluate', 'off', 'Value', 'off');
mask.getParameter('DelayLen').Evaluate = 'off';
set_param(delay, 'DelayLen', ' 16');
set_param(delay, 'DelayLen', '16');
set_param(counter, 'cnt_to', '13');
set_param([delay '/ram'], 'depth', '16', 'latency', '2');
names = get_param(delay, 'MaskNames');
assert(numel(names) == 3 && all(ismember({'DelayLen', 'bram_latency', 'use_dsp48'}, names)));
assert(~isempty(regexp(get_param(delay, 'MaskVariables'), '(?:^|;)\s*DelayLen\s*=\s*&', 'once')));
assert(isequal(get_param(tap, 'UserData'), cache));
baseline_tap_init(tap, params{:});
assert(get_param(delay, 'Handle') ~= delay_handle);
assert(~isempty(regexp(get_param(delay, 'MaskVariables'), '(?:^|;)\s*DelayLen\s*=\s*@', 'once')));
assert_modern_bram_delay(tap, delay);

% Also verify malformed SLR missing DelayLen is replaced cleanly.
slr_params = {'ant_sep', 2, 'use_ded_mult', 2, 'use_bram_delay', 0, 'acc_len', 16, 'bram_latency', 2};
baseline_tap_init(tap, slr_params{:});
set_param(delay, 'MaskInitialization', '');
mask = Simulink.Mask.get(delay);
mask.removeParameter('DelayLen');
assert(~any(strcmp('DelayLen', get_param(delay, 'MaskNames'))));
baseline_tap_init(tap, slr_params{:});
assert(strcmp(get_param(delay, 'MaskType'), 'delay_slr'));
assert_sync_delay(delay);
assert_double_parameter(delay, 'DelayLen', 16);
assert_double_parameter([delay '/dly'], 'latency', 16);
assert(strcmp(strtrim(get_param(delay, 'MaskInitialization')), ...
    strtrim(get_param('casper_library_delays/delay_slr', 'MaskInitialization'))));
assert_wires(tap, {'a_del/1', 'delay/1'; 'delay/1', 'Delay3/1'});
assert_wires(delay, {'din/1', 'dly/1'; 'dly/1', 'dout/1'});
end

function check_round10_regressions(model)
% P1 #1: cached BRAM write_mode / en and SLR en held low must invalidate cache and repair.
tap = [model '/r10_tap'];
add_block('casper_library_correlator/baseline_tap', tap);
bram_params = {'n_ants', 6, 'ant_sep', 1, 'n_bits', 4, 'acc_len', 16, ...
    'add_latency', 1, 'mult_latency', 2, 'bram_latency', 2, 'mult_type', 1, 'use_bram_delay', 1};
baseline_tap_init(tap, bram_params{:});
delay = [tap '/delay'];
ram = [delay '/ram'];
counter = [delay '/counter'];
ram_dialog = get_param(ram, 'DialogParameters');
if isfield(ram_dialog, 'write_mode') && ~isempty(ram_dialog.write_mode.Enum)
    modes = ram_dialog.write_mode.Enum;
else
    modes = Simulink.Mask.get(ram).getParameter('write_mode').TypeOptions;
end
alt_modes = modes(~strcmpi(modes, 'Read before write'));
assert(~isempty(alt_modes));
cache = get_param(tap, 'UserData');
set_param(ram, 'write_mode', alt_modes{1});
assert(~strcmpi(get_param(ram, 'write_mode'), 'Read before write') && isequal(get_param(tap, 'UserData'), cache));
baseline_tap_init(tap, bram_params{:});
assert(strcmpi(get_param(ram, 'write_mode'), 'Read before write'));
assert(strcmpi(get_param(ram, 'en'), 'off') && strcmpi(get_param(counter, 'en'), 'off'));

cache = get_param(tap, 'UserData');
set_param(counter, 'en', 'on');
assert(strcmpi(get_param(counter, 'en'), 'on') && isequal(get_param(tap, 'UserData'), cache));
baseline_tap_init(tap, bram_params{:});
assert(strcmpi(get_param(counter, 'en'), 'off'));

cache = get_param(tap, 'UserData');
set_param(ram, 'en', 'on');
assert(strcmpi(get_param(ram, 'en'), 'on') && isequal(get_param(tap, 'UserData'), cache));
baseline_tap_init(tap, bram_params{:});
assert(strcmpi(get_param(ram, 'en'), 'off'));
assert_modern_bram_delay(tap, delay);

% A count of 95 requires a limit even though the seven-bit width is correct.
selector = [tap '/Counter'];
cache = get_param(tap, 'UserData');
set_param(selector, 'cnt_type', 'Free Running');
assert(strcmpi(get_param(selector, 'cnt_type'), 'Free Running'));
assert(strcmp(get_param(selector, 'cnt_to'), '95'));
assert(isequal(get_param(tap, 'UserData'), cache));
baseline_tap_init(tap, bram_params{:});
assert(strcmpi(get_param(selector, 'cnt_type'), 'Count Limited'));
assert(strcmpi(get_param(selector, 'operation'), 'Up'));
assert(strcmp(get_param(selector, 'en'), 'off') && strcmp(get_param(selector, 'rst'), 'on'));
assert_double_parameter(selector, 'cnt_to', 95);
assert_wires(tap, {'rst/1', 'Counter/1'});
for fault = {'start_count', '1', 0; 'cnt_by_val', '5', 1}.'
    set_param(selector, fault{1}, fault{2});
    assert(strcmp(get_param(selector, fault{1}), fault{2}));
    assert(isequal(get_param(tap, 'UserData'), cache));
    baseline_tap_init(tap, bram_params{:});
    assert_double_parameter(selector, fault{1}, fault{3});
end

branches = {'Delay3/1', 'a_del_out/1'; 'Delay1/1', 'rst_out/1'};
for k = 1:size(branches, 1)
    delete_line(tap, branches{k,:});
    assert(isequal(get_param(tap, 'UserData'), cache));
    baseline_tap_init(tap, bram_params{:});
    assert_wires(tap, branches);
end

% Exercise scalar and vector zeros without triggering a redraw, then inject faults.
callback = get_param(delay, 'MaskInitialization');
set_param(delay, 'MaskInitialization', '');
for expression = {'0', 'zeros(1, 16)', 'zeros(16, 1)'}
    set_param(ram, 'initVector', expression{1});
    baseline_tap_init(tap, bram_params{:});
    assert(strcmp(get_param(ram, 'initVector'), expression{1}));
end
set_param(ram, 'initVector', 'ones(1, 16)');
assert(strcmp(get_param(ram, 'initVector'), 'ones(1, 16)'));
assert(isequal(get_param(tap, 'UserData'), cache));
baseline_tap_init(tap, bram_params{:});
[initial_contents, resolved] = slResolve(get_param(ram, 'initVector'), ram, 'expression');
assert(resolved && isequal(initial_contents, 0));
set_param(counter, 'bin_pt', '1');
assert_double_parameter(counter, 'bin_pt', 1);
assert(isequal(get_param(tap, 'UserData'), cache));
baseline_tap_init(tap, bram_params{:});
assert_double_parameter(counter, 'bin_pt', 0);
set_param(delay, 'MaskInitialization', callback);
assert_modern_bram_delay(tap, delay);
check_bram_hardware(tap, @() baseline_tap_init(tap, bram_params{:}));

delay_wires = {'a_del/1', 'delay/1'; 'delay/1', 'Delay3/1'};
check_enabled_delay(tap, @() baseline_tap_init(tap, bram_params{:}), delay_wires);
assert_modern_bram_delay(tap, delay);

% R11 P1 #1: modern BRAM with DelayLen Evaluate=off and numeric literals must still fail cache.
cache = get_param(tap, 'UserData');
set_param(delay, 'MaskInitialization', '');
bm = Simulink.Mask.get(delay);
bm.getParameter('DelayLen').Evaluate = 'off';
set_param(delay, 'DelayLen', ' 16');
set_param(delay, 'DelayLen', '16');
set_param(counter, 'cnt_to', '13');
set_param(ram, 'depth', '16', 'latency', '2');
assert(isequal(get_param(tap, 'UserData'), cache));
baseline_tap_init(tap, bram_params{:});
assert(~isempty(regexp(get_param(delay, 'MaskVariables'), '(?:^|;)\s*DelayLen\s*=\s*@', 'once')));
assert_modern_bram_delay(tap, delay);

% bram_latency must be evaluated even when DelayLen and the literal children match.
cache = get_param(tap, 'UserData');
set_param(delay, 'MaskInitialization', '');
bm = Simulink.Mask.get(delay);
bm.getParameter('bram_latency').Evaluate = 'off';
set_param(delay, 'bram_latency', ' 2');
set_param(delay, 'bram_latency', '2');
set_param(counter, 'cnt_to', '13');
set_param(ram, 'latency', '2');
vars = get_param(delay, 'MaskVariables');
assert(~isempty(regexp(vars, '(?:^|;)\s*DelayLen\s*=\s*@', 'once')));
assert(~isempty(regexp(vars, '(?:^|;)\s*bram_latency\s*=\s*&', 'once')));
assert(isequal(get_param(tap, 'UserData'), cache));
baseline_tap_init(tap, bram_params{:});
assert(~isempty(regexp(get_param(delay, 'MaskVariables'), '(?:^|;)\s*bram_latency\s*=\s*@', 'once')));
assert_modern_bram_delay(tap, delay);

slr_params = {'n_ants', 4, 'ant_sep', 1, 'n_bits', 4, 'acc_len', 16, ...
    'add_latency', 1, 'mult_latency', 2, 'bram_latency', 2, 'mult_type', 1, 'use_bram_delay', 0};
baseline_tap_init(tap, slr_params{:});
dly = [delay '/dly'];
cache = get_param(tap, 'UserData');
set_param(dly, 'en', 'on');
add_block('built-in/Constant', [delay '/hold_low'], 'Value', '0');
add_line(delay, 'hold_low/1', 'dly/2', 'autorouting', 'on');
assert(strcmpi(get_param(dly, 'en'), 'on') && isequal(get_param(tap, 'UserData'), cache));
baseline_tap_init(tap, slr_params{:});
assert(strcmpi(get_param(dly, 'en'), 'off') && getSimulinkBlockHandle([delay '/hold_low']) == -1);
assert_sync_delay(delay);
assert_double_parameter(dly, 'latency', 16);
assert_wires(delay, {'din/1', 'dly/1'; 'dly/1', 'dout/1'});

% P1 #2: modern SLR with DelayLen Evaluate=off binds as text and must be repaired on both taps.
set_param(delay, 'MaskInitialization', '');
m = Simulink.Mask.get(delay);
m.getParameter('DelayLen').Evaluate = 'off';
set_param(delay, 'DelayLen', ' 16');
set_param(delay, 'DelayLen', '16');
get_param(delay, 'MaskWSVariables');
[lat, ok] = slResolve('DelayLen', [delay '/dly'], 'expression');
assert(ok && ischar(lat) && strcmp(lat, '16'));
baseline_tap_init(tap, slr_params{:});
assert_sync_delay(delay);
assert(~isempty(regexp(get_param(delay, 'MaskVariables'), '(?:^|;)\s*DelayLen\s*=\s*@', 'once')));
assert_double_parameter([delay '/dly'], 'latency', 16);
assert(strcmp(strtrim(get_param(delay, 'MaskInitialization')), ...
    strtrim(get_param('casper_library_delays/delay_slr', 'MaskInitialization'))));
assert_wires(tap, {'a_del/1', 'delay/1'; 'delay/1', 'Delay3/1'});
assert_wires(delay, {'din/1', 'dly/1'; 'dly/1', 'dout/1'});

auto = [model '/r10_auto'];
add_block('casper_library_correlator/auto_tap', auto);
auto_slr = {'n_ants', 4, 'n_bits', 4, 'acc_len', 16, 'add_latency', 1, ...
    'mult_latency', 2, 'bram_latency', 2, 'mult_type', 1, 'use_bram_delay', 0};
auto_tap_init(auto, auto_slr{:});
auto_delay = [auto '/delay'];
set_param(auto_delay, 'MaskInitialization', '');
am = Simulink.Mask.get(auto_delay);
am.getParameter('DelayLen').Evaluate = 'off';
set_param(auto_delay, 'DelayLen', ' 30');
set_param(auto_delay, 'DelayLen', '30');
get_param(auto_delay, 'MaskWSVariables');
[alat, aok] = slResolve('DelayLen', [auto_delay '/dly'], 'expression');
assert(aok && ischar(alat) && strcmp(alat, '30'));
auto_tap_init(auto, auto_slr{:});
assert_sync_delay(auto_delay);
assert(~isempty(regexp(get_param(auto_delay, 'MaskVariables'), '(?:^|;)\s*DelayLen\s*=\s*@', 'once')));
assert_double_parameter([auto_delay '/dly'], 'latency', 30);
assert_wires(auto, {'a_loop/1', 'delay/1'; 'delay/1', 'a_end_out/1'});
assert_wires(auto_delay, {'din/1', 'dly/1'; 'dly/1', 'dout/1'});

auto_delay_wires = {'a_loop/1', 'delay/1'; 'delay/1', 'a_end_out/1'};
check_slr_placeholder(tap, @() baseline_tap_init(tap, slr_params{:}), delay_wires, 16, false);
check_slr_placeholder(tap, @() baseline_tap_init(tap, 'acc_len', 17, slr_params{:}), delay_wires, 17, true);
check_slr_placeholder(auto, @() auto_tap_init(auto, 'acc_len', 17, auto_slr{:}), auto_delay_wires, 32, true);
baseline_tap_init(tap, slr_params{:});
auto_tap_init(auto, auto_slr{:});
check_enabled_delay(auto, @() auto_tap_init(auto, auto_slr{:}), ...
    auto_delay_wires);

% P1 #3: commented managed blocks must invalidate cache and be uncommented on same-key call.
auto_cache = get_param(auto, 'UserData');
set_param([auto '/sync_delay'], 'Commented', 'on');
assert(strcmp(get_param([auto '/sync_delay'], 'Commented'), 'on') && isequal(get_param(auto, 'UserData'), auto_cache));
auto_tap_init(auto, auto_slr{:});
assert(strcmp(get_param([auto '/sync_delay'], 'Commented'), 'off'));
check_sync_delay_repair(auto, @() auto_tap_init(auto, auto_slr{:}));

tap_cache = get_param(tap, 'UserData');
set_param([tap '/Constant'], 'Commented', 'on');
assert(strcmp(get_param([tap '/Constant'], 'Commented'), 'on') && isequal(get_param(tap, 'UserData'), tap_cache));
baseline_tap_init(tap, slr_params{:});
assert(strcmp(get_param([tap '/Constant'], 'Commented'), 'off'));

vacc = [model '/r10_vacc'];
add_block('casper_library_accumulators/simple_bram_vacc', vacc, ...
    'vec_len', '8', 'arith_type', 'Signed', 'n_bits', '32', 'bin_pt', '16');
vacc_params = {'vec_len', 8, 'arith_type', 'Signed', 'n_bits', 32, 'bin_pt', 16};
simple_bram_vacc_init(vacc, vacc_params{:});
vacc_cache = get_param(vacc, 'UserData');
set_param([vacc '/Adder'], 'Commented', 'on');
assert(strcmp(get_param([vacc '/Adder'], 'Commented'), 'on') && isequal(get_param(vacc, 'UserData'), vacc_cache));
simple_bram_vacc_init(vacc, vacc_params{:});
assert(strcmp(get_param([vacc '/Adder'], 'Commented'), 'off'));
check_accumulator_format(vacc, 32, 16);
check_vacc_numeric_binding(vacc, @() simple_bram_vacc_init(vacc, vacc_params{:}));

% P1 #4: modern baseline_tap and auto_tap resize with unlinked dual_pol_cmac must keep all CMAC wires.
tap_cmac = [tap '/dual_pol_cmac'];
set_param(tap_cmac, 'LinkStatus', 'none');
assert(strcmp(get_param(tap_cmac, 'StaticLinkStatus'), 'none'));
baseline_tap_init(tap, 'n_ants', 4, 'ant_sep', 1, 'n_bits', 4, 'acc_len', 32, ...
    'add_latency', 1, 'mult_latency', 2, 'bram_latency', 2, 'mult_type', 1, 'use_bram_delay', 0);
assert(strcmp(get_param(tap_cmac, 'StaticLinkStatus'), 'inactive'));
assert(strcmp(get_param(tap_cmac, 'acc_len'), '32'));
assert_wires(tap, {'Delay3/1', 'dual_pol_cmac/1'; 'Mux/1', 'dual_pol_cmac/2'; ...
    'acc_in/1', 'dual_pol_cmac/3'; 'Delay1/1', 'dual_pol_cmac/4'; ...
    'valid_in/1', 'dual_pol_cmac/5'; 'dual_pol_cmac/1', 'acc_out/1'; ...
    'dual_pol_cmac/2', 'valid_out/1'; 'Delay3/1', 'a_del_out/1'; 'Delay1/1', 'rst_out/1'});

auto_cmac = [auto '/dual_pol_cmac'];
set_param(auto_cmac, 'LinkStatus', 'none');
assert(strcmp(get_param(auto_cmac, 'StaticLinkStatus'), 'none'));
auto_tap_init(auto, 'n_ants', 4, 'n_bits', 4, 'acc_len', 32, 'add_latency', 1, ...
    'mult_latency', 2, 'bram_latency', 2, 'mult_type', 1, 'use_bram_delay', 0);
assert(strcmp(get_param(auto_cmac, 'StaticLinkStatus'), 'inactive'));
assert(strcmp(get_param(auto_cmac, 'acc_len'), '32'));
assert_wires(auto, {'a_del/1', 'dual_pol_cmac/1'; 'a_ndel/1', 'dual_pol_cmac/2'; ...
    'acc_in/1', 'dual_pol_cmac/3'; 'sync_in/1', 'dual_pol_cmac/4'; ...
    'valid_in/1', 'dual_pol_cmac/5'; 'dual_pol_cmac/1', 'acc_out/1'; ...
    'dual_pol_cmac/2', 'valid_out/1'});

% R11 P1 #2: same-key call must replace an unlinked CMAC when casper_force_reuse_block is unset.
tap_resized = {'n_ants', 4, 'ant_sep', 1, 'n_bits', 4, 'acc_len', 32, ...
    'add_latency', 1, 'mult_latency', 2, 'bram_latency', 2, 'mult_type', 1, 'use_bram_delay', 0};
tap_cache = get_param(tap, 'UserData');
set_param(tap_cmac, 'LinkStatus', 'none');
assert(strcmp(get_param(tap_cmac, 'StaticLinkStatus'), 'none') && isequal(get_param(tap, 'UserData'), tap_cache));
baseline_tap_init(tap, tap_resized{:});
assert(strcmp(get_param(tap_cmac, 'StaticLinkStatus'), 'inactive'));
assert_wires(tap, {'Delay3/1', 'dual_pol_cmac/1'; 'Mux/1', 'dual_pol_cmac/2'; ...
    'acc_in/1', 'dual_pol_cmac/3'; 'Delay1/1', 'dual_pol_cmac/4'; ...
    'valid_in/1', 'dual_pol_cmac/5'; 'dual_pol_cmac/1', 'acc_out/1'; ...
    'dual_pol_cmac/2', 'valid_out/1'; 'Delay3/1', 'a_del_out/1'; 'Delay1/1', 'rst_out/1'});

auto_resized = {'n_ants', 4, 'n_bits', 4, 'acc_len', 32, 'add_latency', 1, ...
    'mult_latency', 2, 'bram_latency', 2, 'mult_type', 1, 'use_bram_delay', 0};
auto_cache = get_param(auto, 'UserData');
set_param(auto_cmac, 'LinkStatus', 'none');
assert(strcmp(get_param(auto_cmac, 'StaticLinkStatus'), 'none') && isequal(get_param(auto, 'UserData'), auto_cache));
auto_tap_init(auto, auto_resized{:});
assert(strcmp(get_param(auto_cmac, 'StaticLinkStatus'), 'inactive'));
assert_wires(auto, {'a_del/1', 'dual_pol_cmac/1'; 'a_ndel/1', 'dual_pol_cmac/2'; ...
    'acc_in/1', 'dual_pol_cmac/3'; 'sync_in/1', 'dual_pol_cmac/4'; ...
    'valid_in/1', 'dual_pol_cmac/5'; 'dual_pol_cmac/1', 'acc_out/1'; ...
    'dual_pol_cmac/2', 'valid_out/1'});

check_linked_single_output_cmac(tap, @() baseline_tap_init(tap, tap_resized{:}));
check_linked_single_output_cmac(auto, @() auto_tap_init(auto, auto_resized{:}));
check_tap_reconstruction(tap, @baseline_tap_init, tap_resized, delay_wires, 32, [225 25 270 65]);
check_tap_reconstruction(auto, @auto_tap_init, auto_resized, auto_delay_wires, 62, [405 315 445 355]);
check_modern_v3_placement(tap, @() baseline_tap_init(tap, tap_resized{:}));
check_stock_cmac_numeric_binding(tap, @() baseline_tap_init(tap, tap_resized{:}));
check_stock_cmac_numeric_binding(auto, @() auto_tap_init(auto, auto_resized{:}));

% R11 P1 #4: casper_force_reuse_block preserves compatible masked custom CMACs on resize.
check_force_reuse_cmac(tap, auto);
check_force_reuse_function(tap, auto);

% R11 P1 #3: legacy unmasked CMAC with 5 inputs and 1 output must be replaced before connecting outport 2.
leg = [model '/r11_legacy_1out'];
add_block('casper_library_correlator/baseline_tap', leg);
set_param(leg, 'LinkStatus', 'inactive', 'MaskInitialization', '');
lmask = Simulink.Mask.get(leg);
lmask.delete();
lmask = Simulink.Mask.create(leg);
lmask.Type = 'baseline_tap';
lmask.SelfModifiable = 'on';
lmask.addParameter('Type', 'edit', 'Name', 'ant_sep', 'Value', '1');
lmask.addParameter('Type', 'edit', 'Name', 'use_ded_mult', 'Value', '1');
lmask.addParameter('Type', 'edit', 'Name', 'use_bram_delay', 'Value', '0');
lcmac = [leg '/dual_pol_cmac'];
lwires = {'Delay3/1', 'dual_pol_cmac/1'; 'Mux/1', 'dual_pol_cmac/2'; ...
    'acc_in/1', 'dual_pol_cmac/3'; 'Delay1/1', 'dual_pol_cmac/4'; ...
    'valid_in/1', 'dual_pol_cmac/5'; 'dual_pol_cmac/1', 'acc_out/1'; ...
    'dual_pol_cmac/2', 'valid_out/1'};
for k = 1:size(lwires, 1), delete_line(leg, lwires{k,:}); end
delete_block(lcmac);
add_block('built-in/SubSystem', lcmac);
for k = 1:5, add_block('built-in/Inport', [lcmac '/in' num2str(k)]); end
add_block('built-in/Outport', [lcmac '/out1']);
for k = 1:6, add_line(leg, lwires{k,:}, 'autorouting', 'on'); end
draw_legacy = @() baseline_tap_init(leg, 'ant_sep', 1, 'use_ded_mult', 1, 'use_bram_delay', 0, ...
    'n_ants', 4, 'n_bits', 4, 'acc_len', 16, 'add_latency', 1, 'mult_latency', 2, 'bram_latency', 2);
draw_legacy();
assert(strcmp(get_param(lcmac, 'Mask'), 'on'));
assert(strcmp(get_param(lcmac, 'StaticLinkStatus'), 'inactive'));
assert_wires(leg, lwires);
check_linked_single_output_cmac(leg, draw_legacy);

% Check all child parameters and graph state before any missing-block edits.
for fixture = {tap, auto}
    blk = fixture{1};
    set_param(blk, 'MaskInitialization', '');
    before = snapshot_managed_graph(blk);
    for width = [0 -4]
        if strcmp(blk, tap)
            draw = @() baseline_tap_init(blk, 'n_bits', width, 'ant_sep', 3);
        else
            draw = @() auto_tap_init(blk, 'n_bits', width);
        end
        expect_failure(draw, 'casper:tapBitWidth');
        assert(isequaln(snapshot_managed_graph(blk), before));
    end
end

assert_missing_child_is_atomic(tap, 'Constant', ...
    @() baseline_tap_init(tap, 'ant_sep', 3, tap_resized{:}), 'casper:tapMissingBlock');
assert_missing_child_is_atomic(auto, 'sync_delay', ...
    @() auto_tap_init(auto, 'n_bits', 5, auto_resized{:}), 'casper:tapMissingBlock');
assert_missing_child_is_atomic(vacc, 'Adder', ...
    @() simple_bram_vacc_init(vacc, 'vec_len', 9, 'arith_type', 'Signed', 'n_bits', 32, 'bin_pt', 16), ...
    'casper:vaccGraph');
end

function check_round14_selector_resize(model)
tap = [model '/r14_selector'];
add_block('casper_library_correlator/baseline_tap', tap);
set_param(tap, 'LinkStatus', 'inactive', 'MaskInitialization', '');
params = {'n_ants', 4, 'use_bram_delay', 0};
selector = [tap '/Counter'];
for fault = {'Up', '0'; 'Up', '5'; 'Down', '95'}.'
    baseline_tap_init(tap, 'acc_len', 24, params{:});
    assert_double_parameter(selector, 'cnt_to', 95);
    if strcmp(fault{1}, 'Up')
        set_param(selector, 'start_count', fault{2}, 'cnt_by_val', '5');
    else
        set_param(selector, 'cnt_type', 'Free Running');
        set_param(selector, 'operation', fault{1}, 'start_count', fault{2}, 'cnt_by_val', '5');
    end
    assert_double_parameter(selector, 'cnt_by_val', 5);
    baseline_tap_init(tap, 'acc_len', 16, params{:});
    assert(strcmpi(get_param(selector, 'cnt_type'), 'Count Limited'));
    assert(strcmpi(get_param(selector, 'operation'), 'Up'));
    assert_double_parameter(selector, 'start_count', 0);
    assert_double_parameter(selector, 'cnt_by_val', 1);
    assert_double_parameter(selector, 'cnt_to', 63);
    assert_double_parameter(selector, 'n_bits', 6);
    assert_wires(tap, {'rst/1', 'Counter/1'});
end
end

function check_round14_cmac(model)
previous_force_reuse = evalin('base', 'casper_force_reuse_block');
cleanup = onCleanup(@() assignin('base', 'casper_force_reuse_block', previous_force_reuse));
assignin('base', 'casper_force_reuse_block', false);
params = {'n_ants', 4, 'acc_len', 32, 'mult_type', 2, 'use_bram_delay', 0};
literal_callback = 'custom_length = str2double(regexprep(acc_len, ''[()]'', ''''));';
for type = {'baseline_tap', 'auto_tap'}
    tap = [model '/r14_' type{1}];
    add_block(['casper_library_correlator/' type{1}], tap);
    set_param(tap, 'LinkStatus', 'inactive', 'MaskInitialization', '');
    init = str2func([type{1} '_init']);
    draw = @() init(tap, params{:});
    draw();
    cmac = [tap '/dual_pol_cmac'];
    stock_callback = get_param(cmac, 'MaskInitialization');
    mask = Simulink.Mask.get(cmac);

    % Non-double child values must miss cache and refresh back to double.
    mask.Initialization = '';
    set_param(cmac, 'acc_len', 'uint8(32)');
    value = mask_workspace_value(cmac, 'acc_len');
    assert(isa(value, 'uint8') && isequal(value, uint8(32)));
    mask.Initialization = stock_callback;
    draw();
    assert(strcmp(get_param(cmac, 'acc_len'), '32'));
    value = mask_workspace_value(cmac, 'acc_len');
    assert(isa(value, 'double') && isequal(value, 32));
    assert_double_parameter(cmac, 'acc_len', 32);

    % Even when dialog slResolve returns double(32), a uint8 MaskWSVariables value must fail.
    assignin('base', 'casper_force_reuse_block', true);
    mask.Initialization = 'acc_len = uint8(32);';
    [resolved_val, resolved] = slResolve(get_param(cmac, 'acc_len'), cmac, 'expression');
    assert(resolved && isa(resolved_val, 'double') && isequal(resolved_val, 32));
    value = mask_workspace_value(cmac, 'acc_len');
    assert(isa(value, 'uint8') && isequal(value, uint8(32)));
    expect_failure(draw, 'casper:cmacParameters');
    mask.Initialization = stock_callback;
    % MaskWSVariables still holds stale uint8(32) until draw() refreshes it.
    value = mask_workspace_value(cmac, 'acc_len');
    assert(isa(value, 'uint8') && isequal(value, uint8(32)));
    draw();
    value = mask_workspace_value(cmac, 'acc_len');
    assert(isa(value, 'double') && isequal(value, 32));
    assert(strcmp(mask.getParameter('acc_len').Evaluate, 'on'));
    check_deferred_cmac_ports(tap, cmac, draw);

    handle = get_param(cmac, 'Handle');
    assert(strcmp(get_param(cmac, 'StaticLinkStatus'), 'inactive'));
    ancestor = get_param(cmac, 'AncestorBlock');
    assert(strcmp(ancestor, 'casper_library_correlator/dual_pol_cmac'));
    mask.SelfModifiable = 'on';
    mask.Initialization = '';
    delete_lines(cmac);
    children = get_param(cmac, 'Blocks');
    for k = 1:numel(children)
        path = [cmac '/' strrep(children{k}, '/', '//')];
        if ~ismember(get_param(path, 'BlockType'), {'Inport', 'Outport'})
            delete_block(path);
        end
    end
    add_block('built-in/Constant', [cmac '/text_length'], 'Value', 'custom_length');
    add_line(cmac, 'text_length/1', 'acc_out/1', 'autorouting', 'on');
    add_line(cmac, 'valid_in/1', 'valid_out/1', 'autorouting', 'on');
    numeric_names = {'acc_len', 'n_bits_in', 'bin_pt_in', 'mult_latency', 'add_latency'};
    for name = numeric_names
        mask.getParameter(name{1}).Evaluate = 'off';
    end
    ws_literal_callback = 'custom_length = 32 * strcmp(acc_len, ''32'');';
    mask.Initialization = ws_literal_callback;
    set_param(cmac, 'acc_len', ' 32');
    assert(isequal(mask_workspace_value(cmac, 'custom_length'), 0));
    draw();
    assert(get_param(cmac, 'Handle') == handle && strcmp(get_param(cmac, 'acc_len'), '32'));
    assert(isequal(mask_workspace_value(cmac, 'custom_length'), 32));

    mask.Initialization = literal_callback;
    set_param(cmac, 'acc_len', '16+16');
    assert(isnan(mask_workspace_value(cmac, 'custom_length')));
    draw();
    assert(get_param(cmac, 'Handle') == handle && strcmp(get_param(cmac, 'AncestorBlock'), ancestor));
    assert(strcmp(get_param(cmac, 'MaskInitialization'), literal_callback));
    for name = numeric_names
        assert(strcmp(mask.getParameter(name{1}).Evaluate, 'off'));
    end
    assert(strcmp(mask_workspace_value(cmac, 'acc_len'), '32'));
    assert(isequal(mask_workspace_value(cmac, 'custom_length'), 32));
    assert_wires(tap, tap_cmac_wires(tap));
    check_deferred_cmac_ports(tap, cmac, draw);
    % Even with MaskInitialization cleared, strict mode must replace a customized inactive CMAC.
    set_param([cmac '/text_length'], 'Value', '0');
    mask.Initialization = '';
    assignin('base', 'casper_force_reuse_block', false);
    draw();
    assert(get_param(cmac, 'Handle') ~= handle);
    assert(strcmp(get_param(cmac, 'MaskInitialization'), stock_callback));
    assert_double_parameter(cmac, 'acc_len', 32);
    assert_wires(tap, tap_cmac_wires(tap));
end
end

function check_deferred_cmac_ports(tap, cmac, draw)
mask = Simulink.Mask.get(cmac);
callback = mask.Initialization;
mask.SelfModifiable = 'on';
before = snapshot(tap);
mask.Initialization = [callback newline ...
    'if getSimulinkBlockHandle([gcb ''/Enable'']) == -1, ' ...
    'add_block(''built-in/EnablePort'', [gcb ''/Enable'']); end'];
ports = get_param(cmac, 'PortHandles');
assert(isempty(ports.Enable), 'The CMAC callback must still be pending before the same-key draw.');
expect_failure(draw, 'casper:cmacPorts');
ports = get_param(cmac, 'PortHandles');
assert(isscalar(ports.Enable));
assert(isequal(snapshot(tap), before));
mask.Initialization = callback;
delete_block([cmac '/Enable']);
draw();
assert_wires(tap, tap_cmac_wires(tap));
end

function check_round14_bram(model)
previous_force_reuse = evalin('base', 'casper_force_reuse_block');
cleanup = onCleanup(@() assignin('base', 'casper_force_reuse_block', previous_force_reuse));
tap = [model '/r14_bram'];
add_block('casper_library_correlator/baseline_tap', tap);
set_param(tap, 'LinkStatus', 'inactive', 'MaskInitialization', '');
draw = @() baseline_tap_init(tap, 'n_ants', 4, 'acc_len', 16, 'bram_latency', 2, 'use_bram_delay', 1);
draw();
delay = [tap '/delay'];
set_param(delay, 'MaskInitialization', '');
constant = [delay '/constant'];
wires = {'din/1', 'ram/2'; 'counter/1', 'ram/1'; 'constant/1', 'ram/3'; 'ram/1', 'dout/1'};
assignin('base', 'casper_force_reuse_block', true);

stock = get_param(constant, 'Handle');
set_param(constant, 'gui_display_data_type', 'Fixed-point', 'arith_type', 'Unsigned');
assert(strcmpi(get_param(constant, 'arith_type'), 'Unsigned'));
draw();
assert(get_param(constant, 'Handle') == stock);
assert(strcmpi(get_param(constant, 'arith_type'), 'Boolean'));
assert_double_parameter(constant, 'const', 1);
assert_wires(delay, wires);

for masked = [false true]
    delete_line(delay, 'constant/1', 'ram/3');
    delete_block(constant);
    substitute = add_block('built-in/Constant', constant, 'Value', 'true');
    if masked
        mask = Simulink.Mask.create(substitute);
        mask.addParameter('Type', 'edit', 'Name', 'const', 'Value', '1');
    end
    add_line(delay, 'constant/1', 'ram/3', 'autorouting', 'on');
    before = snapshot(delay);
    draw();
    assert(get_param(constant, 'Handle') == substitute && isequal(snapshot(delay), before));
    set_param(substitute, 'Value', 'false');
    draw();
    assert(get_param(constant, 'Handle') ~= substitute);
    assert_vendor_primitive(constant, 'Constant');
    assert(strcmpi(get_param(constant, 'arith_type'), 'Boolean'));
    assert_double_parameter(constant, 'const', 1);
    assert_wires(delay, wires);
end

% A masked Constant whose local mask variable shadows an enclosing true value must be replaced.
we_var = [model '_r15_we'];
clear_we_var = onCleanup(@() evalin('base', ['clear ' we_var]));
assignin('base', we_var, true);
delete_line(delay, 'constant/1', 'ram/3');
delete_block(constant);
substitute = add_block('built-in/Constant', constant, 'Value', we_var);
mask = Simulink.Mask.create(substitute);
mask.addParameter('Type', 'edit', 'Name', we_var, 'Value', 'false', 'Evaluate', 'on');
add_line(delay, 'constant/1', 'ram/3', 'autorouting', 'on');
draw();
assert(get_param(constant, 'Handle') ~= substitute);
assert_vendor_primitive(constant, 'Constant');
assert(strcmpi(get_param(constant, 'arith_type'), 'Boolean'));
assert_wires(delay, wires);
clear clear_we_var;

% An unmasked Constant whose OutDataTypeStr cannot represent 1 exactly must be replaced.
delete_line(delay, 'constant/1', 'ram/3');
delete_block(constant);
substitute = add_block('built-in/Constant', constant, 'Value', '1', ...
    'OutDataTypeStr', 'fixdt(0,8,-2)');
add_line(delay, 'constant/1', 'ram/3', 'autorouting', 'on');
draw();
assert(get_param(constant, 'Handle') ~= substitute);
assert_vendor_primitive(constant, 'Constant');
assert(strcmpi(get_param(constant, 'arith_type'), 'Boolean'));
assert_wires(delay, wires);

% A masked Constant referencing a dotted or dynamic model-workspace struct field
% matching a local mask parameter name must be preserved, while a line-continued
% local reference or shadowed 'true' must be replaced.
mws = get_param(model, 'ModelWorkspace');
clear_r16_cfg = onCleanup(@() mws.clear('r16_cfg'));
mws.assignin('r16_cfg', struct('const', true));
delete_line(delay, 'constant/1', 'ram/3');
delete_block(constant);
substitute = add_block('built-in/Constant', constant, 'Value', 'r16_cfg.const');
mask = Simulink.Mask.create(substitute);
mask.addParameter('Type', 'edit', 'Name', 'const', 'Value', '1');
add_line(delay, 'constant/1', 'ram/3', 'autorouting', 'on');
before = snapshot(delay);
draw();
assert(get_param(constant, 'Handle') == substitute && isequal(snapshot(delay), before));
set_param(substitute, 'Value', 'r16_cfg.(''const'')');
before = snapshot(delay);
draw();
assert(get_param(constant, 'Handle') == substitute && isequal(snapshot(delay), before));
clear clear_r16_cfg;

% A legitimate model-workspace struct named 'who' and typed hex/binary 1 literals must be preserved.
clear_who_cfg = onCleanup(@() mws.clear('who'));
mws.assignin('who', struct('const', true));
for valid_expr = {'who.const', '0x01u8', '0b1u8'}
    set_param(substitute, 'Value', valid_expr{1});
    before = snapshot(delay);
    draw();
    assert(get_param(constant, 'Handle') == substitute && isequal(snapshot(delay), before));
end
clear clear_who_cfg;

% Native saturating uint8 negation (-(-uint8(1)) == 0) must be rejected and replaced.
mask.addParameter('Type', 'edit', 'Name', 'r19_u', 'Value', 'uint8(1)', 'Evaluate', 'on');
set_param(substitute, 'Value', '-(-r19_u)');
draw();
assert(get_param(constant, 'Handle') ~= substitute);
assert_vendor_primitive(constant, 'Constant');
assert(strcmpi(get_param(constant, 'arith_type'), 'Boolean'));
assert_wires(delay, wires);

% A user object with throwing type-check methods must not abort draw().
obj_dir = tempname;
mkdir(obj_dir);
obj_file = fullfile(obj_dir, 'R19ThrowObj.m');
fid = fopen(obj_file, 'w');
assert(fid ~= -1);
fprintf(fid, ['classdef R19ThrowObj\nmethods\n' ...
    'function tf = isstruct(~), error(''r19:boom'', ''isstruct''); end\n' ...
    'function tf = isnumeric(~), error(''r19:boom'', ''isnumeric''); end\n' ...
    'function tf = isscalar(~), error(''r19:boom'', ''isscalar''); end\n' ...
    'function tf = eq(~, ~), error(''r19:boom'', ''eq''); end\n' ...
    'end\nend\n']);
fclose(fid);
addpath(obj_dir, '-begin');
rehash;
clear_obj_dir = onCleanup(@() cleanup_r19_obj(mws, obj_dir));
mws.assignin('r19_obj', struct('const', true));
for obj_case = {'r19_obj.const', struct('const', true); 'r19_obj', true}.'
    mws.assignin('r19_obj', obj_case{2});
    delete_line(delay, 'constant/1', 'ram/3');
    delete_block(constant);
    substitute = add_block('built-in/Constant', constant, 'Value', obj_case{1});
    mask = Simulink.Mask.create(substitute);
    mask.addParameter('Type', 'edit', 'Name', 'const', 'Value', '1');
    add_line(delay, 'constant/1', 'ram/3', 'autorouting', 'on');
    mws.assignin('r19_obj', R19ThrowObj());
    draw();
    assert(get_param(constant, 'Handle') ~= substitute);
    assert_vendor_primitive(constant, 'Constant');
    assert(strcmpi(get_param(constant, 'arith_type'), 'Boolean'));
    assert_wires(delay, wires);
end
clear clear_obj_dir;

% Workspace-inspecting and bare call nodes must be rejected and replaced.
for probe_expr = {'exist(''r18_mask_only'', ''var'') == 0', ...
        'builtin(''exist'', ''r18_mask_only'', ''var'') == 0', ...
        'builtin(''eq'', 1, 1)'}
    delete_line(delay, 'constant/1', 'ram/3');
    delete_block(constant);
    substitute = add_block('built-in/Constant', constant, 'Value', probe_expr{1});
    mask = Simulink.Mask.create(substitute);
    mask.addParameter('Type', 'edit', 'Name', 'r18_mask_only', 'Value', '1', 'Evaluate', 'on');
    add_line(delay, 'constant/1', 'ram/3', 'autorouting', 'on');
    draw();
    assert(get_param(constant, 'Handle') ~= substitute);
    assert_vendor_primitive(constant, 'Constant');
    assert(strcmpi(get_param(constant, 'arith_type'), 'Boolean'));
    assert_wires(delay, wires);
end

% An unmasked stateful Constant (fread) must be rejected without consuming input.
tmp_bin = [tempname '.bin'];
wfid = fopen(tmp_bin, 'wb');
assert(wfid ~= -1);
fwrite(wfid, uint8([1 0]), 'uint8');
fclose(wfid);
r20_fid = fopen(tmp_bin, 'rb');
assert(r20_fid ~= -1);
clear_r20_fid = onCleanup(@() cleanup_r20_fid(mws, r20_fid, tmp_bin));
mws.assignin('r20_fid', r20_fid);
delete_line(delay, 'constant/1', 'ram/3');
delete_block(constant);
substitute = add_block('built-in/Constant', constant, 'Value', 'fread(r20_fid, 1, ''uint8'')');
add_line(delay, 'constant/1', 'ram/3', 'autorouting', 'on');
frewind(r20_fid);
assert(ftell(r20_fid) == 0);
draw();
assert(ftell(r20_fid) == 0);
assert(get_param(constant, 'Handle') ~= substitute);
assert_vendor_primitive(constant, 'Constant');
assert(strcmpi(get_param(constant, 'arith_type'), 'Boolean'));
assert_wires(delay, wires);
clear clear_r20_fid;

% Deeply chained struct access under a low RecursionLimit must not abort draw().
deep_cfg = struct('f', true);
for depth_k = 1:79
    deep_cfg = struct('f', deep_cfg);
end
clear_deep_cfg = onCleanup(@() mws.clear('r20_cfg'));
mws.assignin('r20_cfg', deep_cfg);
delete_line(delay, 'constant/1', 'ram/3');
delete_block(constant);
deep_expr = ['r20_cfg' repmat('.f', 1, 80)];
substitute = add_block('built-in/Constant', constant, 'Value', deep_expr);
mask = Simulink.Mask.create(substitute);
mask.addParameter('Type', 'edit', 'Name', 'const', 'Value', '1');
add_line(delay, 'constant/1', 'ram/3', 'autorouting', 'on');
prev_rec = get(0, 'RecursionLimit');
restore_rec = onCleanup(@() set(0, 'RecursionLimit', prev_rec));
set(0, 'RecursionLimit', 64);
before = snapshot(delay);
draw();
assert(get_param(constant, 'Handle') == substitute && isequal(snapshot(delay), before));
clear restore_rec;
clear clear_deep_cfg;

clear_cont_we = onCleanup(@() mws.clear('r17_we'));
mws.assignin('r17_we', true);
delete_line(delay, 'constant/1', 'ram/3');
delete_block(constant);
substitute = add_block('built-in/Constant', constant, 'Value', sprintf('0 + ...\nr17_we'));
mask = Simulink.Mask.create(substitute);
mask.addParameter('Type', 'edit', 'Name', 'r17_we', 'Value', 'false', 'Evaluate', 'on');
add_line(delay, 'constant/1', 'ram/3', 'autorouting', 'on');
draw();
assert(get_param(constant, 'Handle') ~= substitute);
assert_vendor_primitive(constant, 'Constant');
assert(strcmpi(get_param(constant, 'arith_type'), 'Boolean'));
assert_wires(delay, wires);
clear clear_cont_we;

clear_shadow_true = onCleanup(@() mws.clear('true'));
mws.assignin('true', logical(0));
delete_line(delay, 'constant/1', 'ram/3');
delete_block(constant);
substitute = add_block('built-in/Constant', constant, 'Value', 'true');
mask = Simulink.Mask.create(substitute);
mask.addParameter('Type', 'edit', 'Name', 'const', 'Value', '1');
add_line(delay, 'constant/1', 'ram/3', 'autorouting', 'on');
draw();
assert(get_param(constant, 'Handle') ~= substitute);
assert_vendor_primitive(constant, 'Constant');
assert(strcmpi(get_param(constant, 'arith_type'), 'Boolean'));
assert_wires(delay, wires);
clear clear_shadow_true;

counter = [delay '/counter'];
delete_line(delay, 'counter/1', 'ram/1');
delete_block(counter);
substitute = add_resetless_counter(counter, 'off');
add_line(delay, 'counter/1', 'ram/1', 'autorouting', 'on');
set_param(counter, 'cnt_to', '12');
draw();
assert(get_param(counter, 'Handle') == substitute);
assert_double_parameter(counter, 'cnt_to', 13);
assert_wires(delay, wires);
set_param(counter, 'cnt_to', '(DelayLen - bram_latency - 1)');
before = snapshot(delay);
draw();
assert(isequal(snapshot(delay), before));
assert(strcmp(get_param(counter, 'cnt_to'), '(DelayLen - bram_latency - 1)'));

mask = Simulink.Mask.get(counter);
mask.SelfModifiable = 'on';
before = snapshot_lines(delay);
parent_before = snapshot(tap);
mask.Initialization = ['if getSimulinkBlockHandle([gcb ''/Enable'']) == -1, ' ...
    'add_block(''built-in/EnablePort'', [gcb ''/Enable'']); end'];
expect_failure(draw, 'casper:bramCounterPorts');
assert(get_param(counter, 'Handle') == substitute && isequal(snapshot_lines(delay), before));
assert(isequal(snapshot(tap), parent_before));
assert_wires(delay, wires);

delay = [model '/r14_async_bram'];
add_block('casper_library_delays/delay_bram', delay);
set_param(delay, 'LinkStatus', 'inactive', 'MaskInitialization', '', ...
    'DelayLen', '16', 'bram_latency', '2', 'async', 'off');
counter = [delay '/counter'];
if getSimulinkBlockHandle(counter) ~= -1, delete_block(counter); end
substitute = add_resetless_counter(counter, 'off');
cmask = Simulink.Mask.get(counter);
cmask.SelfModifiable = 'on';
cmask.Initialization = [ ...
    'addr = [gcb ''/address'']; en_blk = [gcb ''/enable'']; ' ...
    'if strcmp(en, ''on''), ' ...
    'set_param(addr, ''en'', ''on''); ' ...
    'if getSimulinkBlockHandle(en_blk) == -1, ' ...
    'add_block(''built-in/Inport'', en_blk, ''Port'', ''1''); ' ...
    'add_line(gcb, ''enable/1'', ''address/1'', ''autorouting'', ''on''); ' ...
    'end; ' ...
    'else, ' ...
    'if getSimulinkBlockHandle(en_blk) ~= -1, ' ...
    'try, delete_line(gcb, ''enable/1'', ''address/1''); catch, end; ' ...
    'delete_block(en_blk); ' ...
    'end; ' ...
    'set_param(addr, ''en'', ''off''); ' ...
    'end'];
set_param(delay, 'UserData', []);
get_param(delay, 'MaskWSVariables');
delay_bram_init(delay, 'DelayLen', 16, 'bram_latency', 2, 'async', 'off');
assert(get_param(counter, 'Handle') == substitute);
assert_wires(delay, wires);
% Transition the same resetless custom counter off -> on -> off.
set_param(delay, 'async', 'on');
delay_bram_init(delay, 'DelayLen', 16, 'bram_latency', 2, 'async', 'on');
assert(get_param(counter, 'Handle') == substitute);
assert_wires(delay, {'en/1', 'counter/1'; 'counter/1', 'ram/1'; 'din/1', 'ram/2'; ...
    'en/1', 'ram/3'; 'en/1', 'ram/4'; 'ram/1', 'd1/1'; 'en/1', 'd1/2'; 'd1/1', 'dout/1'});
set_param(delay, 'async', 'off');
delay_bram_init(delay, 'DelayLen', 16, 'bram_latency', 2, 'async', 'off');
assert(get_param(counter, 'Handle') == substitute);
assert_wires(delay, wires);
end

function handle = add_resetless_counter(counter, async)
handle = add_block('built-in/SubSystem', counter);
add_block('built-in/Outport', [counter '/count'], 'Port', '1');
add_block('xbsIndex_r4/Counter', [counter '/address'], 'cnt_type', 'Count Limited', 'operation', 'Up', ...
    'n_bits', '4', 'cnt_to', '13', 'start_count', '0', 'cnt_by_val', '1', 'en', async, 'rst', 'off');
add_line(counter, 'address/1', 'count/1', 'autorouting', 'on');
if strcmp(async, 'on')
    add_block('built-in/Inport', [counter '/enable'], 'Port', '1');
    add_line(counter, 'enable/1', 'address/1', 'autorouting', 'on');
end
mask = Simulink.Mask.create(counter);
for arg = {'cnt_type', 'Count Limited'; 'operation', 'Up'; 'en', async; ...
        'use_behavioral_HDL', 'on'; 'use_rpm', 'off'; 'implementation', 'Fabric'}.'
    mask.addParameter('Type', 'edit', 'Name', arg{1}, 'Value', arg{2}, 'Evaluate', 'off');
end
for arg = {'cnt_to', '13'; 'n_bits', '4'; 'bin_pt', '0'; 'start_count', '0'; 'cnt_by_val', '1'}.'
    mask.addParameter('Type', 'edit', 'Name', arg{1}, 'Value', arg{2}, 'Evaluate', 'on');
end
end

function check_linked_single_output_cmac(tap, draw)
callback = get_param(tap, 'MaskInitialization');
set_param(tap, 'MaskInitialization', '');
cmac = [tap '/dual_pol_cmac'];
set_param(cmac, 'LinkStatus', 'inactive', 'MaskInitialization', '');
old_handle = get_param(cmac, 'Handle');
cache = get_param(tap, 'UserData');
delete_line(tap, 'dual_pol_cmac/2', 'valid_out/1');
delete_block([cmac '/valid_out']);
ports = get_param(cmac, 'PortHandles');
assert(numel(ports.Inport) == 5 && numel(ports.Outport) == 1);
assert(strcmp(get_param(cmac, 'StaticLinkStatus'), 'inactive'));
assert(endsWith(get_param(cmac, 'AncestorBlock'), '/dual_pol_cmac'));
assert(isequal(get_param(tap, 'UserData'), cache));
draw();
assert(get_param(cmac, 'Handle') ~= old_handle);
ports = get_param(cmac, 'PortHandles');
assert(numel(ports.Inport) == 5 && numel(ports.Outport) == 2);
assert_wires(tap, tap_cmac_wires(tap));
set_param(tap, 'MaskInitialization', callback);
draw();
end

function check_tap_reconstruction(tap, init, params, delay_wires, delay_len, position)
callback = get_param(tap, 'MaskInitialization');
set_param(tap, 'MaskInitialization', '');
delay = [tap '/delay'];
cmac = [tap '/dual_pol_cmac'];
wires = tap_cmac_wires(tap);
for bram = [1 0]
    draw = @() init(tap, 'use_bram_delay', bram, params{:});
    draw();
    cache = get_param(tap, 'UserData');
    delete_block(delay);
    assert(getSimulinkBlockHandle(delay) == -1 && isequal(get_param(tap, 'UserData'), cache));
    draw();
    assert(isequal(get_param(delay, 'Position'), position));
    assert_sync_delay(delay);
    assert_double_parameter(delay, 'DelayLen', delay_len);
    assert_wires(tap, delay_wires);
    if bram
        assert(strcmp(get_param(delay, 'MaskType'), 'delay_bram'));
        assert_double_parameter(delay, 'bram_latency', 2);
        assert_double_parameter([delay '/counter'], 'cnt_to', delay_len - 3);
        assert_wires(delay, {'din/1', 'ram/2'; 'counter/1', 'ram/1'; 'constant/1', 'ram/3'; 'ram/1', 'dout/1'});
    else
        assert(strcmp(get_param(delay, 'MaskType'), 'delay_slr'));
        assert_double_parameter([delay '/dly'], 'latency', delay_len);
        assert_wires(delay, {'din/1', 'dly/1'; 'dly/1', 'dout/1'});
    end
end
cache = get_param(tap, 'UserData');
delete_block(cmac);
assert(getSimulinkBlockHandle(cmac) == -1 && isequal(get_param(tap, 'UserData'), cache));
init(tap, params{:});
assert(isequal(get_param(cmac, 'Position'), [405 98 480 172]));
assert(strcmp(get_param(cmac, 'StaticLinkStatus'), 'inactive'));
ports = get_param(cmac, 'PortHandles');
assert(numel(ports.Inport) == 5 && numel(ports.Outport) == 2);
for field = {'Enable', 'Trigger', 'Ifaction', 'IfAction', 'Action', 'Reset', 'State'}
    assert(~isfield(ports, field{1}) || isempty(ports.(field{1})));
end
for expected = {'acc_len', 32; 'mult_latency', 2; 'add_latency', 1; 'n_bits_in', 4; 'bin_pt_in', 3}.'
    assert_double_parameter(cmac, expected{1}, expected{2});
end
assert(strcmp(get_param(cmac, 'multiplier_implementation'), 'embedded multiplier core'));
assert_wires(tap, [delay_wires; wires]);
set_param(tap, 'MaskInitialization', callback);
init(tap, params{:});
end

function check_modern_v3_placement(tap, draw)
cmac = [tap '/dual_pol_cmac'];
wires = tap_cmac_wires(tap);
for k = 1:size(wires, 1), delete_line(tap, wires{k,:}); end
set_param(cmac, 'LinkStatus', 'none', 'Position', [700 400 775 474]);
position = get_param(cmac, 'Position');
cache = get_param(tap, 'UserData');
cache.parameters.block_version = 3;
args = namedargs2cell(cache.parameters);
save_state(tap, args{:});
draw();
assert(isequal(get_param(cmac, 'Position'), position));
assert_wires(tap, wires);
end

function check_stock_cmac_numeric_binding(tap, draw)
cmac = [tap '/dual_pol_cmac'];
assert(strcmp(get_param(cmac, 'StaticLinkStatus'), 'inactive'));
check_tap_numeric_binding(tap, cmac, 'acc_len', 32, draw);
assert_wires(tap, tap_cmac_wires(tap));
end

function check_sync_delay_repair(tap, draw)
delay = [tap '/sync_delay'];
edges = {'sync_in/1', 'sync_delay/1'; 'sync_delay/1', 'sync_out/1'};
fanout = {'sync_in/1', 'dual_pol_cmac/4'; 'sync_in/1', 'rst_out/1'};
cache = get_param(tap, 'UserData');
for k = 1:size(edges, 1)
    delete_line(tap, edges{k,:});
    assert_input_open(tap, edges{k,2});
    assert(strcmp(get_param(delay, 'DelayLen'), '23'));
    assert(isequal(get_param(tap, 'UserData'), cache));
    draw();
    assert_wires(tap, [edges; fanout]);
end
set_param(delay, 'LinkStatus', 'inactive');
check_tap_numeric_binding(tap, delay, 'DelayLen', 23, draw);
assert_wires(tap, [edges; fanout]);
end

function check_tap_numeric_binding(tap, child, name, expected, draw)
callback = get_param(child, 'MaskInitialization');
mask = Simulink.Mask.get(child);
expr = get_param(child, name);
cache = get_param(tap, 'UserData');
for reverse = [false true]
    mask.Initialization = '';
    mask.getParameter(name).Evaluate = 'off';
    set_param(child, name, [' ' expr]);
    set_param(child, name, expr);
    assert(strcmp(get_param(child, name), expr) && strcmp(mask_workspace_value(child, name), expr));
    if reverse
        mask.getParameter(name).Evaluate = 'on';
        value = mask_workspace_value(child, name);
        assert((ischar(value) || isstring(value)) && strcmp(value, expr));
        assert(strcmp(get_param(child, name), expr));
    end
    mask.Initialization = callback;
    assert(isequal(get_param(tap, 'UserData'), cache));
    draw();
    assert(strcmp(mask.getParameter(name).Evaluate, 'on'));
    assert(isequal(mask_workspace_value(child, name), expected));
end
end

function check_bram_hardware(tap, draw)
delay = [tap '/delay'];
callback = get_param(delay, 'MaskInitialization');
set_param(delay, 'MaskInitialization', '');
counter = [delay '/counter'];
constant = [delay '/constant'];
ram = [delay '/ram'];
wires = {'din/1', 'ram/2'; 'counter/1', 'ram/1'; 'constant/1', 'ram/3'; 'ram/1', 'dout/1'};
cache = get_param(tap, 'UserData');

set_param(counter, 'rst', 'on');
add_line(delay, 'constant/1', 'counter/1', 'autorouting', 'on');
assert_wires(delay, [wires; {'constant/1', 'counter/1'}]);
assert(isequal(get_param(tap, 'UserData'), cache));
draw();
ports = get_param(counter, 'PortHandles');
assert(strcmpi(get_param(counter, 'rst'), 'off') && isempty(ports.Inport));
assert_wires(delay, wires);

delete_line(delay, 'constant/1', 'ram/3');
delete_block(constant);
fake = add_block('built-in/Constant', constant, 'Value', 'false');
mask = Simulink.Mask.create(fake);
mask.addParameter('Type', 'edit', 'Name', 'const', 'Value', '1');
add_line(delay, 'constant/1', 'ram/3', 'autorouting', 'on');
assert(strcmp(get_param(fake, 'Value'), 'false') && strcmp(get_param(fake, 'const'), '1'));
assert_wires(delay, wires);
assert(isequal(get_param(tap, 'UserData'), cache));
draw();
assert(get_param(constant, 'Handle') ~= fake);
assert_vendor_primitive(constant, 'Constant');
assert(strcmpi(get_param(constant, 'arith_type'), 'Boolean'));
assert_double_parameter(constant, 'const', 1);
assert_wires(delay, wires);

set_param(ram, 'distributed_mem', distributed_memory_option(ram));
assert(~strcmpi(get_param(ram, 'distributed_mem'), 'Block RAM'));
assert_wires(delay, wires);
assert(isequal(get_param(tap, 'UserData'), cache));
draw();
assert(strcmpi(get_param(ram, 'distributed_mem'), 'Block RAM'));
assert_wires(delay, wires);
set_param(delay, 'MaskInitialization', callback);
end

function option = distributed_memory_option(ram)
options = {};
dialog = get_param(ram, 'DialogParameters');
if isfield(dialog, 'distributed_mem') && isfield(dialog.distributed_mem, 'Enum')
    options = dialog.distributed_mem.Enum;
end
if isempty(options)
    mask = Simulink.Mask.get(ram);
    if ~isempty(mask)
        parameter = mask.getParameter('distributed_mem');
        if ~isempty(parameter), options = parameter.TypeOptions; end
    end
end
options = cellstr(string(options));
match = find(contains(options, 'distributed', 'IgnoreCase', true), 1);
option = 'Distributed memory';
if ~isempty(match), option = options{match}; end
end

function check_slr_placeholder(tap, draw, delay_wires, expected, force_reuse)
delay = [tap '/delay'];
dly = [delay '/dly'];
callback = get_param(delay, 'MaskInitialization');
if force_reuse
    assert(strcmp(strtrim(callback), ...
        strtrim(get_param('casper_library_delays/delay_slr', 'MaskInitialization'))));
    assignin('base', 'casper_force_reuse_block', true);
    cleanup = onCleanup(@() assignin('base', 'casper_force_reuse_block', false));
else
    set_param(delay, 'MaskInitialization', '');
end
cache = get_param(tap, 'UserData');
internal_wires = {'din/1', 'dly/1'; 'dly/1', 'dout/1'};
for k = 1:size(internal_wires, 1), delete_line(delay, internal_wires{k,:}); end
delete_block(dly);
add_block('built-in/Gain', dly, 'Gain', '1');
mask = Simulink.Mask.create(dly);
mask.addParameter('Type', 'edit', 'Name', 'en', 'Evaluate', 'off', 'Value', 'off');
mask.addParameter('Type', 'edit', 'Name', 'latency', 'Evaluate', 'on', 'Value', get_param(delay, 'DelayLen'));
assert(~isfield(get_param(dly, 'DialogParameters'), 'reg_retiming'));
for k = 1:size(internal_wires, 1), add_line(delay, internal_wires{k,:}, 'autorouting', 'on'); end
assert_wires(delay, internal_wires);
assert_wires(tap, delay_wires);
assert(isequal(get_param(tap, 'UserData'), cache));
draw();
assert_vendor_primitive(dly, 'Delay');
assert_double_parameter(dly, 'latency', expected);
assert_wires(delay, internal_wires);
assert_wires(tap, delay_wires);
if force_reuse
    assert(strcmp(get_param(delay, 'MaskInitialization'), callback));
else
    set_param(delay, 'MaskInitialization', callback);
end
end

function assert_vendor_primitive(block, primitive)
kind = get_param(block, 'BlockType');
if strcmp(kind, 'Reference')
    links = {get_param(block, 'SourceBlock')};
else
    assert(strcmp(kind, 'S-Function') && strcmp(get_param(block, 'FunctionName'), 'sysgen'));
    links = {get_param(block, 'ReferenceBlock'), get_param(block, 'AncestorBlock')};
end
assert(any(~cellfun(@isempty, regexpi(links, ['^(xbsIndex_r4|xbsBasic_r4|hdlIndex|hdlBasic)/' primitive '$']))));
end

function check_enabled_delay(tap, draw, delay_wires)
delay = [tap '/delay'];
set_param(delay, 'MaskInitialization', '');
cache = get_param(tap, 'UserData');
old_handle = get_param(delay, 'Handle');
add_block('built-in/EnablePort', [delay '/Enable']);
hold_low = [tap '/hold_delay_low'];
add_block('built-in/Constant', hold_low, 'Value', '0');
source_ports = get_param(hold_low, 'PortHandles');
ports = get_param(delay, 'PortHandles');
assert(isscalar(ports.Inport) && isscalar(ports.Outport) && isscalar(ports.Enable));
add_line(tap, source_ports.Outport, ports.Enable, 'autorouting', 'on');
assert_wires(tap, delay_wires);
assert(isequal(get_param(tap, 'UserData'), cache));
draw();
assert(get_param(delay, 'Handle') ~= old_handle);
assert_sync_delay(delay);
assert(get_param(source_ports.Outport, 'Line') == -1);
delete_block(hold_low);
assert_wires(tap, delay_wires);
end

function check_vacc_numeric_binding(vacc, draw)
for fixture = {'pulse_ext', 'pulse_len', 'double(vec_len)', 8; ...
               'delay_bram', 'DelayLen', 'double(vec_len) - 2', 6}.'
    block = [vacc '/' fixture{1}];
    name = fixture{2};
    expr = fixture{3};
    callback = get_param(block, 'MaskInitialization');
    set_param(block, 'MaskInitialization', '');
    mask = Simulink.Mask.get(block);
    cache = get_param(vacc, 'UserData');
    for reverse = [false true]
        mask.getParameter(name).Evaluate = 'off';
        set_param(block, name, [' ' expr]);
        set_param(block, name, expr);
        assert(strcmp(mask_workspace_value(block, name), expr));
        if reverse
            mask.getParameter(name).Evaluate = 'on';
            value = mask_workspace_value(block, name);
            assert((ischar(value) || isstring(value)) && strcmp(value, expr));
            assert(strcmp(get_param(block, name), expr));
        end
        draw();
        assert(isequal(get_param(vacc, 'UserData'), cache));
        assert(strcmp(mask.getParameter(name).Evaluate, 'on'));
        assert(isequal(mask_workspace_value(block, name), fixture{4}));
    end
    set_param(block, 'MaskInitialization', callback);
end
end

function assert_missing_child_is_atomic(blk, name, draw, diagnostic)
set_param(blk, 'MaskInitialization', '');
delete_block([blk '/' name]);
before = snapshot_managed_graph(blk);
expect_failure(draw, diagnostic);
assert(isequaln(snapshot_managed_graph(blk), before));
end

function drawing = snapshot_managed_graph(blk)
drawing = {snapshot(blk), snapshot_children(blk, false), get_mask_params(blk), ...
    get_param(blk, 'StaticLinkStatus'), get_param(blk, 'AttributesFormatString')};
end

function drawing = snapshot_children(blk, nested)
children = sort(get_param(blk, 'Blocks'));
drawing = {children, snapshot_lines(blk)};
for k = 1:numel(children)
    child = [blk '/' strrep(children{k}, '/', '//')];
    fields = {'Handle', 'Position', 'PortHandles', 'PortConnectivity', 'UserData', 'Commented', ...
        'MaskInitialization', 'MaskVariables', 'MaskNames', 'MaskValues', 'StaticLinkStatus', ...
        'ReferenceBlock', 'AncestorBlock'};
    if nested || strcmp(get_param(child, 'Mask'), 'off')
        dialog = get_param(child, 'DialogParameters');
        if ~isempty(dialog)
            names = fieldnames(dialog);
            readable = cellfun(@(name) ~isfield(dialog.(name), 'Attributes') || ...
                ~any(strcmp('write-only', dialog.(name).Attributes)), names);
            fields = union(fields, names(readable));
        end
    end
    values = cellfun(@(field) get_param(child, field), fields, 'UniformOutput', false);
    drawing{end+1} = {fields, values};
    if ~nested && ismember(children{k}, {'delay', 'dual_pol_cmac', 'sync_delay', 'delay_bram', 'pulse_ext'}) && ...
            strcmp(get_param(child, 'BlockType'), 'SubSystem')
        drawing{end+1} = snapshot_children(child, true);
    end
end
end

function check_force_reuse_cmac(tap, auto)
had_var = evalin('base', 'exist(''casper_force_reuse_block'', ''var'')') ~= 0;
if had_var
    prev_val = evalin('base', 'casper_force_reuse_block');
    cleanup = onCleanup(@() assignin('base', 'casper_force_reuse_block', prev_val));
else
    cleanup = onCleanup(@() evalin('base', 'clear casper_force_reuse_block'));
end
assignin('base', 'casper_force_reuse_block', 1);
tap_cmac = [tap '/dual_pol_cmac'];
set_param(tap_cmac, 'LinkStatus', 'none');
tap_cmac_h = get_param(tap_cmac, 'Handle');
baseline_tap_init(tap, 'n_ants', 4, 'ant_sep', 1, 'n_bits', 4, 'acc_len', 16, ...
    'add_latency', 1, 'mult_latency', 2, 'bram_latency', 2, 'mult_type', 2, 'use_bram_delay', 0);
assert(get_param(tap_cmac, 'Handle') == tap_cmac_h);
assert(strcmp(get_param(tap_cmac, 'StaticLinkStatus'), 'none'));
assert(strcmp(get_param(tap_cmac, 'acc_len'), '16'));
assert(strcmp(get_param(tap_cmac, 'multiplier_implementation'), 'standard core'));
assert_wires(tap, {'Delay3/1', 'dual_pol_cmac/1'; 'Mux/1', 'dual_pol_cmac/2'; ...
    'acc_in/1', 'dual_pol_cmac/3'; 'Delay1/1', 'dual_pol_cmac/4'; ...
    'valid_in/1', 'dual_pol_cmac/5'; 'dual_pol_cmac/1', 'acc_out/1'; ...
    'dual_pol_cmac/2', 'valid_out/1'});

auto_cmac = [auto '/dual_pol_cmac'];
set_param(auto_cmac, 'LinkStatus', 'none');
auto_cmac_h = get_param(auto_cmac, 'Handle');
auto_tap_init(auto, 'n_ants', 4, 'n_bits', 4, 'acc_len', 16, 'add_latency', 1, ...
    'mult_latency', 2, 'bram_latency', 2, 'mult_type', 2, 'use_bram_delay', 0);
assert(get_param(auto_cmac, 'Handle') == auto_cmac_h);
assert(strcmp(get_param(auto_cmac, 'StaticLinkStatus'), 'none'));
assert(strcmp(get_param(auto_cmac, 'acc_len'), '16'));
assert(strcmp(get_param(auto_cmac, 'multiplier_implementation'), 'standard core'));
assert_wires(auto, {'a_del/1', 'dual_pol_cmac/1'; 'a_ndel/1', 'dual_pol_cmac/2'; ...
    'acc_in/1', 'dual_pol_cmac/3'; 'sync_in/1', 'dual_pol_cmac/4'; ...
    'valid_in/1', 'dual_pol_cmac/5'; 'dual_pol_cmac/1', 'acc_out/1'; ...
    'dual_pol_cmac/2', 'valid_out/1'});
clear cleanup;
end

function check_force_reuse_function(tap, auto)
folder = tempname;
mkdir(folder);
lib = [bdroot(tap) '_force_reuse'];
provider = fullfile(folder, 'casper_force_reuse_block.m');
cwd = pwd;
cleanup = onCleanup(@() remove_force_reuse_function(folder, lib, cwd));
write_force_reuse_function(provider, 'enabled = true;');
addpath(folder, '-begin');
if ~strcmp(which('casper_force_reuse_block'), provider), cd(folder); end
evalin('base', 'clear casper_force_reuse_block');
assert(evalin('base', 'exist(''casper_force_reuse_block'', ''var'')') == 0);
assert(strcmp(which('casper_force_reuse_block'), provider));
assert(evalin('base', 'casper_force_reuse_block'));

new_system(lib, 'Library');
set_param(lib, 'Lock', 'off');
template = [lib '/custom_cmac'];
add_block('built-in/SubSystem', template);
for k = 1:5, add_block('built-in/Inport', [template '/in' num2str(k)], 'Port', num2str(k)); end
add_block('built-in/Outport', [template '/acc_out'], 'Port', '1');
add_block('built-in/Outport', [template '/valid_out'], 'Port', '2');
add_block('built-in/Constant', [template '/text_length'], 'Value', 'custom_length');
add_line(template, 'text_length/1', 'acc_out/1', 'autorouting', 'on');
add_line(template, 'in5/1', 'valid_out/1', 'autorouting', 'on');
mask = Simulink.Mask.create(template);
mask.SelfModifiable = 'on';
% The port check must run the callback even when every numeric field is literal.
mask.addParameter('Type', 'edit', 'Name', 'acc_len', 'Value', '16', 'Evaluate', 'off');
for arg = {'mult_latency', '2'; 'add_latency', '1'; 'n_bits_in', '4'; 'bin_pt_in', '3'}.'
    mask.addParameter('Type', 'edit', 'Name', arg{1}, 'Value', arg{2}, 'Evaluate', 'off');
end
mask.addParameter('Type', 'edit', 'Name', 'multiplier_implementation', ...
    'Value', 'embedded multiplier core', 'Evaluate', 'off');
mask.Initialization = 'custom_length = str2double(regexprep(acc_len, ''[()]'', ''''));';
save_system(lib, fullfile(folder, [lib '.slx']));
for fixture = {tap, auto}
    blk = fixture{1};
    init = str2func([get_param(blk, 'MaskType') '_init']);
    set_param(blk, 'MaskInitialization', '');
    cmac = [blk '/dual_pol_cmac'];
    wires = tap_cmac_wires(blk);
    for k = 1:size(wires, 1), delete_line(blk, wires{k,:}); end
    delete_block(cmac);
    handle = add_block(template, cmac);
    for k = 1:size(wires, 1), add_line(blk, wires{k,:}, 'autorouting', 'on'); end
    params = {'acc_len', 32, 'mult_type', 2, 'use_bram_delay', 0};
    init(blk, params{:});
    assert(get_param(cmac, 'Handle') == handle);
    assert(strcmp(get_param(cmac, 'AncestorBlock'), template));
    assert(strcmp(get_param(cmac, 'acc_len'), '32'));
    mask = Simulink.Mask.get(cmac);
    assert(strcmp(mask.getParameter('acc_len').Evaluate, 'off'));
    assert(strcmp(mask_workspace_value(cmac, 'acc_len'), '32'));
    assert(isequal(mask_workspace_value(cmac, 'custom_length'), 32));
    assert(strcmp(get_param(cmac, 'multiplier_implementation'), 'standard core'));
    assert_wires(blk, wires);
    marker = 'round 14 cache marker';
    set_param(blk, 'AttributesFormatString', marker);
    before = snapshot(blk);
    init(blk, params{:});
    assert(get_param(cmac, 'Handle') == handle && isequal(snapshot(blk), before));
    assert(strcmp(get_param(blk, 'AttributesFormatString'), marker));
    assert(strcmp(get_param(cmac, 'acc_len'), '32'));
    set_param(cmac, 'acc_len', '16+16');
    assert(isnan(mask_workspace_value(cmac, 'custom_length')));
    init(blk, params{:});
    assert(get_param(cmac, 'Handle') == handle && strcmp(get_param(cmac, 'acc_len'), '32'));
    assert(~strcmp(get_param(blk, 'AttributesFormatString'), marker));
    assert(strcmp(mask.getParameter('acc_len').Evaluate, 'off'));
    assert(isequal(mask_workspace_value(cmac, 'custom_length'), 32));
end

write_force_reuse_function(provider, 'error(''casper:testForceReuseProvider'', ''Provider failed.'');');
assert(strcmp(which('casper_force_reuse_block'), provider));
for fixture = {tap, auto}
    blk = fixture{1};
    init = str2func([get_param(blk, 'MaskType') '_init']);
    cmac = [blk '/dual_pol_cmac'];
    handle = get_param(cmac, 'Handle');
    before = snapshot_managed_graph(blk);
    expect_failure(@() init(blk, 'acc_len', 33, params{:}), 'casper:testForceReuseProvider');
    assert(get_param(cmac, 'Handle') == handle);
    assert(isequaln(snapshot_managed_graph(blk), before));
end

assignin('base', 'casper_force_reuse_block', true);
for fixture = {tap, auto}
    blk = fixture{1};
    init = str2func([get_param(blk, 'MaskType') '_init']);
    cmac = [blk '/dual_pol_cmac'];
    check_cmac_multiplier_callback(blk, cmac, @() init(blk, 'mult_type', 0, params{:}));
end
assignin('base', 'casper_force_reuse_block', false);
baseline_tap_init(tap, params{:});
auto_tap_init(auto, params{:});
clear cleanup;
assert(isequal(evalin('base', 'casper_force_reuse_block'), false));
end

function check_cmac_multiplier_callback(tap, cmac, draw)
mask = Simulink.Mask.get(cmac);
callback = mask.Initialization;
cache = get_param(tap, 'UserData');
mask.SelfModifiable = 'on';
mask.Initialization = [callback newline 'if strcmp(multiplier_implementation, ''behavioral HDL'') && ' ...
    'getSimulinkBlockHandle([gcb ''/Enable'']) == -1, ' ...
    'add_block(''built-in/EnablePort'', [gcb ''/Enable'']); end'];
ports = get_param(cmac, 'PortHandles');
assert(numel(ports.Inport) == 5 && numel(ports.Outport) == 2 && isempty(ports.Enable));
expect_failure(draw, 'casper:cmacPorts');
ports = get_param(cmac, 'PortHandles');
assert(isscalar(ports.Enable));
assert(isequal(get_param(tap, 'UserData'), cache));
mask.Initialization = callback;
delete_block([cmac '/Enable']);
end

function write_force_reuse_function(file, body)
fid = fopen(file, 'w');
assert(fid ~= -1);
fprintf(fid, 'function enabled = casper_force_reuse_block()\n%s\nend\n', body);
fclose(fid);
evalin('base', 'clear casper_force_reuse_block');
rehash;
end

function remove_force_reuse_function(folder, lib, cwd)
evalin('base', 'clear casper_force_reuse_block');
assignin('base', 'casper_force_reuse_block', false);
if bdIsLoaded(lib), close_system(lib, 0); end
if ~strcmp(pwd, cwd), cd(cwd); end
rmpath(folder);
rehash;
rmdir(folder, 's');
end

function value = mask_workspace_value(block, name)
vars = get_param(block, 'MaskWSVariables');
value = vars(strcmp({vars.Name}, name)).Value;
end

function wires = tap_cmac_wires(tap)
if strcmp(get_param(tap, 'MaskType'), 'baseline_tap')
    inputs = {'Delay3/1'; 'Mux/1'; 'acc_in/1'; 'Delay1/1'; 'valid_in/1'};
else
    inputs = {'a_del/1'; 'a_ndel/1'; 'acc_in/1'; 'sync_in/1'; 'valid_in/1'};
end
wires = [inputs, {'dual_pol_cmac/1'; 'dual_pol_cmac/2'; 'dual_pol_cmac/3'; ...
    'dual_pol_cmac/4'; 'dual_pol_cmac/5'}; {'dual_pol_cmac/1', 'acc_out/1'; ...
    'dual_pol_cmac/2', 'valid_out/1'}];
end

function mask = make_legacy_bram_delay(delay, evaluate_latency)
% Recreate the saved two-field mask and legacy names on the wired BRAM graph.
set_param(delay, 'MaskInitialization', '');
mask = Simulink.Mask.get(delay);
mask.delete();
mask = Simulink.Mask.create(delay);
mask.Type = 'delay_bram';
mask.SelfModifiable = 'on';
mask.addParameter('Type', 'edit', 'Name', 'DelayLen', 'Evaluate', 'on', 'Value', '16');
mask.addParameter('Type', 'edit', 'Name', 'bram_latency', 'Evaluate', 'on', 'Value', '2');
names = {'din', 'In1'; 'dout', 'Out1'; 'counter', 'Counter'; 'ram', 'Single Port RAM'; 'constant', 'Constant2'};
for k = 1:size(names, 1)
    set_param([delay '/' names{k,1}], 'Name', names{k,2});
end
mask.Initialization = 'BitWidth = max(ceil(log2(DelayLen)), 2);';
% Unlike a modern redraw, the saved two-field mask tracks edits through
% these expressions even when it only recomputes BitWidth.
set_param([delay '/Counter'], 'n_bits', 'BitWidth', 'cnt_to', 'DelayLen - bram_latency - 1');
set_param([delay '/Single Port RAM'], 'depth', '2^BitWidth', 'latency', 'bram_latency');
if ~strcmp(evaluate_latency, 'on')
    mask.getParameter('bram_latency').Evaluate = evaluate_latency;
    % Force Simulink to refresh MaskWSVariables under the updated Evaluate mode.
    set_param(delay, 'bram_latency', ' 2');
    set_param(delay, 'bram_latency', '2');
end
end

function assert_modern_bram_delay(tap, delay)
assert(strcmp(get_param(delay, 'MaskType'), 'delay_bram'));
assert_sync_delay(delay);
assert_wires(tap, {'a_del/1', 'delay/1'; 'delay/1', 'Delay3/1'});
assert_wires(delay, {'din/1', 'ram/2'; 'counter/1', 'ram/1'; 'constant/1', 'ram/3'; 'ram/1', 'dout/1'});
assert_double_parameter(delay, 'DelayLen', 16);
assert_double_parameter(delay, 'bram_latency', 2);
counter = [delay '/counter'];
assert(strcmpi(get_param(counter, 'cnt_type'), 'Count Limited'));
assert(strcmpi(get_param(counter, 'operation'), 'Up'));
assert_double_parameter(counter, 'start_count', 0);
assert_double_parameter(counter, 'cnt_by_val', 1);
assert_double_parameter(counter, 'n_bits', 4);
assert_double_parameter(counter, 'cnt_to', 13);
assert_double_parameter(counter, 'bin_pt', 0);
assert_double_parameter([delay '/ram'], 'depth', 16);
assert_double_parameter([delay '/ram'], 'latency', 2);
assert(strcmpi(get_param([delay '/ram'], 'write_mode'), 'Read before write'));
assert(strcmpi(get_param([delay '/ram'], 'en'), 'off'));
assert(strcmpi(get_param(counter, 'en'), 'off'));
assert_double_parameter([delay '/constant'], 'const', 1);
end

function assert_wires(blk, wires)
for k = 1:size(wires, 1)
    [src, out] = fileparts(wires{k,1});
    [dst, in] = fileparts(wires{k,2});
    ports = get_param([blk '/' dst], 'PortConnectivity');
    port = ports(str2double(in));
    assert(port.SrcBlock == get_param([blk '/' src], 'Handle') && port.SrcPort == str2double(out)-1);
end
end

function check_async_migration(model)
% The last fixture crosses the uint8 saturation boundary on its first edit.
cases = {'uint8(3)', 3, 1; 'double(3)', 3, 1; 'uint8(4)', 4, 1; 'uint8(8)', 8, 3};
for k = 1:size(cases, 1)
    expr = cases{k,1};
    exponent = cases{k,2};
    vacc = [model '/vacc_async_' num2str(k)];
    add_block('casper_library_accumulators/vacc_async', vacc, 'vec_len', '3');
    set_param(vacc, 'LinkStatus', 'inactive');
    ram = [vacc '/Dual Port RAM'];
    terminal = [vacc '/Constant1'];
    counter = [vacc '/spect_cnt2'];
    set_param(ram, 'depth', '2^vec_len');
    set_param(terminal, 'const', '(2^vec_len)-1', 'n_bits', 'vec_len');
    set_param(counter, 'n_bits', 'vec_len');
    for name = {'Constant', 'Adder'}
        set_param([vacc '/' name{1}], 'n_bits', 'n_bits', 'bin_pt', 'bin_pt');
    end
    old_state = {'block_version', cases{k,3}, 'vacc_variant', 'vacc_async', 'vec_len', 3, ...
        'arith_type', 'Signed', 'n_bits', 64, 'bin_pt', 32};
    save_state(vacc, old_state{:});
    assert(same_state(vacc, old_state{:}));
    assert(strcmp(get_param(ram, 'depth'), '2^vec_len'));
    assert(strcmp(get_param(terminal, 'const'), '(2^vec_len)-1'));
    assert(strcmp(get_param(terminal, 'n_bits'), 'vec_len'));
    assert(strcmp(get_param(counter, 'n_bits'), 'vec_len'));
    for name = {'Constant', 'Adder'}
        child = [vacc '/' name{1}];
        assert(strcmp(get_param(child, 'n_bits'), 'n_bits'));
        assert(strcmp(get_param(child, 'bin_pt'), 'bin_pt'));
    end

    set_param(vacc, 'vec_len', expr);
    state = get_param(vacc, 'UserData');
    assert(state.parameters.vacc_expr_version == 4);
    assert(strcmp(get_param(ram, 'depth'), '2^double(vec_len)'));
    assert(strcmp(get_param(terminal, 'const'), '2^double(vec_len) - 1'));
    assert(strcmp(get_param(terminal, 'n_bits'), 'double(vec_len)'));
    assert(strcmp(get_param(counter, 'n_bits'), 'double(vec_len)'));
    assert(strcmp(get_param(vacc, 'vec_len'), expr));
    vars = get_param(vacc, 'MaskWSVariables');
    length_value = vars(strcmp({vars.Name}, 'vec_len')).Value;
    assert(isa(length_value, extractBefore(expr, '(')) && double(length_value) == exponent);
    assert_double_parameter(ram, 'depth', 2^exponent);
    assert_double_parameter(terminal, 'const', 2^exponent - 1);
    assert_double_parameter(terminal, 'n_bits', exponent);
    assert_double_parameter(counter, 'n_bits', exponent);
    check_accumulator_format(vacc, 64, 32);
    if k == 1
        check_async_ram_modes(vacc, @() run_linear_callback(vacc));
        cache = get_param(vacc, 'UserData');
        set_param(counter, 'n_bits', '2');
        assert(strcmp(get_param(counter, 'n_bits'), '2') && isequal(get_param(vacc, 'UserData'), cache));
        run_linear_callback(vacc);
        assert(strcmp(get_param(counter, 'n_bits'), 'double(vec_len)'));
        assert_double_parameter(counter, 'n_bits', 3);
    end
end

good = snapshot(vacc);
expect_failure(@() simple_bram_vacc_init(vacc, 'vec_len', 54, 'arith_type', 'Signed', ...
    'n_bits', 64, 'bin_pt', 32), 'terminal address');
assert(isequal(snapshot(vacc), good));
end

function check_async_ram_modes(vacc, draw)
% A version-4 cache hit must still repair either legacy collision mode.
ram = [vacc '/Dual Port RAM'];
cache = get_param(vacc, 'UserData');
assert(cache.parameters.vacc_expr_version == 4);
for mode = {'write_mode_A', 'write_mode_B'}
    assert(strcmp(get_param(ram, mode{1}), 'Read Before Write'));
    set_param(ram, mode{1}, 'Read After Write');
    assert(strcmp(get_param(ram, mode{1}), 'Read After Write'));
    assert(isequal(get_param(vacc, 'UserData'), cache));
    draw();
    assert(strcmp(get_param(ram, 'write_mode_A'), 'Read Before Write'));
    assert(strcmp(get_param(ram, 'write_mode_B'), 'Read Before Write'));
    assert(isequal(get_param(vacc, 'UserData'), cache));
end
end

function check_linear_mask(model, variant, offset)
for expr = {'uint8(8)', 'double(8)'}
    expected_class = extractBefore(expr{1}, '(');
    blk = [model '/' variant '_v2_' expected_class];
    add_block(['casper_library_accumulators/' variant], blk, 'vec_len', '8');
    set_param(blk, 'LinkStatus', 'inactive');
    delay = [blk '/delay_bram'];
    pulse = [blk '/pulse_ext'];
    counter = [blk '/Counter'];
    % Give each first edit its own version-2 state and child expressions.
    set_param(delay, 'DelayLen', sprintf('vec_len - %d', offset));
    set_param(pulse, 'pulse_len', 'vec_len');
    if strcmp(variant, 'addr_bram_vacc')
        set_param(counter, 'n_bits', 'nextpow2(vec_len)', 'cnt_type', 'Free Running', 'cnt_to', 'Inf');
    end
    for child = {'Constant', 'Adder'}
        set_param([blk '/' child{1}], 'n_bits', 'n_bits', 'bin_pt', 'bin_pt');
    end
    old_state = {'block_version', 2, 'vacc_variant', variant, 'vec_len', 8, ...
        'arith_type', 'Signed', 'n_bits', 32, 'bin_pt', 0};
    save_state(blk, old_state{:});
    assert(strcmp(get_param(delay, 'DelayLen'), sprintf('vec_len - %d', offset)));
    assert(strcmp(get_param(pulse, 'pulse_len'), 'vec_len'));
    if strcmp(variant, 'addr_bram_vacc')
        assert(strcmp(get_param(counter, 'n_bits'), 'nextpow2(vec_len)'));
    end
    for name = {'Constant', 'Adder'}
        child = [blk '/' name{1}];
        assert(strcmp(get_param(child, 'n_bits'), 'n_bits'));
        assert(strcmp(get_param(child, 'bin_pt'), 'bin_pt'));
    end
    assert(same_state(blk, old_state{:}));

    set_param(blk, 'vec_len', expr{1}, ...
        'n_bits', [expected_class '(32)'], 'bin_pt', [expected_class '(0)']);
    assert(~same_state(blk, old_state{:}));
    state = get_param(blk, 'UserData');
    assert(state.parameters.vacc_expr_version == 4);
    assert(state.parameters.vec_len_mask_bound && state.parameters.n_bits_mask_bound && ...
        state.parameters.bin_pt_mask_bound);
    vars = get_param(blk, 'MaskWSVariables');
    length_value = vars(strcmp({vars.Name}, 'vec_len')).Value;
    assert(isa(length_value, expected_class) && double(length_value) == 8);
    assert(isa(vars(strcmp({vars.Name}, 'n_bits')).Value, expected_class));
    assert(isa(vars(strcmp({vars.Name}, 'bin_pt')).Value, expected_class));
    assert(strcmp(get_param(blk, 'vec_len'), expr{1}));
    assert(strcmp(get_param(delay, 'DelayLen'), sprintf('double(vec_len) - %d', offset)));
    assert(strcmp(get_param(pulse, 'pulse_len'), 'double(vec_len)'));
    check_accumulator_format(blk, 32, 0);

    assert_double_parameter(delay, 'DelayLen', 8 - offset);
    assert_double_parameter(pulse, 'pulse_len', 8);
    ring = get_param(delay, 'MaskWSVariables');
    ext = get_param(pulse, 'MaskWSVariables');
    assert(ring(strcmp({ring.Name}, 'BitWidth')).Value == ceil(log2(8 - offset)));
    assert(ext(strcmp({ext.Name}, 'bits')).Value == 4);
    if strcmp(variant, 'addr_bram_vacc')
        assert(strcmp(get_param(counter, 'n_bits'), 'nextpow2(double(vec_len))'));
        assert_double_parameter(counter, 'n_bits', 3);
        assert(strcmpi(get_param(counter, 'cnt_type'), 'Count Limited'));
        assert(strcmp(get_param(counter, 'cnt_to'), 'double(vec_len) - 1'));
        assert_double_parameter(counter, 'cnt_to', 7);
    end
    % An equivalent child expression distinguishes a cache hit from a
    % redraw that reapplies the setters and saves the same hash.
    marker = '(double(vec_len))';
    pulse_expr = get_param(pulse, 'pulse_len');
    set_param(pulse, 'pulse_len', marker);
    good = snapshot(blk);
    run_linear_callback(blk);
    assert(isequal(snapshot(blk), good) && strcmp(get_param(pulse, 'pulse_len'), marker));
    set_param(pulse, 'pulse_len', pulse_expr);
end
end

function check_partial_v3_migration(model)
blk = [model '/partial_v3'];
add_block('casper_library_accumulators/simple_bram_vacc', blk);
set_param(blk, 'LinkStatus', 'inactive');
set_param(blk, 'vec_len', '8', 'n_bits', '32', 'bin_pt', '0', 'arith_type', 'Signed');
vars = get_param(blk, 'MaskWSVariables');
vec_len = vars(strcmp({vars.Name}, 'vec_len')).Value;
n_bits = vars(strcmp({vars.Name}, 'n_bits')).Value;
bin_pt = vars(strcmp({vars.Name}, 'bin_pt')).Value;
arith_type = vars(strcmp({vars.Name}, 'arith_type')).Value;
assert(isequal(vec_len, 8) && isequal(n_bits, 32) && isequal(bin_pt, 0));
assert(strcmp(arith_type, 'Signed') && strcmp(get_param(blk, 'arith_type'), arith_type));
old_state = {'block_version', 3, 'vacc_variant', 'simple_bram_vacc', 'vec_len', vec_len, ...
    'n_bits', n_bits, 'bin_pt', bin_pt, 'arith_type', arith_type};
constant = [blk '/Constant'];
adder = [blk '/Adder'];
set_param(constant, 'n_bits', 'double(n_bits)', 'bin_pt', 'double(bin_pt)');
set_param(adder, 'n_bits', 'n_bits', 'bin_pt', 'bin_pt');
save_state(blk, old_state{:});
assert(strcmp(get_param(constant, 'n_bits'), 'double(n_bits)'));
assert(strcmp(get_param(constant, 'bin_pt'), 'double(bin_pt)'));
assert(strcmp(get_param(adder, 'n_bits'), 'n_bits'));
assert(strcmp(get_param(adder, 'bin_pt'), 'bin_pt'));
assert(same_state(blk, old_state{:}));
run_linear_callback(blk);
check_accumulator_format(blk, 32, 0);
state = get_param(blk, 'UserData');
assert(state.parameters.vacc_expr_version == 4);
assert(~same_state(blk, old_state{:}));

marker = '(double(n_bits))';
set_param(adder, 'n_bits', marker);
good = snapshot(blk);
run_linear_callback(blk);
assert(isequal(snapshot(blk), good) && strcmp(get_param(adder, 'n_bits'), marker));
end

function check_direct_accumulator_overrides(model)
for variant = {'simple_bram_vacc', 'addr_bram_vacc', 'vacc_async'}
    name = variant{1};
    blk = [model '/override_' name];
    add_block(['casper_library_accumulators/' name], blk, ...
        'vec_len', '8', 'n_bits', '32', 'bin_pt', '0', 'arith_type', 'Signed');
    mask_params = get_mask_params(blk);
    draw = @() simple_bram_vacc_init(blk, 'vec_len', 9, 'arith_type', 'Signed', 'n_bits', 16, 'bin_pt', 4);
    draw();
    assert(isequal(get_mask_params(blk), mask_params));
    for child = {'Constant', 'Adder'}
        assert_double_parameter([blk '/' child{1}], 'n_bits', 16);
        assert_double_parameter([blk '/' child{1}], 'bin_pt', 4);
    end
    if strcmp(name, 'vacc_async')
        check_async_ram_modes(blk, draw);
        ring = [blk '/Dual Port RAM'];
        field = 'depth';
        mask_expr = '2^double(vec_len)';
        ring_value = 512;
        assert_double_parameter([blk '/Constant1'], 'const', 511);
        assert_double_parameter([blk '/Constant1'], 'n_bits', 9);
        assert_double_parameter([blk '/spect_cnt2'], 'n_bits', 9);
    else
        offset = 2;
        if strcmp(name, 'addr_bram_vacc')
            offset = 4;
            assert_double_parameter([blk '/Counter'], 'n_bits', 4);
        end
        ring = [blk '/delay_bram'];
        field = 'DelayLen';
        mask_expr = sprintf('double(vec_len) - %d', offset);
        ring_value = 9 - offset;
        assert_double_parameter([blk '/pulse_ext'], 'pulse_len', 9);
    end
    assert_double_parameter(ring, field, ring_value);

    adder = [blk '/Adder'];
    set_param(adder, 'n_bits', '(16)');
    after_first = snapshot(blk);
    draw();
    assert(isequal(snapshot(blk), after_first) && strcmp(get_param(adder, 'n_bits'), '(16)'));
    assert(isequal(get_mask_params(blk), mask_params));
    run_linear_callback(blk);
    check_accumulator_format(blk, 32, 0);
    assert(strcmp(get_param(ring, field), mask_expr));

    % Change one binding at a time with the same numeric arguments.
    set_param(blk, 'vec_len', '8', 'n_bits', '16', 'bin_pt', '4');
    run_linear_callback(blk);
    draw();
    check_accumulator_format(blk, 16, 4);
    assert(strcmp(get_param(ring, field), num2str(ring_value)));
    set_param(blk, 'vec_len', '9');
    run_linear_callback(blk);
    check_accumulator_format(blk, 16, 4);
    assert(strcmp(get_param(ring, field), mask_expr));
    assert_double_parameter(ring, field, ring_value);
    if strcmp(name, 'vacc_async')
        constant = [blk '/Constant1'];
        counter = [blk '/spect_cnt2'];
        assert(strcmp(get_param(constant, 'const'), '2^double(vec_len) - 1'));
        assert(strcmp(get_param(constant, 'n_bits'), 'double(vec_len)'));
        assert(strcmp(get_param(counter, 'n_bits'), 'double(vec_len)'));
        assert_double_parameter(constant, 'const', 511);
        assert_double_parameter(constant, 'n_bits', 9);
        assert_double_parameter(counter, 'n_bits', 9);
    else
        pulse = [blk '/pulse_ext'];
        assert(strcmp(get_param(pulse, 'pulse_len'), 'double(vec_len)'));
        assert_double_parameter(pulse, 'pulse_len', 9);
        if strcmp(name, 'addr_bram_vacc')
            counter = [blk '/Counter'];
            assert(strcmp(get_param(counter, 'n_bits'), 'nextpow2(double(vec_len))'));
            assert_double_parameter(counter, 'n_bits', 4);
            assert(strcmpi(get_param(counter, 'cnt_type'), 'Count Limited'));
            assert(strcmp(get_param(counter, 'cnt_to'), 'double(vec_len) - 1'));
            assert_double_parameter(counter, 'cnt_to', 8);
            state = get_param(blk, 'UserData');
            assert(state.parameters.vacc_expr_version == 4);
            assert_wires(blk, {'new_acc/1', 'pulse_ext/1'; 'Delay4/1', 'Counter/1'; ...
                'pulse_ext/1', 'Delay1/1'; 'Delay1/1', 'we/1'; ...
                'new_acc/1', 'EdgeDelay/1'; 'EdgeDelay/1', 'EdgeInv/1'; ...
                'EdgeInv/1', 'EdgeAnd/1'; 'new_acc/1', 'EdgeAnd/2'; 'EdgeAnd/1', 'Delay4/1'});
        end
        check_vacc_pulse(pulse);
    end

    simple_bram_vacc_init(blk, 'vec_len', 9, 'arith_type', 'Signed', 'n_bits', 20, 'bin_pt', 4);
    assert(strcmp(get_param(ring, field), mask_expr));
    for child = {'Constant', 'Adder'}
        block = [blk '/' child{1}];
        assert(strcmp(get_param(block, 'n_bits'), '20'));
        assert(strcmp(get_param(block, 'bin_pt'), 'double(bin_pt)'));
    end
    set_param(blk, 'n_bits', '20');
    run_linear_callback(blk);
    check_accumulator_format(blk, 20, 4);

    simple_bram_vacc_init(blk, 'vec_len', 9, 'arith_type', 'Signed', 'n_bits', 20, 'bin_pt', 6);
    assert(strcmp(get_param(ring, field), mask_expr));
    for child = {'Constant', 'Adder'}
        block = [blk '/' child{1}];
        assert(strcmp(get_param(block, 'n_bits'), 'double(n_bits)'));
        assert(strcmp(get_param(block, 'bin_pt'), '6'));
    end
    set_param(blk, 'bin_pt', '6');
    run_linear_callback(blk);
    check_accumulator_format(blk, 20, 6);

    marker = '(double(n_bits))';
    set_param(adder, 'n_bits', marker);
    good = snapshot(blk);
    run_linear_callback(blk);
    assert(isequal(snapshot(blk), good) && strcmp(get_param(adder, 'n_bits'), marker));
    check_adder_wiring(blk, name, @() run_linear_callback(blk));
    if strcmp(name, 'addr_bram_vacc')
        counter = [blk '/Counter'];
        set_param(counter, 'cnt_type', 'Free Running', 'cnt_to', 'Inf');
        run_linear_callback(blk);
        assert(strcmpi(get_param(counter, 'cnt_type'), 'Count Limited'));
        assert(strcmp(get_param(counter, 'cnt_to'), 'double(vec_len) - 1'));
        assert_double_parameter(counter, 'cnt_to', 8);
        % A stale terminal value alone must also invalidate the version-4 cache.
        set_param(counter, 'cnt_to', '7');
        run_linear_callback(blk);
        assert_double_parameter(counter, 'cnt_to', 8);
        simple_bram_vacc_init(blk, 'vec_len', 10, 'arith_type', 'Signed', 'n_bits', 20, 'bin_pt', 6);
        assert(strcmpi(get_param(counter, 'cnt_type'), 'Count Limited'));
        assert(strcmp(get_param(counter, 'cnt_to'), '9'));
        assert_double_parameter(counter, 'cnt_to', 9);
        assert_double_parameter(counter, 'n_bits', 4);
    end
end
dsp = [model '/override_dsp48e_bram_vacc'];
add_block('casper_library_accumulators/dsp48e_bram_vacc', dsp, 'vec_len', '9');
check_vacc_pulse([dsp '/pulse_ext']);
end

function check_vacc_pulse(pulse)
assert_double_parameter(pulse, 'pulse_len', 9);
assert_wires(pulse, {'in/1', 'posedge/1'; 'posedge/1', 'Counter3/1'; ...
    'posedge/1', 'Armed/1'; 'posedge/1', 'Armed/2'; ...
    'Counter3/1', 'Relational5/1'; 'Constant5/1', 'Relational5/2'; ...
    'Relational5/1', 'Gate/1'; 'Armed/1', 'Gate/2'; 'Gate/1', 'out/1'; 'Gate/1', 'Counter3/2'});
assert(strcmp(get_param([pulse '/Armed'], 'en'), 'on'));
assert(strcmp(get_param([pulse '/Armed'], 'rst'), 'off'));
assert_double_parameter([pulse '/Armed'], 'init', 0);
assert(strcmp(get_param([pulse '/Gate'], 'logical_function'), 'AND'));
assert_double_parameter([pulse '/Gate'], 'latency', 0);
end

function check_adder_wiring(blk, variant, draw)
switch variant
    case 'simple_bram_vacc'
        input = 'din/1';
        destination = 'delay_bram/1';
    case 'addr_bram_vacc'
        input = 'Delay8/1';
        destination = 'delay_bram/1';
    case 'vacc_async'
        input = 'Delay/1';
        destination = 'Dual Port RAM/2';
end
edges = {input, 'Adder/1'; 'Mux/1', 'Adder/2'; 'Adder/1', destination};
cache = get_param(blk, 'UserData');
assert_wires(blk, edges);
for k = 1:size(edges, 1)
    delete_line(blk, edges{k,:});
    assert_input_open(blk, edges{k,2});
    assert(isequal(get_param(blk, 'UserData'), cache));
    draw();
    assert_wires(blk, edges);
end
end

function assert_input_open(blk, endpoint)
[name, port] = fileparts(endpoint);
ports = get_param([blk '/' name], 'PortConnectivity');
assert(isequal(ports(str2double(port)).SrcBlock, -1));
end

function check_accumulator_format(blk, width, point)
for name = {'Constant', 'Adder'}
    child = [blk '/' name{1}];
    assert(strcmp(get_param(child, 'n_bits'), 'double(n_bits)'));
    assert(strcmp(get_param(child, 'bin_pt'), 'double(bin_pt)'));
    assert_double_parameter(child, 'n_bits', width);
    assert_double_parameter(child, 'bin_pt', point);
end
end

function assert_double_parameter(child, field, expected)
dialog_has_field = isfield(get_param(child, 'DialogParameters'), field);
assert(dialog_has_field || any(strcmp(field, get_param(child, 'MaskNames'))), ...
    'Expected %s.%s in its dialog parameters or mask names.', child, field);
scope = get_param(child, 'Parent');
if ~strcmp(get_param(scope, 'Type'), 'block_diagram') && strcmp(get_param(scope, 'Mask'), 'on')
    get_param(scope, 'MaskWSVariables');
end
% slResolve starts in the child's parent mask and skips the child's own mask.
[value, resolved] = slResolve(get_param(child, field), child, 'expression');
assert(resolved && isa(value, 'double') && isequal(value, expected), ...
    'Expected %s.%s to resolve to double(%g) in its parent mask.', child, field, expected);

mask_vars = get_param(child, 'MaskVariables');
mode = regexp(mask_vars, ['(?:^|;)\s*' field '\s*=\s*(@|&)'], 'tokens', 'once');
ws = get_param(child, 'MaskWSVariables');
idx = [];
if ~isempty(ws), idx = find(strcmp(field, {ws.Name}), 1); end
if isempty(mode) && isempty(idx)
    % VMC can expose dialog parameters without declaring a mask binding.
    links = {get_param(child, 'ReferenceBlock'), get_param(child, 'AncestorBlock')};
    if isfield(get_param(child, 'ObjectParameters'), 'SourceBlock')
        links{end + 1} = get_param(child, 'SourceBlock');
    end
    prefixes = {'xbsIndex_r4/', 'hdlBasic/', 'xbsBasic_r4/', 'xbsMath_r4/', 'xbsMemory_r4/'};
    assert(dialog_has_field && any(startsWith(links, prefixes)), ...
        'Expected %s.%s in the child mask variables or workspace.', child, field);
    return;
end
assert(~isempty(idx), 'Expected %s.%s in the child mask workspace.', child, field);
value = ws(idx).Value;
is_text = ischar(value) || isstring(value);
if (~isempty(mode) && strcmp(mode{1}, '&')) || (isempty(mode) && is_text)
    assert(is_text, 'Expected literal text for %s.%s.', child, field);
    % A literal dialog expression can refer to a parent variable of the same name.
    [value, resolved] = slResolve(char(value), child, 'expression');
    assert(resolved, 'Could not resolve the literal stored in %s.%s.', child, field);
end
assert(isa(value, 'double') && isequal(value, expected), ...
    'Expected %s.%s to evaluate to double(%g) in the child mask.', child, field, expected);
end

function run_linear_callback(gcb)
vars = get_param(gcb, 'MaskWSVariables');
vec_len = vars(strcmp({vars.Name}, 'vec_len')).Value;
n_bits = vars(strcmp({vars.Name}, 'n_bits')).Value;
bin_pt = vars(strcmp({vars.Name}, 'bin_pt')).Value;
arith_type = vars(strcmp({vars.Name}, 'arith_type')).Value;
eval(get_param(gcb, 'MaskInitialization'));
end

function run_legacy_callback(gcb, ant_sep, use_ded_mult, use_bram_delay, callback)
% Supply the same evaluated variables Simulink gives the legacy mask.
eval(callback);
end

function check_selection(blk, acc_len, threshold, terminal, bits)
assert(strcmp(get_param([blk '/delay'], 'DelayLen'), acc_len));
assert(strcmp(get_param([blk '/dual_pol_cmac'], 'acc_len'), acc_len));
assert(strcmp(get_param([blk '/Constant'], 'const'), threshold));
assert(strcmp(get_param([blk '/Counter'], 'cnt_to'), terminal));
assert(strcmp(get_param([blk '/Constant'], 'n_bits'), bits));
assert(strcmp(get_param([blk '/Counter'], 'n_bits'), bits));
end

function assert_connected(blk, source, destination)
ports = get_param([blk '/' destination], 'PortHandles');
line = get_param(ports.Inport(1), 'Line');
assert(get_param(line, 'SrcBlockHandle') == get_param([blk '/' source], 'Handle'));
end

function value = snapshot(blk)
% A redraw deletes lines. Include their handles as well as every endpoint
% so an intact cache hit is distinguishable from a successful redraw.
edges = snapshot_lines(blk);
assert(~isempty(edges{1}));
cache = get_param(blk, 'UserData');
assert(~isempty(cache.state));
value = [{cache}, edges];
end

function edges = snapshot_lines(blk)
lines = sort(find_system(blk, 'LookUnderMasks', 'all', 'FollowLinks', 'on', ...
    'SearchDepth', 1, 'FindAll', 'on', 'Type', 'line'));
sources = arrayfun(@(line) get_param(line, 'SrcPortHandle'), lines, 'UniformOutput', false);
destinations = arrayfun(@(line) get_param(line, 'DstPortHandle'), lines, 'UniformOutput', false);
edges = {lines, sources, destinations};
end

function expect_failure(draw, diagnostic)
try
    draw();
catch ex
    if ~strcmp(ex.identifier, diagnostic) && ~contains(ex.message, diagnostic)
        rethrow(ex);
    end
    return;
end
error('Expected the initializer to reject this configuration.');
end

function cleanup_r19_obj(mws, obj_dir)
try, mws.clear('r19_obj'); catch, end
rmpath(obj_dir);
rehash;
rmdir(obj_dir, 's');
end

function cleanup_r20_fid(mws, fid, path)
try, mws.clear('r20_fid'); catch, end
try, fclose(fid); catch, end
if exist(path, 'file'), delete(path); end
end
