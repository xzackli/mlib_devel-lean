function test_convert_linked_rounding()
% Run in a CASPER Vitis Model Composer session. All diagrams are transient.
load_system('casper_library_misc');
load_system('xbsIndex_r4');
tmp_dir = tempname;
mkdir(tmp_dir);
[~, name] = fileparts(tmp_dir);
backing = [name '_source'];
lib = [name '_lib'];
mdl = [name '_mdl'];
addpath(tmp_dir);
cleanup = onCleanup(@() close_fixture(tmp_dir, mdl, lib, backing));
new_system(backing, 'Library');
set_param(backing, 'Lock', 'off');

% Apply the ordinary mask to an editable stock definition before creating links.
definition = [backing '/convert'];
add_block('casper_library_misc/convert', definition, 'CopyOption', 'nolink', 'quantization', 'Truncate');
assert(strcmp(get_param(definition, 'StaticLinkStatus'), 'none'));
assert(getSimulinkBlockHandle([definition '/parity_input']) == -1);
modes = {'Truncate', 'Round  (unbiased: Even Values)', 'Round  (unbiased: Odd Values)'};
set_param(definition, 'bin_pt_in', '8', 'bin_pt_out', '0', 'n_bits_out', '8', ...
    'csp_latency', '0', 'quantization', modes{2});
assert(strcmp(get_param([definition '/bit'], 'bit0'), '8'));
assert(strcmp(get_param([definition '/almost_half'], 'const'), '255'));
assert(strcmp(get_param(definition, 'MaskSelfModifiable'), 'on'));
set_param(definition, 'bin_pt_out', 'false');
save_system(backing, fullfile(tmp_dir, [backing '.slx']));
set_param(backing, 'Lock', 'on');

new_system(lib, 'Library');
set_param(lib, 'Lock', 'off');
for m = 1:numel(modes)
    wrapper = sprintf('%s/case%d', lib, m);
    add_block('built-in/Subsystem', wrapper);
    mask = Simulink.Mask.create(wrapper);
    mask.addParameter('Type', 'edit', 'Name', 'input_point', 'Value', '1');
    add_block('built-in/Inport', [wrapper '/in']);
    add_block(definition, [wrapper '/convert'], 'bin_pt_in', 'input_point', ...
        'quantization', modes{m});
    add_block('built-in/Outport', [wrapper '/out']);
    add_line(wrapper, 'in/1', 'convert/1');
    add_line(wrapper, 'convert/1', 'out/1');
end
save_system(lib, fullfile(tmp_dir, [lib '.slx']));
set_param(lib, 'Lock', 'on');

new_system(mdl);
load_system('vmcUtilities');
add_block('vmcUtilities/Vitis Model Composer Hub', [mdl '/Hub']);
sample = [mdl '/sample'];
add_block('xbsIndex_r4/Constant', sample, ...
    'gui_display_data_type', 'Fixed-point', 'arith_type', 'Signed (2''s comp)', ...
    'n_bits', '5', 'bin_pt', '1', 'explicit_period', 'on', 'period', '1');
set_param(mdl, 'Solver', 'FixedStepDiscrete', 'FixedStep', '1', 'StopTime', '2');

for m = 1:numel(modes)
    name = sprintf('case%d', m);
    add_block([lib '/' name], [mdl '/' name]);
    add_block('xbsIndex_r4/Gateway Out', [mdl '/' name '_out']);
    add_block('simulink/Sinks/To Workspace', [mdl '/' name '_log'], ...
        'VariableName', name, 'SaveFormat', 'Array');
    add_line(mdl, 'sample/1', [name '/1']);
    add_line(mdl, [name '/1'], [name '_out/1']);
    add_line(mdl, [name '_out/1'], [name '_log/1']);
end

save_system(mdl, fullfile(tmp_dir, [mdl '.slx']));
vmchub_set_param([mdl '/Hub'], mdl, 'SelectHardware', 'xczu48dr-ffvg1517-2-e');

for format = [8 16; 1 5; 54 58; 54 54; 0 5].'
    point = format(1);
    width = format(2);
    set_param(sample, 'const', '0', 'bin_pt', num2str(point), 'n_bits', num2str(width));
    input_point = num2str(point);
    if point == 1
        input_point = 'true';
    end
    for m = 1:numel(modes)
        set_param(sprintf('%s/case%d', mdl, m), 'input_point', input_point);
    end
    set_param(mdl, 'SimulationCommand', 'update');
    for m = 1:numel(modes)
        parent = sprintf('%s/case%d', mdl, m);
        dut = [parent '/convert'];
        assert(strcmp(get_param(parent, 'LinkStatus'), 'resolved'));
        wrapper = sprintf('%s/case%d', lib, m);
        assert(strcmp(get_param(parent, 'ReferenceBlock'), wrapper));
        assert(strcmp(get_param([wrapper '/convert'], 'ReferenceBlock'), definition));
        link = get_param(dut, 'LinkStatus');
        assert(any(strcmp(link, {'resolved', 'implicit'})));
        if strcmp(link, 'resolved')
            assert(strcmp(get_param(dut, 'ReferenceBlock'), definition));
        end
        assert(strcmp(get_param(dut, 'MaskSelfModifiable'), 'on'));
        assert(strcmp(get_param([dut '/adder'], 'quantization'), 'Truncate'));
        assert(strcmp(get_param([dut '/adder'], 'n_bits'), '8'));
        assert(str2double(get_param([dut '/bias_widen'], 'n_bits')) == point+1);
        tweak = {'NOR', 'AND', 'XOR'};
        if point == 0
            assert(strcmp(get_param([dut '/tweak_op'], 'logical_function'), 'NOR'));
            assert(strcmp(get_param([dut '/almost_half'], 'const'), '0'));
        else
            assert(strcmp(get_param([dut '/tweak_op'], 'logical_function'), tweak{m}));
        end
        if point > 0 && m > 1
            assert(str2double(get_param([dut '/bit'], 'bit0')) == point);
            if point == 54
                assert(strcmp(get_param([dut '/almost_half'], 'const'), '-1'));
                assert(strcmp(get_param([dut '/almost_half'], 'n_bits'), '54'));
            end
        end
    end
    samples = [-1.5 -0.5 0.5 1.5];
    expected = [-2 -1 0 1; -2 0 0 2; -1 -1 1 1];
    if width == point
        samples = -0.5;
        expected = expected(:,2);
    elseif point == 0
        samples = [-1 1];
        expected = repmat(samples, 3, 1);
    end
    for i = 1:numel(samples)
        set_param(sample, 'const', num2str(samples(i)));
        result = sim(mdl, 'ReturnWorkspaceOutputs', 'on');
        for m = 1:numel(modes)
            data = result.get(sprintf('case%d', m));
            assert(double(data(end)) == expected(m,i));
        end
    end
end
% A subsequent explicit migration of the same source must be idempotent.
set_param(backing, 'Lock', 'off');
upgrade_convert_bias(definition);
assert(strcmp(get_param([definition '/almost_half'], 'const'), '255'));
end

function close_fixture(tmp_dir, varargin)
for k = 1:numel(varargin)
    if bdIsLoaded(varargin{k})
        close_system(varargin{k}, 0);
    end
end
rmpath(tmp_dir);
rmdir(tmp_dir, 's');
end
