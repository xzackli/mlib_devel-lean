function tests = test_register_redraw_and_bram_latency
tests = functiontests(localfunctions);
end

function testRedPitayaScopes(testCase)
[model, fixture] = loadFixture(testCase, 'test_red_pitaya', 'jasper_library', 'test_models');
registers = {'counter_value', 'sum_a_b'};
scopes = {'Scope', 'Scope1'};
legacy = zeros(size(registers));
for i = 1:numel(registers)
    blk = [model '/' registers{i}];
    legacy(i) = legacyOutport(blk);
end
add_block('built-in/Terminator', [model '/branch']);
add_line(model, 'counter_value/1', 'branch/1', 'autorouting', 'on');
for i = 1:numel(registers)
    swreg_init([model '/' registers{i}]);
end
prepareRedPitayaHub(testCase, model);
save_system(model, fixture);
set_param(model, 'SimulationCommand', 'update');
for i = 1:numel(registers)
    blk = [model '/' registers{i}];
    testCase.verifyEqual(getSimulinkBlockHandle([blk '/sim_out_reg']), legacy(i));
    testCase.verifyEqual(get_param([blk '/sim_out'], 'BlockType'), 'Terminator');
    verifyConnection(testCase, blk, 1, [model '/' scopes{i}]);
end
verifyConnection(testCase, [model '/counter_value'], 1, [model '/branch']);
end

function testRedPitayaFieldEdits(testCase)
model = loadFixture(testCase, 'test_red_pitaya', 'jasper_library', 'test_models');
verifyFieldEdits(testCase, [model '/counter_value'], @swreg_init);
end

function testRawAxiFieldEdits(testCase)
model = loadFixture(testCase, 'raw_axi_register', 'xps_library', 'xps_models', 'Memory');
add_block('built-in/Scope', [model '/Scope']);
add_line(model, 'raw_axi_register/1', 'Scope/1');
verifyFieldEdits(testCase, [model '/raw_axi_register'], @raxi_init);
end

function [model, filename] = loadFixture(testCase, model, varargin)
root = fileparts(fileparts(fileparts(mfilename('fullpath'))));
testCase.assertFalse(bdIsLoaded(model), ['Run with ' model ' closed.']);
source = fullfile(root, varargin{:}, [model '.slx']);
filename = source;
% Callers that save the fixture receive a writable copy.
if nargout > 1
    folder = tempname;
    mkdir(folder);
    testCase.addTeardown(@rmdir, folder, 's');
    filename = fullfile(folder, [model '.slx']);
    copyfile(source, filename);
end
testCase.addTeardown(@closeFixture, model);
load_system(filename);
end

function closeFixture(model)
if bdIsLoaded(model), close_system(model, 0); end
end

function prepareRedPitayaHub(testCase, model)
legacy = getSimulinkBlockHandle([model '/ System Generator']);
if legacy == -1
    blocks = find_system(model, 'SearchDepth', 1, 'Tag', 'genX', ...
        'SourceBlock', 'xbsIndex_r4/ System Generator');
    testCase.assertLessThanOrEqual(numel(blocks), 1);
    if ~isempty(blocks), legacy = get_param(blocks{1}, 'Handle'); end
end
if legacy ~= -1
    position = get_param(legacy, 'Position');
    load_system('vmcUtilities');
    delete_block(legacy);
    add_block('vmcUtilities/Vitis Model Composer Hub', [model '/Vitis Model Composer Hub'], ...
        'Position', position, 'Tag', 'genX');
end
hubs = find_system(model, 'SearchDepth', 1, 'Tag', 'genX');
testCase.assertNumElements(hubs, 1);

platforms = find_system(model, 'SearchDepth', 1, 'Tag', 'xps:xsg');
testCase.assertNumElements(platforms, 1);
if strcmp(get_param(platforms{1}, 'hw_sys'), 'RED_PITAYA_10:xc7z010')
    % The current platform mask supplies SelectHardware during update.
    set_param(platforms{1}, 'hw_sys', 'RED_PITAYA_10:xc7z010clg400-1');
end
end

function legacy = legacyOutport(blk)
% A mask can already have redrawn on load. Restore the legacy block name
% in memory with the original external line still attached.
if strcmp(get_param([blk '/sim_out'], 'BlockType'), 'Terminator')
    delete_block([blk '/sim_out']);
    set_param([blk '/sim_out_reg'], 'Name', 'sim_out');
end
legacy = getSimulinkBlockHandle([blk '/sim_out']);
end

