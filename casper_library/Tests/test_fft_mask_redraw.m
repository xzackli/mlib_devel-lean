function test_fft_mask_redraw()
% Exercise mask callbacks on populated blocks, including persistent drawing state.
[~, model] = fileparts(tempname);
new_system(model);
cleanup = onCleanup(@() close_system(model, 0));
load_system('xbsIndex_r4');
load_system('casper_library_ffts');
load_system('casper_library_ffts_internal');
load_system('casper_library_delays');
load_system('casper_library_reorder');

% Wire both data lanes before changing the mask on the populated subsystem.
biplex = [model '/fft'];
add_block('casper_library_ffts/fft_biplex', biplex, ...
    'FFTSize', '2', 'n_inputs', 'uint16(1)', 'n_streams', '1', 'async', 'off');
sources = zeros(1, 2);
sinks = zeros(1, 2);
for k = 1:2
    src = sprintf('src%d', k);
    dst = sprintf('dst%d', k);
    sources(k) = add_block('built-in/Constant', [model '/' src]);
    sinks(k) = add_block('built-in/Terminator', [model '/' dst]);
    add_line(model, [src '/1'], sprintf('fft/%d', k+2));
    add_line(model, sprintf('fft/%d', k+1), [dst '/1']);
end
ports = {'pol00_in', 'pol01_in', 'pol00_out', 'pol01_out'};
handles = cellfun(@(port) get_param([biplex '/' port], 'Handle'), ports);
assert(strcmp(get_param(biplex, 'UserDataPersistent'), 'on'));
set_param(biplex, 'async', 'on');
assert(isequal(handles, cellfun(@(port) get_param([biplex '/' port], 'Handle'), ports)));
lines = get_param(biplex, 'LineHandles');
for k = 1:2
    assert(get_param(lines.Inport(k+2), 'SrcBlockHandle') == sources(k));
    assert(get_param(lines.Outport(k+1), 'DstBlockHandle') == sinks(k));
end

wrapper = [model '/real_fft'];
add_block('casper_library_ffts/fft_biplex_real_4x', wrapper, 'FFTSize', '2', ...
    'n_inputs', '1', 'floating_point', 'on', 'float_type', 'custom', ...
    'exp_width', 'int8(11)', 'frac_width', '53');
for k = 0:3
    assert(strcmp(get_param(sprintf('%s/pol%d_debus/slice1', wrapper, k), 'nbits'), '128'));
end
set_param(wrapper, 'FFTSize', '9', 'input_bit_width', '18', 'floating_point', 'off', ...
    'delays_bit_limit', '8', 'bram_latency', '254', 'async', 'off', 'hardcode_shifts', 'off');
child = [wrapper '/bi_real_unscr_4x'];
latencies = {'254', 'uint8(255)', '0', '1'};
kinds = {'delay_bram', 'delay_srl', 'delay_srl', 'delay_bram'};
read_clocks = [254 255 0 1];
memories = {'Block RAM', 'Block RAM', 'Distributed memory', 'Block RAM'};
for k = 1:numel(latencies)
    set_param(wrapper, 'bram_latency', latencies{k});
    assert(strcmp(get_param([child '/delay0'], 'MaskType'), kinds{k}));
    assert(strcmp(get_param([child '/delay1'], 'MaskType'), kinds{k}));
    for buffer = {'reorder_even', 'reorder_odd', 'reorder_out'}
        ram = [child '/' buffer{1} '/buf0/bram0'];
        assert(strcmp(get_param(ram, 'distributed_mem'), memories{k}));
        assert(str2double(get_param(ram, 'latency')) == read_clocks(k));
    end
end

core = [model '/core'];
add_block('casper_library_ffts/biplex_core', core, 'FFTSize', '3', ...
    'n_inputs', '1', 'delays_bit_limit', '0', 'bram_latency', '0');
assert(strcmp(get_param([core '/fft_stage_1'], 'delays_bram'), 'off'));
set_param(core, 'bram_latency', '1');
assert(strcmp(get_param([core '/fft_stage_1'], 'delays_bram'), 'on'));

