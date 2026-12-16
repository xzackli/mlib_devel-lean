function test_bus_mult_redraw()
% Exercise the same multiplier instance in a CASPER Vitis Model Composer session.
[mdl, cleanup] = new_vmc_test_model();
dut = [mdl '/bus_mult'];
sample = [mdl '/sample'];
add_block('casper_library_bus/bus_mult', dut, 'cmplx_a', 'on', 'cmplx_b', 'on', ...
    'n_bits_a', '32', 'bin_pt_a', '0', 'n_bits_b', '32', 'bin_pt_b', '0', ...
    'n_bits_out', '32', 'bin_pt_out', '0', 'misc', 'on', 'fan_latency', '1', ...
    'mult_latency', '3', 'add_latency', '1', 'conv_latency', '1', ...
    'multiplier_implementation', 'embedded multiplier core', 'pipeline_latency', '2');
add_constant_input(mdl, 'sample', 64, 2^32);
add_constant_input(mdl, 'misc', 1, 1);
add_block('xbsIndex_r4/Gateway Out', [mdl '/misc_out']);
add_block('built-in/Terminator', [mdl '/term']);
% Split the result in the FPGA domain so even a double-valued Gateway Out
% preserves every bit of the packed complex product.
for word = 0:1
    name = sprintf('word%d', word);
    add_block('xbsIndex_r4/Slice', [mdl '/' name], ...
        'mode', 'Lower Bit Location + Width', 'base0', 'LSB of Input', ...
        'bit0', num2str(32*word), 'nbits', '32');
    add_block('xbsIndex_r4/Gateway Out', [mdl '/' name '_out']);
    add_block('simulink/Sinks/To Workspace', [mdl '/' name '_log'], ...
        'VariableName', name, 'SaveFormat', 'Array');
    add_line(mdl, 'bus_mult/1', [name '/1']);
    add_line(mdl, [name '/1'], [name '_out/1']);
    add_line(mdl, [name '_out/1'], [name '_log/1']);
end
add_line(mdl, 'sample/1', 'bus_mult/1');
add_line(mdl, 'sample/1', 'bus_mult/2');
add_line(mdl, 'misc/1', 'bus_mult/3');
add_line(mdl, 'bus_mult/2', 'misc_out/1');
add_line(mdl, 'misc_out/1', 'term/1');
set_param(mdl, 'Solver', 'FixedStepDiscrete', 'FixedStep', '1', 'StopTime', '12');

% Retain a fixed-only cmult under the mult%d name that every product child
% had before cmult%d. The redraw must replace it rather than reuse its mask.
set_param(mdl, 'SimulationCommand', 'update');
child = [dut '/cmult1'];
legacy = [dut '/mult1'];
set_param(child, 'LinkStatus', 'inactive');
set_param(child, 'MaskInitialization', '');
mask = Simulink.Mask.get(child);
fields = {'floating_point', 'float_type', 'exp_width', 'frac_width', 'pipeline_cmult_en', 'pipeline_latency'};
for k = 1:numel(fields)
    mask.removeParameter(fields{k});
end
set_param(child, 'Name', 'mult1');
assert(getSimulinkBlockHandle(child) == -1);
assert(strcmp(get_param(legacy, 'AncestorBlock'), 'casper_library_multipliers/cmult'));
assert(~any(ismember(fields, get_param(legacy, 'MaskNames'))));
restore_previous_draw(dut);

