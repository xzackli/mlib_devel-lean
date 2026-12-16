function test_twiddle_pipeline_redraw()
% Compare a retained float-to-fixed twiddle to a fresh fixed twiddle.
[mdl, cleanup] = new_vmc_test_model();
source = 'casper_library_ffts_twiddle/twiddle_general';
params = {'n_inputs', '1', 'FFTSize', '3', 'Coeffs', '2', 'async', 'off', ...
    'use_hdl', 'off', 'use_embedded', 'on', 'mult_latency', '2', ...
    'add_latency', '1', 'conv_latency', '2'};
retained = [mdl '/retained'];
add_block(source, retained, params{:}, 'input_bit_width', '32', ...
    'floating_point', 'on', 'mult_pipe_latency', '2');

% Drive the packed word and marker explicitly on the same clock tick.
% The fixed input is 0.25 + 0i (8-bit components, binary point 7).
stimulus = [0 0 0; 8 32*256 1; 9 0 0];
names = {'data', 'sync'};
for k = 1:numel(names)
    name = names{k};
    add_block('simulink/Sources/From Workspace', [mdl '/' name '_in'], ...
        'VariableName', mat2str(stimulus(:, [1 k+1])), 'SampleTime', '1', ...
        'Interpolate', 'off', 'OutputAfterFinalValue', 'Holding final value');
end
add_block('xbsIndex_r4/Gateway In', [mdl '/data'], ...
    'gui_display_data_type', 'Fixed-point', 'arith_type', 'Unsigned', ...
    'n_bits', '64', 'bin_pt', '0', 'period', '1');
add_block('xbsIndex_r4/Gateway In', [mdl '/sync'], ...
    'gui_display_data_type', 'Boolean', 'arith_type', 'Boolean', 'period', '1');
add_line(mdl, 'data_in/1', 'data/1');
add_line(mdl, 'sync_in/1', 'sync/1');
add_line(mdl, 'data/1', 'retained/1');
add_line(mdl, 'data/1', 'retained/2');
add_line(mdl, 'sync/1', 'retained/3');
set_param(mdl, 'Solver', 'FixedStepDiscrete', 'FixedStep', '1', 'StopTime', '32');
set_param(mdl, 'SimulationCommand', 'update');
child = [retained '/bus_mult'];
handle = get_param(child, 'Handle');
assert(strcmp(get_param(child, 'pipeline_latency'), '2'));
fixed = {'floating_point', 'off', 'input_bit_width', '8', 'coeff_bit_width', '8', ...
    'bin_pt_in', '7', 'mult_pipe_latency', '0'};
set_param([mdl '/data'], 'n_bits', '16');
set_param(retained, fixed{:});
add_block(source, [mdl '/fresh'], params{:}, fixed{:});
add_line(mdl, 'data/1', 'fresh/1');
add_line(mdl, 'data/1', 'fresh/2');
add_line(mdl, 'sync/1', 'fresh/3');
for tag = {'saved_rotator', 'fresh_rotator', 'upgraded_rotator'}
    name = tag{1};
    add_block('casper_library_ffts_twiddle/twiddle_coeff_1', [mdl '/' name], ...
        'n_inputs', '1', 'input_bit_width', '8', 'bin_pt_in', '7', ...
        'mult_latency', '2', 'add_latency', '1', 'conv_latency', '2');
    add_line(mdl, 'data/1', [name '/1']);
    add_line(mdl, 'data/1', [name '/2']);
    add_line(mdl, 'sync/1', [name '/3']);
end
set_param(mdl, 'SimulationCommand', 'update');
assert(get_param(child, 'Handle') == handle);
rotator = [mdl '/saved_rotator'];
negate = [rotator '/negate_real'];
values = get_param(rotator, 'MaskValues');
old_latency = '1+mult_latency+add_latency+conv_latency';
for name = {'dsync', 'da', 'db'}
    set_param([rotator '/' name{1}], 'latency', old_latency);
end
set_param(negate, 'csp_latency', old_latency);
restore_previous_draw(rotator, 2);
set_param(mdl, 'SimulationCommand', 'update');
assert(isequal(get_param(rotator, 'MaskValues'), values));
check_rotator_latency(rotator);

% Recreate a retained negate missing the current mask schema. R2025a reserves
% latency on SubSystems, so exercise the replacement fallback.
set_param(negate, 'LinkStatus', 'inactive');
set_param(negate, 'MaskInitialization', '');
mask = Simulink.Mask.get(negate);
fields = {'floating_point', 'float_type', 'exp_width', 'frac_width', 'n_vectors', 'csp_latency'};
for k = 1:numel(fields)
    mask.removeParameter(fields{k});
