function test_hilbert_custom_mask()
% Exercise the evaluated mask and the generated real half-sum with Vitis Model Composer.
tmp_dir = tempname;
[~, model] = fileparts(tmp_dir);
mkdir(tmp_dir);
start_dir = pwd;
directory_cleanup = onCleanup(@() clean_test_directory(tmp_dir, start_dir));
model_handle = new_system(model);
% Keep the directory cleanup alive until the model has closed.
model_cleanup = onCleanup(@() close_test_model(model, model_handle, directory_cleanup));
load_system('simulink');
load_system('xbsIndex_r4');
load_system('casper_library_ffts_internal');
load_system('vmcUtilities');
add_block('vmcUtilities/Vitis Model Composer Hub', [model '/Hub']);
hilbert = [model '/hilbert'];
add_block('casper_library_ffts_internal/hilbert', hilbert, ...
    'n_inputs', '1', 'floating_point', 'on', 'float_type', 'custom', ...
    'exp_width', 'uint8(8)', 'frac_width', '24', 'add_latency', 'true', 'misc', 'off');
set_param(hilbert, 'misc', 'on');

words = [hex2dec('7f000000'); hex2dec('7f800000'); 2; 0];
expected = [hex2dec('7e800000'); hex2dec('7f800000'); 1];
workspace = get_param(model, 'ModelWorkspace');
workspace.assignin('samples', [(0:3).' words]);
add_block('simulink/Sources/From Workspace', [model '/samples'], ...
    'VariableName', 'samples', 'SampleTime', '1', 'Interpolate', 'off', ...
    'OutputAfterFinalValue', 'Holding final value');
add_block('xbsIndex_r4/Gateway In', [model '/word'], ...
    'arith_type', 'Unsigned', 'n_bits', '32', 'bin_pt', '0', 'period', '1');
add_line(model, 'samples/1', 'word/1');
add_block('xbsIndex_r4/Constant', [model '/imag_zero'], 'const', '0', ...
    'arith_type', 'Unsigned', 'n_bits', '32', 'bin_pt', '0');
add_block('xbsIndex_r4/Concat', [model '/packed'], 'num_inputs', '2');
add_line(model, 'word/1', 'packed/1');
add_line(model, 'imag_zero/1', 'packed/2');
add_line(model, 'packed/1', 'hilbert/1');
add_block('xbsIndex_r4/Constant', [model '/b_zero'], 'const', '0', ...
    'arith_type', 'Unsigned', 'n_bits', '64', 'bin_pt', '0');
add_line(model, 'b_zero/1', 'hilbert/2');
add_line(model, 'word/1', 'hilbert/3');

add_block('xbsIndex_r4/Slice', [model '/even_real'], ...
    'mode', 'Lower Bit Location + Width', 'base0', 'LSB of Input', 'bit0', '32', 'nbits', '32');
add_line(model, 'hilbert/1', 'even_real/1');
add_block('built-in/Terminator', [model '/unused_odd']);
add_line(model, 'hilbert/2', 'unused_odd/1');
outputs = {'even_real/1', 'hilbert/3'};
labels = {'result', 'misc'};
for k = 1:numel(outputs)
    gateway = [labels{k} '_out'];
    add_block('xbsIndex_r4/Gateway Out', [model '/' gateway]);
    add_block('simulink/Sinks/To Workspace', [model '/' labels{k}], ...
        'VariableName', labels{k}, 'SaveFormat', 'Array');
    add_line(model, outputs{k}, [gateway '/1']);
    add_line(model, [gateway '/1'], [labels{k} '/1']);
end
set_param(model, 'Solver', 'FixedStepDiscrete', 'FixedStep', '1', 'StopTime', '3');
cd(tmp_dir);
save_system(model, fullfile(tmp_dir, [model '.slx']));
vmchub_set_param([model '/Hub'], model, 'SelectHardware', 'xczu48dr-ffvg1517-2-e');
for setting = {'false', 'true', '0', '1'}
    set_param(hilbert, 'add_latency', setting{1});
    out = sim(model, 'ReturnWorkspaceOutputs', 'on');
    latency = any(strcmp(setting{1}, {'true', '1'}));
    rows = (1:3) + double(latency);
    result = out.get('result');
    misc = out.get('misc');
    assert(isequal(double(result(rows)), expected));
    assert(isequal(double(misc(rows)), words(1:3)));
end
end

function close_test_model(model, model_handle, ~)
% bdIsLoaded takes a name. Close only the model created by this test.
if bdIsLoaded(model) && get_param(model, 'Handle') == model_handle
    close_system(model_handle, 0);
end
end

function clean_test_directory(tmp_dir, start_dir)
cd(start_dir);
rmdir(tmp_dir, 's');
end