for draw = 1:3
    mode = 'off';
    bits = 2^32; % packed integer (1, 0)
    if draw == 2
        mode = 'on';
        bits = hex2dec('3F800000') * 2^32; % packed Single (1.0, 0.0)
    end
    set_constant_value(mdl, 'sample', bits);
    set_param(dut, 'floating_point', mode, 'pipeline_cmult_en', mode);
    result = sim(mdl, 'ReturnWorkspaceOutputs', 'on');
    hi = result.get('word1');
    lo = result.get('word0');
    assert(double(hi(end)) == bits / 2^32 && double(lo(end)) == 0);
    assert(getSimulinkBlockHandle(legacy) == -1);
    assert(strcmp(get_param(child, 'floating_point'), mode));
    if draw == 2
        assert(strcmp(get_param([dut '/dmisc'], 'latency'), '7'));
        for i = 0:3
            stage = sprintf('%s/cmult1/pipeline%d', dut, i);
            assert(strcmp(get_param(stage, 'csp_latency'), '2'));
            assert(getSimulinkBlockHandle([stage '/Register1']) ~= -1);
        end
    else
        assert(strcmp(get_param(child, 'pipeline_cmult_en'), 'off'));
        assert(strcmp(get_param(child, 'pipeline_latency'), '0'));
        assert(strcmp(get_param([dut '/dmisc'], 'latency'), '6'));
        assert(getSimulinkBlockHandle([dut '/cmult1/pipeline0']) == -1);
    end
end

% The remaining redraws have narrower output formats.
for word = 0:1
    set_param(sprintf('%s/word%d', mdl, word), 'bit0', '0', 'nbits', '1');
end

set_param(dut, 'cmplx_a', 'off', 'cmplx_b', 'off', 'n_bits_a', '[16 16 16 16]', ...
    'n_bits_b', '[16 16 16 16]', 'n_bits_out', '[8 12]');
set_param(mdl, 'SimulationCommand', 'update');
widths = zeros(1, 4);
for i = 1:4
    widths(i) = str2double(get_param(sprintf('%s/scalar_mult%d', dut, i), 'n_bits'));
end
assert(isequal(widths, [8 12 8 12]));

set_param(dut, 'n_bits_a', '[32 32]', 'n_bits_b', '[32 32]', ...
    'quantization', '[0 2]', 'overflow', '[0 1]');
set_param(mdl, 'SimulationCommand', 'update');
set_constant_value(mdl, 'sample', 1);
set_param(sample, 'n_bits', '32');
set_param(dut, 'floating_point', 'on', 'pipeline_cmult_en', 'on');
set_param(mdl, 'SimulationCommand', 'update');
assert(strcmp(get_param([dut '/scalar_mult1'], 'precision'), 'Full'));
assert(strcmp(get_param([dut '/scalar_mult1'], 'quantization'), 'Truncate'));
assert(getSimulinkBlockHandle([dut '/scalar_mult1_cast']) == -1);
assert(strcmp(get_param([dut '/dmisc'], 'latency'), '4'));
assert(strcmp(get_param(dut, 'quantization'), '[0 2]'));
assert(strcmp(get_param(dut, 'overflow'), '[0 1]'));

set_param(dut, 'quantization', '2', 'overflow', '1');
set_param(mdl, 'SimulationCommand', 'update');
assert(strcmp(get_param([dut '/scalar_mult1'], 'precision'), 'Full'));
assert(strcmp(get_param([dut '/scalar_mult1'], 'quantization'), 'Truncate'));
assert(strcmp(get_param([dut '/scalar_mult1'], 'overflow'), 'Wrap'));
assert(getSimulinkBlockHandle([dut '/scalar_mult1_cast']) == -1);
saved = get_param(dut, 'UserData');
assert(isequal(saved.parameters.quantization, 2) && isequal(saved.parameters.overflow, 1));
assert(strcmp(get_param(dut, 'quantization'), '2'));
assert(strcmp(get_param(dut, 'overflow'), '1'));