stage = [model '/stage'];
add_block('casper_library_ffts/fft_stage_n', stage, 'FFTSize', '3', 'FFTStage', '1', ...
    'n_inputs', '1', 'floating_point', 'on', 'float_type', 'custom', ...
    'exp_width', 'uint8(8)', 'frac_width', '24', 'delays_bram', 'on', 'bram_latency', '1');
assert(strcmp(get_param([stage '/delay0'], 'n_bits'), '[32 32]'));
assert(strcmp(get_param([stage '/delay0'], 'bram_latency'), '1'));
set_param(stage, 'bram_latency', '0');
assert(strcmp(get_param([stage '/delay0'], 'MaskType'), 'bus_delay'));
state = get_param(stage, 'UserData');
stage_defaults = state.parameters.defaults;
for fft_stage = 1:2
    fft_size = fft_stage + 3;
    stage_args = {'FFTSize', uint16(fft_size), 'FFTStage', uint8(fft_stage), ...
        'n_inputs', 1, 'delays_bram', 'off', 'bram_latency', uint8(1)};
    save_state(stage, 'defaults', stage_defaults, 'draw_version', 2, ...
        'vmc_parameter_version', 1, stage_args{:});
    fft_stage_n_init(stage, stage_args{:});
    assert(strcmp(get_param(stage, 'FFTSize'), '3'));
    assert(strcmp(get_param(stage, 'FFTStage'), '1'));
    assert(strcmp(get_param([stage '/sync_delay'], 'DelayLen'), '8'));
    for name = {'delay0', 'delay1'}
        assert(strcmp(get_param([stage '/' name{1}], 'csp_latency'), '8'));
    end
    assert(strcmp(get_param([stage '/counter'], 'n_bits'), '4'));
    assert(str2double(get_param([stage '/slice0'], 'bit0')) == fft_stage - 1);
    assert(str2double(get_param([stage '/slice0'], 'bit1')) == 1 - fft_stage);
    butterfly = [stage '/butterfly_direct'];
    assert(strcmp(get_param(butterfly, 'FFTSize'), num2str(fft_size)));
    assert(strcmp(get_param(butterfly, 'StepPeriod'), '3'));
    assert(strcmp(get_param(butterfly, 'bram_latency'), '1'));
    state = get_param(stage, 'UserData');
    assert(state.parameters.vmc_parameter_version == 2);
    assert(isa(state.parameters.FFTSize, 'uint16'));
    assert(isa(state.parameters.FFTStage, 'uint8'));
    assert(isequal(state.parameters.FFTSize, uint16(fft_size)));
    assert(isequal(state.parameters.FFTStage, uint8(fft_stage)));
end

fixed_hilbert = [model '/fixed_hilbert'];
add_block('casper_library_ffts_internal/hilbert', fixed_hilbert, ...
    'BitWidth', 'uint8(18)', 'n_inputs', 'uint8(16)', 'bin_pt_in', 'uint8(17)');
for name = {'bus_expand_a', 'bus_expand_b', 'bus_expand'}
    assert(strcmp(get_param([fixed_hilbert '/' name{1}], 'outputWidth'), '288'));
end

real_2x = [model '/real_2x'];
add_block('casper_library_ffts_internal/bi_real_unscr_2x', real_2x, ...
    'FFTSize', 'uint8(9)', 'n_inputs', 'uint8(1)', 'add_latency', 'uint16(2)', 'conv_latency', 'uint8(3)');
assert(strcmp(get_param([real_2x '/reorder_even/map1'], 'depth'), '256'));
assert(strcmp(get_param([real_2x '/sync_delay'], 'latency'), '6'));

cplx = [model '/cplx'];
add_block('casper_library_ffts_internal/biplex_cplx_unscrambler', cplx, ...
    'FFTSize', 'uint8(9)', 'coeffs_bit_limit', 'uint8(9)');
