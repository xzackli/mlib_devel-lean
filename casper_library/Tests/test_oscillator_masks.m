function tests = test_oscillator_masks
% Run with runtests('test_oscillator_masks') in the CASPER Vitis Model Composer environment.
  tests = functiontests(localfunctions);
end

function setup(testCase)
  tmp_dir = tempname;
  testCase.addTeardown(@cleanup_test_dir, tmp_dir, pwd);
  load_system('casper_library_downconverter');
  load_system('casper_library_ffts_twiddle');
  model = new_system;
  model = get_param(model, 'Name');
  testCase.addTeardown(@close_test_model, model);
  testCase.TestData.model = model;
  testCase.TestData.tmp_dir = tmp_dir;
end

function close_test_model(model)
  if bdIsLoaded(model)
    close_system(model, 0);
  end
end

function cleanup_test_dir(tmp_dir, start_dir)
  cd(start_dir);
  if isfolder(tmp_dir)
    rmdir(tmp_dir, 's');
  end
end

function testPackedCosin(testCase)
  blk = [testCase.TestData.model, '/cosin'];
  add_block('casper_library_downconverter/cosin', blk);
  set_param(blk, 'output0', 'cos', 'output1', 'sin', 'indep_theta', 'off', ...
    'pack', 'on', 'floating_point', 'off', 'fraction', '0', 'store', '0', ...
    'phase', '0', 'n_bits', 'uint8(28)', 'table_bits', '4');

  theta = (0:15)' * (2*pi/16);
  expected = mod(min(round([cos(theta), sin(theta)] * 2^27), 2^27-1), 2^28);
  testCase.assertEqual(expected(1:2,:), [134217727 0; 124001012 51362901]);
  for precision = {'single', 'double'}
    set_param(blk, 'bin_pt', [precision{1}, '(27)']);
    saved = get_param(blk, 'UserData');
    testCase.verifyClass(saved.parameters.bin_pt, precision{1});
    testCase.verifyClass(saved.parameters.n_bits, 'uint8');
    high = uint64(str2num(get_param([blk, '/ROM_high'], 'initVector')));
    low = uint64(str2num(get_param([blk, '/ROM_low'], 'initVector')));
    words = bitor(bitshift(high(:), 32), low(:));
    codes = [bitshift(words, -28), bitand(words, uint64(2^28-1))];
    testCase.verifyEqual(double(codes), expected);
  end
end

function testFixedQuarterWaveCosin(testCase)
  blk = [testCase.TestData.model, '/cosin'];
  add_block('casper_library_downconverter/cosin', blk);
  set_param(blk, 'output0', 'cos', 'output1', '-sin', 'indep_theta', 'off', ...
    'pack', 'off', 'floating_point', 'off', 'fraction', '0', 'store', '2', ...
    'phase', '0', 'table_bits', '5', 'n_bits', 'uint8(18)', 'bin_pt', '17', ...
    'conv_latency', '1', 'bram_latency', '2');

  % Both RAM ports read the sine basis. The reflected address 8 needs +1
  % (the Q1.17 positive rail) before the per-output sign correction.
  rail = (2^17 - 1) / 2^17;
  verify_endpoint(testCase, blk, '0', 'lookup/1', rail);
  verify_endpoint(testCase, blk, '1', 'lookup/2', rail);

  % A paired ROM uses only the first address, but both endpoint flags.
  set_param(blk, 'pack', 'on');
  testCase.verifyTrue(all(ismember({'assert/1 -> add_convert1/1', ...
    'add_convert1/2 -> Terminator4/1'}, block_wires(blk))));
  verify_endpoint(testCase, blk, '0', 'c_to_ri/1', 0);
  verify_endpoint(testCase, blk, '1', 'c_to_ri/2', -1);

  set_param(blk, 'indep_theta', 'on');
  testCase.verifyTrue(ismember({'assert2/1 -> add_convert1/1'}, block_wires(blk)));
  verify_endpoint(testCase, blk, '0', 'ROM0_signed/1', 0);
  verify_endpoint(testCase, blk, '1', 'ROM1_signed/1', -1);

  % At the packing limit the 64-bit word comes from two parallel ROMs.
  set_param(blk, 'indep_theta', 'off', 'output0', 'sin', 'n_bits', '32', 'bin_pt', '31');
  testCase.verifyEqual(get_param([blk, '/ROM_high'], 'latency'), 'double(bram_latency)');
  testCase.verifyEqual(get_param([blk, '/ROM_low'], 'latency'), 'double(bram_latency)');
  verify_endpoint(testCase, blk, '0', 'c_to_ri/1', (2^31 - 1) / 2^31);
  verify_endpoint(testCase, blk, '1', 'c_to_ri/2', -1);

  % With the entire requested span stored there is no reflection mux.
  set_param(blk, 'fraction', '2');
  testCase.verifyFalse(any(ismember({'endpoint_mux0', 'endpoint_mux1'}, get_param(blk, 'Blocks'))));