set_param(sample, 'n_bits', '64');
set_param(dut, 'floating_point', 'off', 'quantization', '[0 2]', 'overflow', '[0 1]');
set_param(mdl, 'SimulationCommand', 'update');
assert(strcmp(get_param([dut '/scalar_mult1'], 'precision'), 'User Defined'));
assert(strcmp(get_param([dut '/scalar_mult1'], 'quantization'), 'Truncate'));
assert(getSimulinkBlockHandle([dut '/scalar_mult1_cast']) == -1);
assert(strcmp(get_param([dut '/scalar_mult2'], 'precision'), 'Full'));
cast_blk = [dut '/scalar_mult2_cast'];
assert(strcmp(get_param(cast_blk, 'quantization'), 'Round  (unbiased: Even Values)'));
assert(strcmp(get_param(cast_blk, 'overflow'), 'Saturate'));
assert(strcmp(get_param(cast_blk, 'latency'), '0'));
assert(strcmp(get_param(cast_blk, 'arith_type'), 'Signed  (2''s comp)'));
assert(strcmp(get_param(cast_blk, 'n_bits'), '12') && strcmp(get_param(cast_blk, 'bin_pt'), '0'));
ports = get_param(cast_blk, 'PortHandles');
src = get_param(get_param(ports.Inport(1), 'Line'), 'SrcPortHandle');
assert(strcmp(get_param(src, 'Parent'), [dut '/scalar_mult2']));
dst = get_param(get_param(ports.Outport(1), 'Line'), 'DstPortHandle');
assert(isscalar(dst) && strcmp(get_param(dst, 'Parent'), [dut '/a*b_bussify']));
assert(get_param(dst, 'PortNumber') == 2);

% Drive both lanes with 1.5 and give B independent packed operands.
% The low word rounds ties to even and the high word truncates.
add_constant_input(mdl, 'sample_b', 64, 2^32+1);
delete_line(mdl, 'sample/1', 'bus_mult/2');
add_line(mdl, 'sample_b/1', 'bus_mult/2');
set_constant_value(mdl, 'sample', 3*(2^32+1));
set_param(dut, 'bin_pt_a', '1');
set_param([mdl '/word0'], 'nbits', '12');
set_param([mdl '/word1'], 'bit0', '12', 'nbits', '8');
ties = [1 2 1; 3 4 4]; % B, expected rounded, expected truncated
for k = 1:size(ties, 1)
    set_constant_value(mdl, 'sample_b', ties(k,1)*(2^32+1));
    result = sim(mdl, 'ReturnWorkspaceOutputs', 'on');
    rounded = result.get('word0');
    truncated = result.get('word1');
    assert(isequal([double(rounded(end)), double(truncated(end))], ties(k,2:3)));
end
set_param([mdl '/word0'], 'nbits', '1');
set_param([mdl '/word1'], 'bit0', '0', 'nbits', '1');
set_param(dut, 'bin_pt_a', '0');
set_constant_value(mdl, 'sample', 1);
delete_line(mdl, 'sample_b/1', 'bus_mult/2');
delete_block([mdl '/sample_b']);
delete_block([mdl '/sample_b_in']);
add_line(mdl, 'sample/1', 'bus_mult/2');

% Recreate the pre-versioned fixed cache and its interleaved gain wiring.
set_param(dut, 'cmplx_b', 'on', 'n_bits_b', '[16 16]', 'max_fanout', '1');
set_param(mdl, 'SimulationCommand', 'update');
fresh = [mdl '/fresh'];
add_block('casper_library_bus/bus_mult', fresh);
set_param(fresh, 'MaskValues', get_param(dut, 'MaskValues'));

wire_saved_ports(dut, 1, 1:4);
mask_args = restore_previous_draw(dut);
bus_mult_init(fresh, mask_args{:});
expected_ports = source_ports(fresh, 1, 4);
assert(isequal(expected_ports, [1 3 2 4]));
bus_mult_init(dut, mask_args{:});
assert(isequal(source_ports(dut, 1, 4), expected_ports));
check_mixed_products([2 3], [1 1 2 2; 1 2 1 2], [4 1]);
check_mixed_products([2 3], [1 2 1 2; 1 1 2 2; 1 2 1 2; 1 2 1 2], [2 4 1 2]);
check_mixed_products([2 3], [1 2 1 2; 1 2 1 2; 1 1 2 2; 1 2 1 2], [2 1 4 2], [1 1 2 2 3 3 4 4]);
check_mixed_products([2 3], [1 2 1 2], 2, [1 1 3 3 2 2 4 4], 6);
check_mixed_products([2 3], [1 2 1 2], 2, [2 2 1 1 4 4 3 3], 8);
check_mixed_products([1 2 3 4; 1 2 3 6], [1 2 2 3 4; 1 2 3 4 1; 1 2 2 3 4], [3 1 4]);
check_mixed_products([1 2], [1 2 2], 3);
check_mixed_export();
end