end
legacy_tag = 'obsolete_negate_mask';
set_param(negate, 'Tag', legacy_tag);
assert(strcmp(get_param(negate, 'AncestorBlock'), 'casper_library_bus/bus_negate'));
assert(~any(ismember([fields, {'latency'}], get_param(negate, 'MaskNames'))));
restore_previous_draw(rotator, 2);

upgraded_rotator = [mdl '/upgraded_rotator'];
legacy_negate = [upgraded_rotator '/negate_real'];
load_saved_negate(legacy_negate);
assert(strcmp(get_param(legacy_negate, 'StaticLinkStatus'), 'inactive'));
assert(strcmp(get_param(legacy_negate, 'AncestorBlock'), 'casper_library_bus/bus_negate'));
legacy_fields = get_param(legacy_negate, 'MaskNames');
assert(any(strcmp(legacy_fields, 'latency')));
assert(~any(ismember({'floating_point', 'csp_latency'}, legacy_fields)));
restore_previous_draw(upgraded_rotator, 2);

for tag = {'retained', 'fresh'}
    dut = [mdl '/' tag{1} '/bus_mult'];
    assert(strcmp(get_param(dut, 'pipeline_cmult_en'), 'off'));
    assert(strcmp(get_param(dut, 'pipeline_latency'), '0'));
end
for tag = {'retained', 'fresh', 'saved_rotator', 'fresh_rotator', 'upgraded_rotator'}
    name = tag{1};
    for port = 1:3
        log = sprintf('%s_%d', name, port);
        add_block('xbsIndex_r4/Gateway Out', [mdl '/' log '_out']);
        add_block('simulink/Sinks/To Workspace', [mdl '/' log], ...
            'VariableName', log, 'SaveFormat', 'Array');
        add_line(mdl, sprintf('%s/%d', name, port), [log '_out/1']);
        add_line(mdl, [log '_out/1'], [log '/1']);
    end
end
result = sim(mdl, 'ReturnWorkspaceOutputs', 'on');
product = result.get('fresh_2');
sync = result.get('fresh_3');
direct = result.get('fresh_1');
delay = 1 + 2 + 1 + 2;
assert(nnz(sync) == 1 && isequal(find(product), find(sync)) && ...
    isequal(find(sync), 1 + 8 + delay), ...
    'Expected fresh data and sync at row %d. nnz(sync)=%d. %s | %s | %s', ...
    1 + 8 + delay, nnz(sync), describe('sync', sync), describe('product', product), describe('ao', direct));
assert(isequal(find(direct), find(sync)) && double(direct(sync ~= 0)) == stimulus(2,2), ...
    'Expected the delayed input word %d at sync. %s | %s', ...
    stimulus(2,2), describe('ao', direct), describe('sync', sync));
assert(isequal(result.get('retained_2'), product), '%s | %s', ...
    describe('retained product', result.get('retained_2')), describe('fresh product', product));
assert(isequal(result.get('retained_3'), sync), '%s | %s', ...
    describe('retained sync', result.get('retained_3')), describe('fresh sync', sync));
rotated = result.get('fresh_rotator_2');
marker = result.get('fresh_rotator_3');
assert(isequal(find(marker), 1 + 8 + delay), 'Expected rotator sync at row %d. %s', ...
    1 + 8 + delay, describe('rotator sync', marker));
assert(isequal(find(rotated), find(marker)) && double(rotated(marker ~= 0)) == hex2dec('00E0'), ...
    'Expected rotator product 0x00E0 at sync. %s | %s', ...
    describe('rotator product', rotated), describe('rotator sync', marker));
assert(isequal(result.get('saved_rotator_2'), rotated), '%s | %s', ...
    describe('saved rotator product', result.get('saved_rotator_2')), describe('fresh rotator product', rotated));
assert(isequal(result.get('saved_rotator_3'), marker), '%s | %s', ...
    describe('saved rotator sync', result.get('saved_rotator_3')), describe('fresh rotator sync', marker));
assert(~strcmp(get_param(negate, 'Tag'), legacy_tag), 'The obsolete negate survived the redraw.');
assert(isequal(result.get('upgraded_rotator_1'), result.get('fresh_rotator_1')));
assert(isequal(result.get('upgraded_rotator_2'), rotated));
assert(isequal(result.get('upgraded_rotator_3'), marker));
for dut = {rotator, upgraded_rotator}
    check_rotator_latency(dut{1});
    negate = [dut{1} '/negate_real'];
    assert(strcmp(get_param(negate, 'floating_point'), 'off'), 'Negate redraw is in floating-point mode.');
    core = [negate '/neg1'];
    actual_delay = slResolve(get_param(core, 'latency'), core);
    assert(actual_delay == delay, 'Expected negate latency %d, got %d.', delay, actual_delay);
