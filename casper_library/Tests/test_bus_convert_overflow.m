function test_bus_convert_overflow()
% Exercise the initializer-only type arguments without changing the public mask.
[mdl, cleanup] = new_vmc_test_model();
dut = [mdl '/dut'];
add_block('casper_library_bus/bus_convert', dut, 'CopyOption', 'nolink');
set_param(dut, 'MaskInitialization', '');
add_block('xbsIndex_r4/Constant', [mdl '/sample'], ...
    'gui_display_data_type', 'Fixed-point', 'arith_type', 'Unsigned', ...
    'n_bits', '8', 'bin_pt', '0', 'explicit_period', 'on', 'period', '1');
set_param(mdl, 'Solver', 'FixedStepDiscrete', 'FixedStep', '1', 'StopTime', '4');
% Raw input, input binary point, output width, quantization, overflow.
cases = [127 0 8 0 0; 200 0 8 0 1; 255 0 4 0 1; 7 0 4 0 0; ...
         15 1 4 0 0; 15 1 4 2 1; 1 0 1 0 1];
for i = 1:size(cases, 1)
    row = cases(i,:);
    bus_convert_init(dut, 'n_bits_in', 8, 'bin_pt_in', row(2), 'type_in', 0, ...
        'n_bits_out', row(3), 'bin_pt_out', 0, 'type_out', 1, 'cmplx', 'off', ...
        'quantization', row(4), 'overflow', 1, 'csp_latency', 2, 'of', 'on', 'misc', 'off');
    if i == 1
        add_line(mdl, 'sample/1', 'dut/1');
        add_block('built-in/Terminator', [mdl '/term']);
        add_block('xbsIndex_r4/Gateway Out', [mdl '/flag']);
        add_block('simulink/Sinks/To Workspace', [mdl '/log'], ...
            'VariableName', 'flags', 'SaveFormat', 'Array');
        add_line(mdl, 'dut/1', 'term/1');
        add_line(mdl, 'dut/2', 'flag/1');
        add_line(mdl, 'flag/1', 'log/1');
    end
    set_param([mdl '/sample'], 'const', num2str(row(1)));
    result = sim(mdl, 'ReturnWorkspaceOutputs', 'on');
    flags = result.get('flags');
    assert(double(flags(end)) == row(5), 'Unexpected overflow for case %d', i);
end
end