function add_constant_input(mdl, name, width, value)
% A discrete Simulink source and Gateway In establish the VMC sample time.
add_block('simulink/Sources/Constant', [mdl '/' name '_in'], 'SampleTime', '1');
set_constant_value(mdl, name, value);
add_block('xbsIndex_r4/Gateway In', [mdl '/' name], ...
    'gui_display_data_type', 'Fixed-point', 'arith_type', 'Unsigned', ...
    'n_bits', num2str(width), 'bin_pt', '0', 'period', '1');
add_line(mdl, [name '_in/1'], [name '/1']);
end

function set_constant_value(mdl, name, value)
% All packed stimulus words in this fixture are exactly representable as doubles.
set_param([mdl '/' name '_in'], 'Value', sprintf('%.0f', value));
end

function numbers = source_ports(dut, port, count)
numbers = zeros(1, count);
side = 'ab';
for i = 1:count
    ports = get_param(sprintf('%s/scalar_mult%d', dut, i), 'PortHandles');
    line = get_param(ports.Inport(port), 'Line');
    src = get_param(line, 'SrcPortHandle');
    assert(strcmp(get_param(src, 'Parent'), [dut '/' side(port) '_debus']));
    numbers(i) = get_param(src, 'PortNumber');
end
end

function wire_saved_ports(dut, port, legacy_ports)
sides = 'ab';
drawn = source_ports(dut, port, numel(legacy_ports));
for i = find(drawn ~= legacy_ports)
    dst = sprintf('scalar_mult%d/%d', i, port);
    delete_line(dut, sprintf('%s_debus/%d', sides(port), drawn(i)), dst);
    add_line(dut, sprintf('%s_debus/%d', sides(port), legacy_ports(i)), dst);
end
assert(isequal(source_ports(dut, port, numel(legacy_ports)), legacy_ports));
end

function check_mixed_products(gains, expected_lanes, fanouts, legacy_ports, varargin)
[mdl, cleanup] = new_vmc_test_model();
ng = size(gains, 2);
nc = size(expected_lanes, 2);
assert(size(expected_lanes, 1) == numel(fanouts));
add_mixed_products([mdl '/products'], ng, nc, fanouts(1));
add_mixed_testbench(mdl, ng, nc);
sides = 'ab';
if nargin >= 4
    set_param(mdl, 'SimulationCommand', 'update');
    for port = 1:2
        dut = sprintf('%s/products/gain_at_%d', mdl, port);
        assert(str2double(get_param(dut, 'max_fanout')) == 2);
        wire_saved_ports(dut, port, legacy_ports);
        restore_previous_draw(dut, varargin{:});
    end
end
for f = 1:numel(fanouts)
    fanout = fanouts(f);
    for port = 1:2
        set_param(sprintf('%s/products/gain_at_%d', mdl, port), 'max_fanout', num2str(fanout));
    end
    for draw = 1:size(gains, 1)
        g = gains(draw, :);
        set_constant_value(mdl, 'gain', hex2dec(sprintf('%02X', g)));
        % Each product is two four-bit components. Both equal the real gain.
        expected = hex2dec(sprintf('%02X', 17*g(expected_lanes(f, :))));
        check_mixed_output(mdl, expected, nc, fanout);
    end