end
check_fft_frames();
end

function check_rotator_latency(rotator)
latency = '1+double(mult_latency)+double(add_latency)+double(conv_latency)';
for name = {'dsync', 'da', 'db'}
    assert(strcmp(get_param([rotator '/' name{1}], 'latency'), latency));
end
assert(strcmp(get_param([rotator '/negate_real'], 'csp_latency'), latency));
end

function load_saved_negate(negate)
% R2025a loads historical masks with a latency parameter from saved SLX.
folder = tempname;
[~, model] = fileparts(folder);
mkdir(folder);
cleanup = onCleanup(@() remove_saved_negate(model, folder));
new_system(model);
fixture = [model '/Negate'];
source = 'casper_library_bus/bus_negate';
add_block(source, fixture, 'n_bits_in', '8', 'bin_pt_in', '7', ...
    'floating_point', 'off', 'csp_latency', '2');
set_param(fixture, 'LinkStatus', 'inactive');
get_param(fixture, 'MaskWSVariables');
set_param(fixture, 'MaskInitialization', '');
% Keep the child valid when its mask workspace no longer has csp_latency.
set_param([fixture '/neg1'], 'latency', '2');
mask = Simulink.Mask.get(fixture);
fields = {'floating_point', 'float_type', 'exp_width', 'frac_width', 'n_vectors'};
for k = 1:numel(fields)
    mask.removeParameter(fields{k});
end
model_file = fullfile(folder, [model '.slx']);
save_system(model, model_file);
close_system(model, 0);

package = fullfile(folder, 'package');
unzip(model_file, package);
filename = fullfile(package, 'simulink', 'systems', 'system_root.xml');
root_xml = fileread(filename);
negate_mask = ['<Block\s+BlockType="SubSystem"\s+Name="Negate"[^>]*>' ...
    '(?:(?!</?Block\b)[\s\S])*?(<Mask(?:\s[^>]*)?>[\s\S]*?</Mask>)'];
matches = regexp(root_xml, negate_mask, 'tokenExtents');
assert(numel(matches) == 1, 'Expected one mask on the saved Negate subsystem.');
span = matches{1};
xml = root_xml(span(1):span(2));
assert(count(xml, '<MaskParameter Name="csp_latency"') == 1);
xml = strrep(xml, 'csp_latency', 'latency');
assert(count(xml, '<MaskParameter Name="latency"') == 1 && ~contains(xml, 'csp_latency'));
fid = fopen(filename, 'w', 'n', 'UTF-8');
assert(fid ~= -1, 'Could not write the scratch negate fixture.');
close_file = onCleanup(@() fclose(fid));
fprintf(fid, '%s', [root_xml(1:span(1)-1), xml, root_xml(span(2)+1:end)]);
clear close_file
entries = dir(package);
names = {entries.name};
archive = fullfile(folder, 'legacy.zip');
zip(archive, names(~ismember(names, {'.', '..'})), package);
legacy_dir = fullfile(folder, 'legacy');
mkdir(legacy_dir);
legacy_file = fullfile(legacy_dir, [model '.slx']);
movefile(archive, legacy_file);
load_system(legacy_file);
assert(strcmp(get_param([fixture '/neg1'], 'latency'), '2'));

parent = get_param(negate, 'Parent');
init = get_param(parent, 'MaskInitialization');
set_param(parent, 'MaskInitialization', '');
restore_init = onCleanup(@() set_param(parent, 'MaskInitialization', init));
position = get_param(negate, 'Position');
delete_block(negate);
add_block(fixture, negate, 'Position', position);
end

function remove_saved_negate(model, folder)
if bdIsLoaded(model)
    close_system(model, 0);
end
rmdir(folder, 's');
end

function message = describe(name, samples)
indices = find(samples);
message = sprintf('%s size=%s nonzero rows=%s values=%s', name, mat2str(size(samples)), ...
    mat2str(indices(:).'), mat2str(double(samples(indices)).'));
end