end

function verify_endpoint(testCase, blk, lane, source, expected)
  address = ['add_convert', lane];
  delay = ['endpoint_delay', lane];
  value = ['endpoint_value', lane];
  mux = ['endpoint_mux', lane];
  testCase.verifyTrue(all(ismember({'Mux/1 -> endpoint_bit/1', 'endpoint_bit/1 -> endpoint/1'}, ...
    block_wires([blk, '/', address]))));
  testCase.verifyEqual(get_param([blk, '/', address, '/endpoint_bit'], 'bit0'), '3');
  testCase.verifyTrue(all(ismember({[address, '/4 -> ', delay, '/1'], ...
    [delay, '/1 -> ', mux, '/1'], [source, ' -> ', mux, '/2'], ...
    [value, '/1 -> ', mux, '/3'], [mux, '/1 -> invert', lane, '/2']}, block_wires(blk))));
  testCase.verifyEqual(str2double(get_param([blk, '/', value], 'const')), expected);
  testCase.verifyEqual(get_param([blk, '/', delay], 'latency'), 'double(conv_latency)+double(bram_latency)');
  testCase.verifyEqual(get_param([blk, '/', mux], 'latency'), '0');
end

function testFeedbackDelays(testCase)
  blk = [testCase.TestData.model, '/feedback'];
  add_block('casper_library_downconverter/feedback_osc', blk);
  set_param(blk, 'n_bits', '18', 'phase_step_bits', '10', 'phase_steps_bits', '10', ...
    'ref_values_bits', '1', 'mult_latency', '2', 'add_latency', '100', 'conv_latency', '30');
  for precision = {'int8', 'double'}
    set_param(blk, 'bram_latency', [precision{1}, '(2)']);
    saved = get_param(blk, 'UserData');
    testCase.verifyClass(saved.parameters.bram_latency, precision{1});
    blocks = {'dconcat', 'reference_values', 'dselect', 'doffset1', 'dsync'};
    expected = [134, 2, 134, 138, 139];
    for k = 1:numel(blocks)
      testCase.verifyEqual(str2double(get_param([blk, '/', blocks{k}], 'latency')), expected(k));
    end
  end
  % This geometry falls back to one clock each for the working RAM, mux and adder.
  set_param(blk, 'phase_steps_bits', '8', 'mult_latency', 'int8(2)', ...
    'add_latency', 'uint8(100)', 'conv_latency', 'uint16(30)');
  testCase.verifyEqual(get_param([blk, '/doffset1'], 'latency'), '37');
  testCase.verifyEqual(get_param([blk, '/dconcat'], 'latency'), '34');
  saved = get_param(blk, 'UserData');
  testCase.verifyEqual(saved.parameters.add_latency, uint8(100));
end