end
if ng == 2 && nc == 4 && fanouts(end) == 2
    % Each row specifies fanout, component width, packed word and gain port uses.
    % With gains [2 3], fanout 4 reads gains [1 1 2 2] and fanout 2 reads [1 2 1 2].
    assert(isequal(gains, [2 3]));
    draws = {
        4,  8, hex2dec('22223333'), [4 4]
        4, 16, hex2dec('2233'),     [2 2]
        4,  8, hex2dec('22223333'), [4 4]
        2,  8, hex2dec('22332233'), [2 2 2 2]
        2, 16, hex2dec('2233'),     [2 2]
        2,  8, hex2dec('22332233'), [2 2 2 2]
    };
    for draw = 1:size(draws, 1)
        [fanout, width, word, gain_uses] = draws{draw, :};
        count = 64 / (2*width);
        for port = 1:2
            dut = sprintf('%s/products/gain_at_%d', mdl, port);
            if draw == 2 && isequal(varargin, {8})
                % First redraw of a saved instance resizes its nondefault wiring.
                restore_previous_draw(dut, 8);
            end
            side = sides(3-port);
            set_param(dut, 'max_fanout', num2str(fanout), ['n_bits_' side], num2str(width), ...
                ['bin_pt_' side], mat2str(zeros(1,count)));
        end
        % The four concatenated 16-bit words still encode 1+j in every lane.
        if width == 16
            set_constant_value(mdl, 'one', 1);
        else
            set_constant_value(mdl, 'one', 257);
        end
        check_mixed_output(mdl, word, count, fanout, gain_uses);
    end
end
if ng == 2 && nc == 3
    check_descriptor_shapes(mdl);
end
end

function add_mixed_products(products, ng, nc, fanout)
add_block('built-in/Subsystem', products);
sides = 'ab';
for port = 1:2
    dut = sprintf('gain_at_%d', port);
    real_side = sides(port);
    complex_side = sides(3-port);
    add_block('casper_library_bus/bus_mult', [products '/' dut], ...
        ['cmplx_' real_side], 'off', ['n_bits_' real_side], '8', ...
        ['bin_pt_' real_side], mat2str(zeros(1,ng)), ['type_' real_side], 'true', ...
        ['cmplx_' complex_side], 'on', ['n_bits_' complex_side], '8', ...
        ['bin_pt_' complex_side], mat2str(zeros(1,nc)), ['type_' complex_side], '1', ...
        'n_bits_out', '4', 'bin_pt_out', '0', 'type_out', '1', ...
        'quantization', '0', 'overflow', '0', 'misc', 'off', 'fan_latency', '0', ...
        'max_fanout', num2str(fanout));
    gain = sprintf('in%d_gain', 2*port-1);
    lanes = sprintf('in%d_lanes', 2*port);
    out = sprintf('out%d', port);
    add_block('built-in/Inport', [products '/' gain], 'Port', num2str(2*port-1));
    add_block('built-in/Inport', [products '/' lanes], 'Port', num2str(2*port));
    add_block('built-in/Outport', [products '/' out], 'Port', num2str(port));
    add_line(products, [gain '/1'], sprintf('%s/%d', dut, port));
    add_line(products, [lanes '/1'], sprintf('%s/%d', dut, 3-port));
    add_line(products, [dut '/1'], [out '/1']);
end
end

function add_mixed_testbench(mdl, ng, nc)
add_constant_input(mdl, 'gain', 8*ng, 0);
add_constant_input(mdl, 'one', 16, 257);
add_block('xbsIndex_r4/Concat', [mdl '/lanes'], 'num_inputs', num2str(nc));
for lane = 1:nc
    add_line(mdl, 'one/1', sprintf('lanes/%d', lane));
end
for port = 1:2
    dut = sprintf('gain_at_%d', port);
    add_line(mdl, 'gain/1', sprintf('products/%d', 2*port-1));
    add_line(mdl, 'lanes/1', sprintf('products/%d', 2*port));
    add_block('xbsIndex_r4/Gateway Out', [mdl '/' dut '_out']);
    add_block('simulink/Sinks/To Workspace', [mdl '/' dut '_log'], 'VariableName', dut, 'SaveFormat', 'Array');
    add_line(mdl, sprintf('products/%d', port), [dut '_out/1']);
    add_line(mdl, [dut '_out/1'], [dut '_log/1']);
end
set_param(mdl, 'Solver', 'FixedStepDiscrete', 'FixedStep', '1', 'StopTime', '12');
end