assert(strcmp(get_param([cplx '/reorder/map1'], 'depth'), '512'));
assert(strcmp(get_param([cplx '/reorder/map1'], 'distributed_mem'), 'Block RAM'));
check_cached_latency(@(lat) biplex_cplx_unscrambler_init(cplx, 'FFTSize', 9, 'bram_latency', lat), ...
    cplx, 'biplex_cplx_unscrambler_init');
biplex_cplx_unscrambler_init(cplx, 'FFTSize', 0, 'bram_latency', 2 + eps(2));
assert(getSimulinkBlockHandle([cplx '/reorder']) == -1);

unscr = [model '/unscr'];
add_block('casper_library_ffts_internal/bi_real_unscr_4x', unscr, ...
    'FFTSize', '7', 'conv_latency', '1', 'add_latency', '2');
for mode = {'off', 'on'}
    bi_real_unscr_4x_init(unscr, 'FFTSize', 7, 'conv_latency', uint8(3), ...
        'add_latency', uint16(2), 'async', mode{1});
    assert(strcmp(get_param(unscr, 'conv_latency'), '1'));
    for k = 0:1
        convert = sprintf('%s/hilbert%d/bus_convert', unscr, k);
        assert(strcmp(get_param(convert, 'csp_latency'), '3'));
    end
    assert(str2double(get_param([unscr '/d2'], 'latency')) == 6 + strcmp(mode{1}, 'on'));
end

mirror = [model '/mirror'];
add_block('casper_library_ffts_internal/mirror_spectrum', mirror, 'n_inputs', '1', 'FFTSize', '6');
for mode = {'off', 'on'}
    mirror_spectrum_init(mirror, 'n_inputs', 1, 'FFTSize', uint8(9), 'negate_mode', 'dsp48e', ...
        'bram_latency', uint8(254), 'async', mode{1}, 'bin_pt_in', 17);
    assert(strcmp(get_param([mirror '/counter'], 'n_bits'), '9'));
    assert(strcmp(get_param([mirror '/constant'], 'const'), '256'));
    assert(strcmp(get_param([mirror '/delay0'], 'latency'), '258'));
    assert(strcmp(get_param([mirror '/sync_delay0'], 'latency'), '258'));
    assert(strcmp(get_param([mirror '/sync_delay1'], 'latency'), '1'));
    if strcmp(mode{1}, 'on')
        assert(strcmp(get_param([mirror '/en_delay0'], 'latency'), '258'));
        assert(strcmp(get_param([mirror '/en_delay1'], 'latency'), '1'));
    end
end

widths = {'true', '1'};
counts = {'uint8(3)', '3'};
for k = 1:2
    direct = sprintf('%s/direct%d', model, k);
    add_block('casper_library_ffts/fft_direct', direct, 'FFTSize', '1', 'n_streams', '1', ...
        'input_bit_width', widths{k}, 'bin_pt_in', '0', 'map_tail', 'off', 'bitgrowth', 'off');
    assert(strcmp(get_param([direct '/butterfly0_0'], 'input_bit_width'), '1'));
    assert(strcmp(get_param([direct '/adebus0_0/slice1'], 'nbits'), '2'));

    reorder = sprintf('%s/reorder%d', model, k);
    add_block('casper_library_reorder/reorder', reorder, 'map', '[1 0 3 2]', ...
        'map_latency', '1', 'n_inputs', counts{k}, 'double_buffer', '0');
    assert(strcmp(get_param([reorder '/we_replicate'], 'csp_latency'), '2'));
    assert(strcmp(get_param([reorder '/pre_sync_delay'], 'latency'), '4'));
    for lane = 0:2
        assert(strcmp(get_param(sprintf('%s/delay_din%d', reorder, lane), 'latency'), '4'));
    end
end

higher_order = [model '/higher_order'];
add_block('casper_library_reorder/reorder', higher_order, 'map', '[1 2 0 3]', ...
    'bram_map', 'on', 'map_latency', '0', 'double_buffer', '0');