function testCosinIcon(testCase)
  blk = [testCase.TestData.model, '/cosin'];
  add_block('casper_library_downconverter/cosin', blk);
  set_param(blk, 'table_bits', '4', 'pack', 'off', 'bram_latency', 'uint8(2)', 'neg_latency', 'int8(1)', ...
    'add_latency', 'uint16(1)', 'mux_latency', 'single(1)', 'conv_latency', 'true');
  set_param(blk, 'floating_point', 'off');
  testCase.verifyEqual(icon_label(blk), 'z^{-7}');
  set_param(blk, 'floating_point', 'on');
  testCase.verifyEqual(icon_label(blk), 'z^{-8}');
  lookup_data = [blk, '/lookup_data2'];
  testCase.verifyEqual(get_param(lookup_data, 'explicit_period'), 'on');
  set_param(blk, 'floating_point', 'off');
  testCase.verifyEqual(icon_label(blk), 'z^{-7}');
  testCase.verifyEqual(get_param(lookup_data, 'gui_display_data_type'), 'Fixed-point');
  testCase.verifyEqual(get_param(lookup_data, 'explicit_period'), 'off');
end

function label = icon_label(blk)
  % Run the installed icon commands with the block's evaluated mask variables.
  vars = get_param(blk, 'MaskWSVariables');
  for k = 1:numel(vars)
    eval([vars(k).Name, ' = vars(k).Value;']);
  end
  color = @(varargin) [];
  port_label = @(varargin) [];
  disp = @(label, varargin) fprintf('%s', label);
  label = evalc(get_param(blk, 'MaskDisplay'));
end

function testTwiddleRecovery(testCase)
  model = testCase.TestData.model;
  params = {'n_inputs', '1', 'FFTSize', '9', 'StepPeriod', '0', ...
    'floating_point', 'off', 'async', 'off', 'coeff_generation', 'on', 'cal_bits', '1', ...
    'mult_latency', '2', 'add_latency', '1', 'conv_latency', '1', 'bram_latency', '9', ...
    'Coeffs', '0:255'};
  fresh = [model, '/fresh'];
  blk = [model, '/twiddle'];
  add_block('casper_library_ffts_twiddle/twiddle_general', fresh, params{:});
  add_block('casper_library_ffts_twiddle/twiddle_general', blk, params{:});

  expr = saved_coeff_expression();
  set_param(blk, 'Coeffs', expr);
  reject_feedback_edit(testCase, blk, 'Coeffs', 'bit_rev(0:255,8)');
  saved = get_param(blk, 'UserData');
  testCase.assertEqual(saved.parameters.Coeffs, 0:255);
  set_param(blk, 'Coeffs', expr);

  % Inspect every connected twiddle input and output, including the sync sideband.
  reference = block_wires(fresh);
  testCase.assertTrue(all(ismember({'coeff_gen/1 -> bus_mult/1', 'sync_in/1 -> coeff_gen/1', ...
    'bus_convert/1 -> bwo/1', 'bus_expand1/1 -> sync_out/1', 'bus_expand1/2 -> ao/1'}, reference)));
  testCase.verifyEqual(block_wires(blk), reference);
  testCase.verifyEqual(get_param([blk, '/coeff_gen/cosin'], 'MaskType'), 'cosin');
end