function check_mixed_output(mdl, expected, count, fanout, gain_uses)
result = sim(mdl, 'ReturnWorkspaceOutputs', 'on');
sides = 'ab';
for port = 1:2
    name = sprintf('gain_at_%d', port);
    samples = result.get(name);
    assert(double(samples(end)) == expected);
    for input = 1:2
        physical = source_ports([mdl '/products/' name], input, 2*count);
        handles = get_param([mdl '/products/' name '/' sides(input) '_debus'], 'PortHandles');
        uses = accumarray(physical(:), 1, [numel(handles.Outport) 1]);
        assert(max(uses) <= fanout);
        if nargin == 5
            expected_uses = ones(2*count, 1);
            if input == port, expected_uses = gain_uses(:); end
            assert(isequal(uses, expected_uses));
        end
    end
end
end

function check_mixed_export()
[mdl, close_source] = new_vmc_test_model();
products = [mdl '/products'];
add_mixed_products(products, 2, 4, 2);
add_mixed_testbench(mdl, 2, 4);
gain_word = hex2dec('0203');
set_constant_value(mdl, 'gain', gain_word);
check_mixed_output(mdl, hex2dec('22332233'), 4, 2, [2 2 2 2]);
for port = 1:2
    dut = sprintf('%s/gain_at_%d', products, port);
    set_param(dut, 'max_fanout', '4');
    assert(strcmp(get_param(dut, 'StaticLinkStatus'), 'inactive'));
end
expected = hex2dec('22223333');
check_mixed_output(mdl, expected, 4, 4, [4 4]);

folder = tempname;
mkdir(folder);
addpath(folder);
cleanup = onCleanup(@() remove_export(folder));
[~, name] = fileparts(folder);
name = [name '_rebuild'];
script = strrep(fullfile(folder, name), filesep, '/');
mdl2m(products, 'subsystem', 'on', 'script_name', script);
rehash;
[rebuilt, close_rebuilt] = new_vmc_test_model();
add_block('built-in/Subsystem', [rebuilt '/products']);
feval(name, [rebuilt '/products']);
add_mixed_testbench(rebuilt, 2, 4);
set_constant_value(rebuilt, 'gain', gain_word);
check_mixed_output(rebuilt, expected, 4, 4, [4 4]);
end

function remove_export(folder)
rmpath(folder);
rmdir(folder, 's');
end

function check_descriptor_shapes(mdl)
sides = 'ab';
for shape = 1:2
    % First exercise a two-width real bus and three-point complex bus with
    % scalar companions. Then use distinct values in all six descriptors.
    for varied = 0:1
        real_fields = {[8 8], 0, true};
        complex_fields = {8, [0 0 0], true};
        if varied
            real_fields = {[7 9], [1 2], logical([0 1])};
            complex_fields = {[7 8 9], [0 1 2], logical([1 0 1])};
        end
        for port = 1:2
            dut = sprintf('%s/products/gain_at_%d', mdl, port);
            formats = {};
            for input = 1:2
                fields = real_fields;
                if input ~= port, fields = complex_fields; end
                if shape == 2, fields = cellfun(@transpose, fields, 'UniformOutput', false); end
                side = sides(input);
                formats = [formats, {['n_bits_' side], ['uint8(' mat2str(fields{1}) ')'], ...
                    ['bin_pt_' side], ['uint16(' mat2str(fields{2}) ')'], ...
                    ['type_' side], mat2str(fields{3})}];
            end
            set_param(dut, formats{:});
        end
        set_param(mdl, 'SimulationCommand', 'update');
        keys = {'outputWidth', 'outputBinaryPt', 'outputArithmeticType'};
        for port = 1:2
            for input = 1:2
                debus = sprintf('%s/products/gain_at_%d/%s_debus', mdl, port, sides(input));
                handles = get_param(debus, 'PortHandles');
                for field = 1:3
                    if input == port
                        expected = repmat(double(real_fields{field}) .* ones(1,2), 1, 2);
                    else
                        expected = repelem(double(complex_fields{field}) .* ones(1,3), 2);
                    end
                    actual = slResolve(get_param(debus, keys{field}), debus);
                    assert(isequal(actual, expected) && numel(actual) == numel(handles.Outport));
                end
            end
        end
    end
end
end