function check_fft_frames()
[mdl, cleanup] = new_vmc_test_model();
add_block('casper_library_ffts/fft_direct', [mdl '/dut'], ...
    'n_streams', '1', 'FFTSize', '3', 'map_tail', 'off', 'mult_spec', '1', ...
    'floating_point', 'off', 'async', 'off', 'input_bit_width', '12', ...
    'bin_pt_in', '11', 'coeff_bit_width', '12', 'bitgrowth', 'off', ...
    'hardcode_shifts', 'on', 'shift_schedule', '[0 0 0]', 'dsp48_adders', 'off', ...
    'quantization', 'Truncate', 'overflow', 'Wrap', ...
    'mult_latency', '2', 'add_latency', '1', 'conv_latency', '2', ...
    'mult_pipe_latency', '3', 'add_pipe_latency', '0');

% Consecutive frames contain different impulses. The first tags the direct
% twiddle input and the second tags the coefficient-multiplied input.
tags = [64 0; 0 128];
signals = {'marker', 'sample0', 'sample1'};
frames = [[1; 0], tags * 2^12]; % packed real component occupies the high word
for signal = 1:3
    name = signals{signal};
    values = [[0; 8; 9; 10], [0; frames(:,signal); 0]];
    add_block('simulink/Sources/From Workspace', [mdl '/' name '_in'], ...
        'VariableName', mat2str(values), 'SampleTime', '1', 'Interpolate', 'off', ...
        'OutputAfterFinalValue', 'Holding final value');
    if signal == 1
        format = {'gui_display_data_type', 'Boolean', 'arith_type', 'Boolean'};
    else
        format = {'gui_display_data_type', 'Fixed-point', ...
            'arith_type', 'Unsigned', 'n_bits', '24', 'bin_pt', '0'};
    end
    add_block('xbsIndex_r4/Gateway In', [mdl '/' name], format{:}, 'period', '1');
    add_line(mdl, [name '_in/1'], [name '/1']);
end
add_block('xbsIndex_r4/Constant', [mdl '/zero'], ...
    'gui_display_data_type', 'Fixed-point', 'arith_type', 'Unsigned', ...
    'n_bits', '24', 'bin_pt', '0', 'const', '0', 'explicit_period', 'on', 'period', '1');
add_line(mdl, 'marker/1', 'dut/1');
add_line(mdl, 'zero/1', 'dut/2');
add_line(mdl, 'sample0/1', 'dut/3');
add_line(mdl, 'sample1/1', 'dut/4');
for port = 5:10
    add_line(mdl, 'zero/1', sprintf('dut/%d', port));
end
for port = 1:9
    name = sprintf('out%d', port);
    add_block('xbsIndex_r4/Gateway Out', [mdl '/' name]);
    add_block('simulink/Sinks/To Workspace', [mdl '/' name '_log'], ...
        'VariableName', name, 'SaveFormat', 'Array');
    add_line(mdl, sprintf('dut/%d', port), [name '/1']);
    add_line(mdl, [name '/1'], [name '_log/1']);
end
add_block('built-in/Terminator', [mdl '/overflow']);
add_line(mdl, 'dut/10', 'overflow/1');
set_param(mdl, 'Solver', 'FixedStepDiscrete', 'FixedStep', '1', 'StopTime', '55');
result = sim(mdl, 'ReturnWorkspaceOutputs', 'on');
for group = 2:3
    child = sprintf('%s/dut/butterfly2_%d/twiddle/bus_mult', mdl, group);
    assert(strcmp(get_param(child, 'pipeline_cmult_en'), 'off'));
    assert(strcmp(get_param(child, 'pipeline_latency'), '0'));
end
sync = result.get('out1');
assert(nnz(sync) == 1, 'Expected one FFT sync pulse. %s', describe('FFT sync', sync));
first = find(sync);
spectrum = fft(tags, 8, 2);
for bin = 1:8
    packed = double(result.get(sprintf('out%d', bin+1)));
    assert(isequal(find(packed), [first; first+1]), ...
        'FFT bin %d expected rows %s. %s', bin, mat2str([first first+1]), describe('FFT output', packed));
    words = packed(first:first+1);
    re = mod(floor(words / 4096) + 2048, 4096) - 2048;
    im = mod(words + 2048, 4096) - 2048;
    assert(all(abs(re - real(spectrum(:,bin))) <= 1), ...
        'FFT bin %d real expected %s, got %s.', bin, mat2str(real(spectrum(:,bin))), mat2str(re));
    assert(all(abs(im - imag(spectrum(:,bin))) <= 1), ...
        'FFT bin %d imag expected %s, got %s.', bin, mat2str(imag(spectrum(:,bin))), mat2str(im));
end
end