function testSavedCoeffRecovery(testCase)
  load_system('casper_library_ffts_twiddle_coeff_gen');
  model = testCase.TestData.model;
  fresh = [model, '/fresh'];
  blk = [model, '/coeff_gen'];
  params = {'FFTSize', '9', 'Coeffs', 'bit_rev(0:255,8)', 'StepPeriod', '0', ...
    'async', 'on', 'misc', 'on', 'coeff_generation', 'on', 'cal_bits', '1', ...
    'mult_latency', '2', 'add_latency', '1', 'conv_latency', '1', 'bram_latency', '8'};
  library = 'casper_library_ffts_twiddle_coeff_gen/coeff_gen';
  add_block(library, fresh, params{:});
  add_block(library, blk, params{:});
  expr = saved_coeff_expression();
  set_param(blk, 'Coeffs', expr);
  testCase.assertEqual(get_param(blk, 'UserDataPersistent'), 'on');

  reject_feedback_edit(testCase, blk, 'bram_latency', '9');
  saved = get_param(blk, 'UserData');
  testCase.assertEqual(saved.parameters.Coeffs, bit_rev(0:255,8));
  testCase.assertEqual(get_param(blk, 'Coeffs'), expr);
  set_param(blk, 'bram_latency', '8');
  saved = get_param(blk, 'UserData');
  testCase.verifyEqual(saved.parameters.Coeffs, bit_rev(0:255,8));
  reference = block_wires(fresh);
  testCase.assertTrue(all(ismember({'rst/1 -> feedback_osc/1', 'en/1 -> feedback_osc/2', ...
    'feedback_osc/2 -> ri_to_c/1', 'feedback_osc/3 -> ri_to_c/2'}, reference)));
  testCase.verifyEqual(block_wires(blk), reference);
  testCase.verifyEqual(block_wires([blk, '/feedback_osc']), block_wires([fresh, '/feedback_osc']));
end

function expr = saved_coeff_expression()
  % backpopulate_mask stores long values this way in saved masks.
  expr = 'getfield( getfield( get_param( gcb,''UserData'' ), ''parameters''),''Coeffs'')';
end

function testDirectFFTRecovery(testCase)
  load_system('casper_library_ffts');
  model = testCase.TestData.model;
  fresh = [model, '/fresh'];
  blk = [model, '/fft'];
  params = {'n_streams', '1', 'FFTSize', '1', 'map_tail', 'on', 'LargerFFTSize', '9', ...
    'StartStage', '9', 'bin_pt_in', '17', 'floating_point', 'off', 'async', 'off', ...
    'coeff_generation', 'off', 'cal_bits', '1', 'mult_latency', '2', 'add_latency', '1', ...
    'conv_latency', '1', 'bram_latency', '9'};
  library = 'casper_library_ffts/fft_direct';
  add_block(library, fresh, params{:});
  add_block(library, blk, params{:});
  butterfly = '/butterfly0_0';
  twiddle = [butterfly, '/twiddle'];
  generator = [twiddle, '/coeff_gen'];
  saved = get_param([blk, generator], 'UserData');
  testCase.assertEqual(saved.parameters.Coeffs, bit_rev(0:255,8));

  testCase.assertTrue(all(ismember({'abus/1 -> butterfly0_0/1', 'bbus/1 -> butterfly0_0/2', ...
    'sync/1 -> butterfly0_0/3', 'butterfly0_0/4 -> sync_out/1'}, block_wires(fresh))));
  testCase.assertTrue(all(ismember({'a/1 -> twiddle/1', 'b/1 -> twiddle/2', ...
    'sync_in/1 -> twiddle/3', 'twiddle/1 -> bus_add/1'}, block_wires([fresh, butterfly]))));
  for edited = {blk, [blk, butterfly]}
    reject_feedback_edit(testCase, edited{1}, 'coeff_generation', 'on');
    set_param(edited{1}, 'coeff_generation', 'off');
    for path = {'', butterfly, twiddle, generator}
      testCase.verifyEqual(block_wires([blk, path{1}]), block_wires([fresh, path{1}]), [blk, path{1}]);
    end
    testCase.verifyEqual(get_param([blk, generator, '/cosin'], 'MaskType'), 'cosin');
  end
end