function verifyFieldEdits(testCase, blk, initialize)
model = get_param(blk, 'Parent');
name = get_param(blk, 'Name');
legacy = legacyOutport(blk);
add_block('built-in/Terminator', [model '/branch']);
add_line(model, [name '/1'], 'branch/1', 'autorouting', 'on');
verifyConnection(testCase, blk, 1, [model '/Scope']);
verifyConnection(testCase, blk, 1, [model '/branch']);

set_param(blk, 'names', '[flag reg]', 'bitwidths', '[1 31]');
initialize(blk);
testCase.assertEqual(getSimulinkBlockHandle([blk '/sim_out_reg']), legacy);
testCase.verifyEqual(get_param([blk '/sim_out'], 'BlockType'), 'Terminator');
testCase.verifyEqual(get_param([blk '/sim_out_flag'], 'Port'), '1');
testCase.verifyEqual(get_param(legacy, 'Port'), '2');
verifyConnection(testCase, blk, 2, [model '/Scope']);
verifyConnection(testCase, blk, 2, [model '/branch']);

add_block('built-in/Terminator', [model '/flag_sink']);
add_line(model, [name '/1'], 'flag_sink/1');
set_param(blk, 'names', '[reg flag]', 'bitwidths', '[31 1]');
initialize(blk);
testCase.verifyEqual(get_param([blk '/sim_out_reg'], 'Port'), '1');
testCase.verifyEqual(get_param([blk '/sim_out_flag'], 'Port'), '2');
verifyConnection(testCase, blk, 1, [model '/Scope']);
verifyConnection(testCase, blk, 1, [model '/branch']);
verifyConnection(testCase, blk, 2, [model '/flag_sink']);
end

function verifyConnection(testCase, blk, index, sink)
source = get_param(blk, 'PortHandles');
destination = get_param(sink, 'PortHandles');
line = get_param(source.Outport(index), 'Line');
testCase.assertNotEqual(line, -1);
testCase.verifyTrue(ismember(destination.Inport, get_param(line, 'DstPortHandle')));
end

function testStandaloneBramFastRestart(testCase)
model = 'test_standalone_bram_latency';
new_system(model);
cleanup = onCleanup(@() closeBram(model));
set_param(model, 'Solver', 'FixedStepDiscrete', 'FixedStep', '1', 'StopTime', '3', ...
    'ReturnWorkspaceOutputs', 'on');
workspace = get_param(model, 'ModelWorkspace');
assignin(workspace, 'latency', 1);
add_block('simulink/User-Defined Functions/Level-2 MATLAB S-Function', [model '/ram'], ...
    'FunctionName', 'shared_bram_sim_sfunc', 'Parameters', '1, latency, [1; 0]');
% Read cell zero once and then cell one. The memory contains a single impulse.
add_block('built-in/Step', [model '/step'], 'Time', '1', 'SampleTime', '1', 'Before', '0', 'After', '1');
add_block('built-in/DataTypeConversion', [model '/address'], 'OutDataTypeStr', 'single');
add_block('built-in/Constant', [model '/data'], 'Value', '0');
add_block('built-in/Constant', [model '/we'], 'Value', 'false', 'OutDataTypeStr', 'boolean');
add_block('built-in/ToWorkspace', [model '/output'], 'VariableName', 'impulse', 'SaveFormat', 'Array');
add_line(model, 'step/1', 'address/1');
add_line(model, 'address/1', 'ram/1');
add_line(model, 'data/1', 'ram/2');
add_line(model, 'we/1', 'ram/3');
add_line(model, 'ram/1', 'output/1');
set_param(model, 'FastRestart', 'on');
first = sim(model);
testCase.assertEqual(first.impulse, [0; 1; 0; 0]);
assignin(workspace, 'latency', 2);
% Fast Restart may reject the edit or retain the compiled value.
try
    retained = sim(model);
catch ex
    retained = [];
    diagnostic = exceptionDiagnostic(ex);
    testCase.verifyNotEmpty(regexpi(diagnostic, 'non.?tunable|fast.?restart|recompil', 'once'), diagnostic);
end
if ~isempty(retained)
    testCase.verifyEqual(retained.impulse, first.impulse);
end
set_param(model, 'FastRestart', 'off');
assignin(workspace, 'latency', 2);
recompiled = sim(model);
testCase.verifyEqual(recompiled.impulse, [0; 0; 1; 0]);
end

function text = exceptionDiagnostic(exception)
text = [exception.identifier ' ' exception.message];
for k = 1:numel(exception.cause)
    text = [text newline exceptionDiagnostic(exception.cause{k})];
end
end

function closeBram(model)
set_param(model, 'FastRestart', 'off');
close_system(model, 0);
end