current_map = [higher_order '/current_map'];
map_mod = [higher_order '/map_mod'];
for latency = [0 1 0]
    set_param(higher_order, 'map_latency', num2str(latency));
    if latency == 0
        memory = 'Distributed memory';
        inputs = 4;
    else
        memory = 'Block RAM';
        inputs = 6;
    end
    assert(strcmp(get_param(current_map, 'mem_type'), memory));
    assert(strcmp(get_param(map_mod, 'distributed_mem'), memory));
    lines = get_param(current_map, 'LineHandles');
    assert(numel(lines.Inport) == inputs && all(lines.Inport ~= -1));
end

double_reorder = [model '/double_reorder'];
add_block('casper_library_reorder/reorder', double_reorder, 'map', '[1 0 3 2]', ...
    'double_buffer', '1', 'bram_latency', '1');
buffer = [double_reorder '/dbl_buffer0'];
set_param(buffer, 'LinkStatus', 'inactive');
ram0 = [buffer '/bram0'];
ram1 = [buffer '/bram1'];
set_param(ram0, 'distributed_mem', 'Distributed memory', 'Tag', 'existing RAM tag');
set_param(ram1, 'Tag', 'second RAM tag');
set_param(double_reorder, 'bram_latency', '0');
assert(strcmp(get_param(buffer, 'csp_latency'), '0'));
assert(strcmp(get_param(ram1, 'distributed_mem'), 'Distributed memory'));
set_param(double_reorder, 'bram_latency', '1');
assert(strcmp(get_param(buffer, 'csp_latency'), '1'));
assert(strcmp(get_param(ram0, 'distributed_mem'), 'Distributed memory'));
assert(strcmp(get_param(ram0, 'Tag'), 'existing RAM tag'));
assert(strcmp(get_param(ram1, 'distributed_mem'), 'Block RAM'));
assert(strcmp(get_param(ram1, 'Tag'), 'second RAM tag'));

lanes = [model '/lanes'];
add_block('casper_library_ffts/fft_unscrambler', lanes, 'FFTSize', '6', ...
    'n_inputs', 'true', 'n_streams', '1');
assert(strcmp(get_param([lanes '/square_transposer'], 'n_inputs'), '1'));
assert(getSimulinkBlockHandle([lanes '/in01']) ~= -1);
fft_unscrambler_init(lanes, 'FFTSize', 0, 'n_inputs', false);
assert(getSimulinkBlockHandle([lanes '/in01']) ~= -1);
try
    fft_unscrambler_init(lanes, 'FFTSize', 6, 'n_inputs', false);
    error('Zero lane exponent passed validation.');
catch ex
    assert(any(strcmp({ex.stack.name}, 'positive_dimension')), ex.message);
end

delay = [model '/delay'];
add_block('casper_library_delays/delay_bram', delay, 'DelayLen', '64', 'bram_latency', '2');
check_cached_latency(@(lat) delay_bram_init(delay, 'DelayLen', 64, 'bram_latency', lat), ...
    delay, 'delay_bram_address_count');
check_cached_latency(@(lat) bi_real_unscr_4x_init(unscr, 'FFTSize', 7, 'bram_latency', lat), ...
    unscr, 'delay_bram_address_count');
delay_bram_init(delay, 'DelayLen', 0, 'bram_latency', 2 + eps(2));
bi_real_unscr_4x_init(unscr, 'FFTSize', 0, 'bram_latency', 2 + eps(2));
assert(getSimulinkBlockHandle([delay '/ram']) == -1);
assert(getSimulinkBlockHandle([unscr '/delay0']) == -1);
end

function check_cached_latency(draw, blk, validator)
draw(2);
adjacent = 2 + eps(2);
assert(strcmp(mat2str(2), mat2str(adjacent)));
for cached = [true false]
    if ~cached
        set_param(blk, 'UserData', []);
    end
    state = get_param(blk, 'UserData');
    try
        draw(adjacent);
    catch ex
        assert(any(strcmp({ex.stack.name}, validator)) && contains(ex.message, 'bram_latency'), ex.message);
        assert(isequal(state, get_param(blk, 'UserData')));
        continue;
    end
    error('Fractional BRAM latency passed validation.');
end
end