function testMixerLookupLatency(testCase)
  model = testCase.TestData.model;
  tmp_dir = testCase.TestData.tmp_dir;
  mkdir(tmp_dir);
  set_param(model, 'Solver', 'FixedStepDiscrete', 'FixedStep', '1', 'StopTime', '47');
  load_system('vmcUtilities');
  add_block('vmcUtilities/Vitis Model Composer Hub', [model, '/Hub']);
  blk = [model, '/mixer'];
  add_block('casper_library_downconverter/mixer', blk, 'nstreams', '1', ...
    'freq', '1', 'freq_div', '8', 'n_bits', '10', 'mult_latency', '3', 'bram_latency', '2');

  % Reset a running oscillator and vary the input independently of its phase.
  add_block('simulink/Sources/Pulse Generator', [model, '/sync'], 'PulseType', 'Sample based', ...
    'SampleTime', '1', 'Period', '16', 'PulseWidth', '1', 'PhaseDelay', '12');
  add_block('simulink/Sources/Pulse Generator', [model, '/data'], 'PulseType', 'Sample based', ...
    'SampleTime', '1', 'Period', '5', 'PulseWidth', '2', 'Amplitude', '0.5');
  add_block('xbsIndex_r4/Gateway In', [model, '/sync_in'], 'gui_display_data_type', 'Boolean', ...
    'arith_type', 'Boolean', 'period', '1');
  add_block('xbsIndex_r4/Gateway In', [model, '/data_in'], 'gui_display_data_type', 'Fixed-point', ...
    'n_bits', '12', 'bin_pt', '10', 'period', '1');
  add_line(model, 'sync/1', 'sync_in/1');
  add_line(model, 'sync_in/1', 'mixer/1');
  add_line(model, 'data/1', 'data_in/1');
  add_line(model, 'data_in/1', 'mixer/2');
  outputs = {'sync_out', 'real_product', 'imag_product'};
  for k = 1:numel(outputs)
    name = outputs{k};
    add_block('xbsIndex_r4/Gateway Out', [model, '/', name]);
    add_block('simulink/Sinks/To Workspace', [model, '/log_', name], ...
      'VariableName', name, 'SaveFormat', 'Array');
    add_line(model, ['mixer/', num2str(k)], [name, '/1']);
    add_line(model, [name, '/1'], ['log_', name, '/1']);
  end

  cd(tmp_dir);
  save_system(model, fullfile(tmp_dir, [model '.slx']));
  vmchub_set_param([model '/Hub'], model, 'SelectHardware', 'xczu48dr-ffvg1517-2-e');
  baseline = sim(model, 'ReturnWorkspaceOutputs', 'on');
  set_param(blk, 'bram_latency', 'uint8(5)');
  delayed = sim(model, 'ReturnWorkspaceOutputs', 'on');
  samples = 12:40;
  for k = 1:numel(outputs)
    before = double(baseline.get(outputs{k}));
    after = double(delayed.get(outputs{k}));
    testCase.assertTrue(all(isfinite(before(samples))) && any(diff(before(samples)) ~= 0), outputs{k});
    testCase.verifyEqual(after(samples + 3), before(samples), outputs{k});
  end
end

function reject_feedback_edit(testCase, blk, param, value)
  diagnostic = '';
  try
    set_param(blk, param, value);
  catch ex
    diagnostic = getReport(ex, 'extended', 'hyperlinks', 'off');
  end
  testCase.assertTrue(contains(diagnostic, 'BRAM latency must not exceed 8 clocks'), diagnostic);
end

function wires = block_wires(blk)
  children = find_system(blk, 'SearchDepth', 1, 'LookUnderMasks', 'all', ...
    'FollowLinks', 'on', 'Type', 'Block');
  wires = {};
  for k = 1:numel(children)
    dest = children{k};
    if strcmp(dest, blk), continue, end
    lines = get_param(dest, 'LineHandles');
    for j = 1:numel(lines.Inport)
      if lines.Inport(j) == -1, continue, end
      src = get_param(lines.Inport(j), 'SrcPortHandle');
      src_name = get_param(get_param(src, 'Parent'), 'Name');
      wires{end+1} = sprintf('%s/%d -> %s/%d', src_name, get_param(src, 'PortNumber'), ...
        get_param(dest, 'Name'), j);
    end
  end
  wires = sort(wires);
end
