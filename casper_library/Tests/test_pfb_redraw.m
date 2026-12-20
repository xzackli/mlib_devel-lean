function test_pfb_redraw()
% Run in a configured CASPER/Vitis Model Composer session with the signal toolbox.
  model = new_system;
  cleanup = onCleanup(@() close_system(model, 0));
  root = get_param(model, 'Name');
  load_system('casper_library_bus');
  load_system('casper_library_pfbs');
  template = 'casper_library_bus/bus_mult';
  fields = {'n_bits_a', '8', 'bin_pt_a', '7', 'n_bits_b', '8', 'bin_pt_b', '7', ...
            'n_bits_out', '16', 'bin_pt_out', '14', 'misc', 'off'};

  % Compare an actual Single-to-fixed redraw to a newly drawn fixed cmult.
  reused = [root,'/reused'];
  fresh = [root,'/fresh'];
  add_block(template, reused, fields{:}, 'cmplx_a', 'on', 'cmplx_b', 'on', ...
            'floating_point', 'on', 'float_type', 'single', 'pipeline_cmult_en', 'on', ...
            'pipeline_latency', '2', 'multiplier_implementation', 'embedded multiplier core');
  assert(strcmp(get_param([reused,'/cmult1'], 'floating_point'), 'on'));
  assert(strcmp(get_param([reused,'/a_debus'], 'outputWidth'), '64'));
  set_param(reused, 'floating_point', 'off');
  fixed_args = [fields, {'cmplx_a', 'on', 'cmplx_b', 'on', 'floating_point', 'off', ...
                'multiplier_implementation', 'embedded multiplier core', 'pipeline_latency', '2'}];
  add_block(template, fresh, fixed_args{:}, 'pipeline_cmult_en', 'on');
  assert(strcmp(get_param([reused,'/a_debus'], 'outputWidth'), '16'));
  assert(strcmp(get_param([reused,'/cmult1'], 'floating_point'), 'off'));
  assert(strcmp(get_param([reused,'/cmult1/convert_re'], 'n_bits'), '16'));
  for checkbox = {'on', 'off'}
    if strcmp(checkbox{1}, 'off')
      set_param(reused, 'pipeline_cmult_en', 'off');
      fresh = [root,'/fresh_off'];
      add_block(template, fresh, fixed_args{:}, 'pipeline_cmult_en', 'off');
    end
    assert(isequal(get_param([reused,'/cmult1'], 'MaskValues'), ...
                   get_param([fresh,'/cmult1'], 'MaskValues')));
    for bus = {reused, fresh}
      child = [bus{1},'/cmult1'];
      assert(strcmp(get_param(child, 'pipeline_cmult_en'), checkbox{1}));
      enabled = strcmp(checkbox{1}, 'on');
      assert(str2double(get_param(child, 'pipeline_latency')) == 2*enabled);
      for n = 0:3
        pipe = [child,'/pipeline',num2str(n)];
        if enabled
          check_wire(pipe, 'Register0', 1, 'Register1', 1);
        else
          assert(getSimulinkBlockHandle(pipe) == -1);
        end
      end
    end
  end

  % The shipped fixed-only mask used the old mult%d name.
  load_system('casper_library_correlator');
  delete_block_lines([fresh,'/cmult1']);
  delete_block([fresh,'/cmult1']);
  add_block('casper_library_correlator/cmac/cmult*', [fresh,'/mult1']);
  assert(~isfield(get_param([fresh,'/mult1'], 'DialogParameters'), 'floating_point'));
  set_param(fresh, 'mult_latency', '4');
  assert(getSimulinkBlockHandle([fresh,'/mult1']) == -1);
  assert(strcmp(get_param([fresh,'/cmult1'], 'floating_point'), 'off'));
  assert(strcmp(get_param([fresh,'/cmult1/convert_re'], 'n_bits'), '16'));

  % Both directions of unequal nonscalar broadcasting through the public mask.
  bus = [root,'/broadcast'];
  add_block(template, bus, fields{:}, 'cmplx_a', 'off', 'cmplx_b', 'off', ...
            'max_fanout', '1', 'floating_point', 'on', 'float_type', 'single', ...
            'input_vec_a', '2', 'input_vec_b', '4');
  check_broadcast(bus, 32);
  set_param(bus, 'float_type', 'custom', 'exp_width', '6', 'frac_width', '13', ...
            'input_vec_a', '4', 'input_vec_b', '2');
  check_broadcast(bus, 19);

  % Switch a legal two-lane fixed complex-by-real draw with retained vectors.
  mixed = [root,'/mixed'];
  add_block(template, mixed, 'n_bits_a', '[8 8]', 'bin_pt_a', '7', ...
            'n_bits_b', '[8 8]', 'bin_pt_b', '7', 'cmplx_a', 'on', 'cmplx_b', 'off', ...
            'n_bits_out', '[16 16]', 'bin_pt_out', '[14 14]', 'type_out', '[1 1]', ...
            'quantization', '[2 1]', 'overflow', '[1 0]', 'max_fanout', '2', 'misc', 'off');
  assert(strcmp(get_param([mixed,'/scalar_mult1'], 'precision'), 'Full'));
  assert(strcmp(get_param([mixed,'/scalar_mult1'], 'quantization'), 'Truncate'));
  assert(strcmp(get_param([mixed,'/scalar_mult1'], 'overflow'), 'Wrap'));
  assert(strcmp(get_param([mixed,'/scalar_mult1_cast'], 'quantization'), 'Round  (unbiased: Even Values)'));
  assert(strcmp(get_param([mixed,'/scalar_mult1_cast'], 'overflow'), 'Saturate'));
  assert(strcmp(get_param([mixed,'/scalar_mult1_cast'], 'latency'), '0'));
  assert(strcmp(get_param([mixed,'/scalar_mult3'], 'precision'), 'User Defined'));
  assert(strcmp(get_param([mixed,'/scalar_mult3'], 'quantization'), 'Round  (unbiased: +/- Inf)'));
  assert(getSimulinkBlockHandle([mixed,'/scalar_mult3_cast']) == -1);
  check_wire(mixed, 'scalar_mult1', 1, 'scalar_mult1_cast', 1);
  check_wire(mixed, 'scalar_mult1_cast', 1, 'a*b_bussify', 1);
  check_wire(mixed, 'scalar_mult3', 1, 'a*b_bussify', 3);

  saved = get_param(mixed, 'UserData');
  invalid = {
    'quantization', [1 3],     'Invalid quantization at lane 2: 3';
    'overflow',     [0 3],     'Invalid overflow at lane 2: 3';
    'bin_pt_a',     [7 7 7],   'conflicting component number for bus a';
    'n_bits_a',     [8 8 8],   'Output descriptor count (2) must divide result lane count (3)';
    'type_out',     [1 2],     'Invalid type_out at lane 2: 2';
    'max_fanout',   0,         'MATLAB:bus_mult_init:expectedPositive';
  };
  for row = 1:size(invalid, 1)
    params = rmfield(saved.parameters, 'defaults');
    params.(invalid{row, 1}) = invalid{row, 2};
    args = [fieldnames(params), struct2cell(params)].';
    try
      bus_mult_init(mixed, args{:});
      error('Expected an invalid bus_mult parameter to fail redraw.');
    catch ex
      if strcmp(invalid{row, 1}, 'max_fanout')
        assert(strcmp(ex.identifier, invalid{row, 3}) && contains(ex.message, 'max_fanout'), ex.message);
      else
        assert(strcmp(ex.message, invalid{row, 3}), ex.message);
      end
    end
    assert(isequal(get_param(mixed, 'UserData'), saved));
    check_wire(mixed, 'a_debus', 1, 'scalar_mult1', 1);
    check_wire(mixed, 'scalar_mult1', 1, 'scalar_mult1_cast', 1);
    check_wire(mixed, 'scalar_mult1_cast', 1, 'a*b_bussify', 1);
    check_wire(mixed, 'scalar_mult3', 1, 'a*b_bussify', 3);
  end

  set_param(mixed, 'input_vec_a', '2', 'input_vec_b', '2', 'floating_point', 'on');
  assert(getSimulinkBlockHandle([mixed,'/scalar_mult1_cast']) == -1);
  assert(getSimulinkBlockHandle([mixed,'/scalar_mult2_cast']) == -1);
  assert(strcmp(get_param(mixed, 'n_bits_out'), '[16 16]'));
  assert(strcmp(get_param(mixed, 'quantization'), '[2 1]'));
  assert(strcmp(get_param([mixed,'/a*b_bussify'], 'inputNum'), '4'));
  for side = {'a', 'b'}
    expand = [mixed,'/',side{1},'_debus'];
    count = 2 + 2*strcmp(side{1}, 'a');
    assert(strcmp(get_param(expand, 'outputWidth'), mat2str(32*ones(1,count))));
    assert(strcmp(get_param(expand, 'outputBinaryPt'), mat2str(zeros(1,count))));
  end
  for lane = 1:4
    name = ['scalar_mult',num2str(lane)];
    assert(strcmp(get_param([mixed,'/',name], 'precision'), 'Full'));
    for side = {'a', 'b'}
      operand = [name,'_',side{1}];
      assert(strcmp(get_param([mixed,'/',operand], 'arith_type'), 'Floating-point'));
      assert(strcmp(get_param([mixed,'/',operand], 'bin_pt'), '24'));
      check_wire(mixed, operand, 1, name, 1+strcmp(side{1}, 'b'));
    end
    output = ['reint_out',num2str(lane)];
    assert(strcmp(get_param([mixed,'/',output], 'bin_pt'), '0'));
    check_wire(mixed, name, 1, output, 1);
    check_wire(mixed, output, 1, 'a*b_bussify', lane);
  end

  % Explicit initializer widths differ from the saved parent edits.
  tap = [root,'/tap'];
  add_block('casper_library_pfbs/pfb_fir_taps', tap);
  assert(strcmp(get_param(tap, 'n_bits_data'), '8'));
  for count = 1:2
    pfb_fir_taps_init(tap, 'n_inputs', uint8(0), 'pfb_size', uint8(1), 'complex', 'off', ...
        'n_taps', uint8(count), 'n_bits_data', uint8(10), 'n_bits_coeff', uint16(12), 'bin_pt_coeff', uint16(11));
    mult = [tap,'/bus_mult/scalar_mult1'];
    assert(strcmp(get_param(mult, 'n_bits'), '22'));
    product_point = str2double(get_param(mult, 'bin_pt'));
    assert(product_point == 20);
    assert(floor((2^-9 * 2^-11) * 2^product_point) == 1);
    state = get_param(tap, 'UserData');
    assert(state.parameters.draw_version == 6);
    if count == 1
      check_wire(tap, 'sync', 1, 'dsync0', 1);
      assert(getSimulinkBlockHandle([tap,'/sync_delay1']) == -1);
      assert(getSimulinkBlockHandle([tap,'/accepted_sync']) == -1);
    else
      assert(strcmp(get_param([tap,'/tap_split'], 'outputWidth'), '22'));
      assert(strcmp(get_param([tap,'/bus_adder_tree'], 'bin_pts'), '20'));
      for stale = {'sync_delay', 'sync_load', 'sync_due', 'sync_pending', 'sync_delay2', 'accepted_sync1'}
        assert(getSimulinkBlockHandle([tap,'/',stale{1}]) == -1);
      end
      assert(strcmp(get_param([tap,'/sync_delay1'], 'DelayLen'), '2'));
      check_wire(tap, 'sync', 1, 'sync_delay1', 1);
      check_wire(tap, 'en', 1, 'sync_delay1', 2);
      check_wire(tap, 'sync_delay1', 1, 'accepted_sync', 1);
      check_wire(tap, 'en', 1, 'accepted_sync', 2);
      check_wire(tap, 'accepted_sync', 1, 'dsync0', 1);
      check_wire(tap, 'sync', 1, 'counter', 1);
      check_wire(tap, 'en', 1, 'counter', 2);
    end
  end
  % Multi-tap async cascade qualifies each length-P sync_delay_en stage with en.
  pfb_fir_taps_init(tap, 'n_inputs', uint8(0), 'pfb_size', uint8(2), 'complex', 'off', ...
      'n_taps', uint8(4), 'async', 'on');
  for stage = 1:3
    sname = ['sync_delay', num2str(stage)];
    assert(strcmp(get_param([tap,'/',sname], 'DelayLen'), '4'));
    if stage == 1
      check_wire(tap, 'sync', 1, sname, 1);
    else
      check_wire(tap, ['accepted_sync', num2str(stage-1)], 1, sname, 1);
    end
    check_wire(tap, 'en', 1, sname, 2);
    if stage == 3
      qname = 'accepted_sync';
    else
      qname = ['accepted_sync', num2str(stage)];
    end
    assert(strcmp(get_param([tap,'/',qname], 'logical_function'), 'AND'));
    assert(str2double(get_param([tap,'/',qname], 'latency')) == 0);
    check_wire(tap, sname, 1, qname, 1);
    check_wire(tap, 'en', 1, qname, 2);
  end
  check_wire(tap, 'accepted_sync', 1, 'dsync0', 1);
  % Five history taps with four 16-bit components need a 320-bit RAM word.
  pfb_fir_taps_init(tap, 'n_inputs', uint8(0), 'pfb_size', uint8(3), 'n_streams', uint8(2), ...
      'n_taps', uint8(6), 'n_bits_data', uint8(16), 'complex', 'on', 'async', 'off');
  assert(strcmp(get_param([tap,'/unused_ram_din'], 'n_bits'), '320'));
  assert(getSimulinkBlockHandle([tap,'/accepted_sync']) == -1);
  assert(getSimulinkBlockHandle([tap,'/accepted_sync1']) == -1);
  check_wire(tap, 'sync', 1, 'sync_delay1', 1);
  for stage = 1:5
    assert(strcmp(get_param([tap,'/sync_delay',num2str(stage)], 'DelayLen'), '8'));
    if stage < 5
      check_wire(tap, ['sync_delay',num2str(stage)], 1, ['sync_delay',num2str(stage+1)], 1);
    end
  end
  check_wire(tap, 'sync_delay5', 1, 'dsync0', 1);
  % Shrink and switch back to async. P=1 has no phase counter. An
  % identical initializer call must preserve the stages and their wiring.
  args = {'n_inputs', 0, 'pfb_size', 0, 'complex', 'off', 'n_taps', 3, 'async', 'on'};
  pfb_fir_taps_init(tap, args{:});
  saved = get_param(tap, 'UserData');
  first = get_param([tap,'/sync_delay1'], 'Handle');
  pfb_fir_taps_init(tap, args{:});
  assert(isequal(saved, get_param(tap, 'UserData')));
  assert(first == get_param([tap,'/sync_delay1'], 'Handle'));
  for stale = {'sync_delay3', 'sync_delay4', 'sync_delay5', 'accepted_sync2', 'counter'}
    assert(getSimulinkBlockHandle([tap,'/',stale{1}]) == -1);
  end
  for stage = 1:2
    name = ['sync_delay',num2str(stage)];
    assert(strcmp(get_param([tap,'/',name], 'DelayLen'), '1'));
    check_wire(tap, 'en', 1, name, 2);
  end
  check_wire(tap, 'sync', 1, 'sync_delay1', 1);
  check_wire(tap, 'sync_delay1', 1, 'accepted_sync1', 1);
  check_wire(tap, 'en', 1, 'accepted_sync1', 2);
  check_wire(tap, 'accepted_sync1', 1, 'sync_delay2', 1);
  check_wire(tap, 'sync_delay2', 1, 'accepted_sync', 1);
  check_wire(tap, 'en', 1, 'accepted_sync', 2);
  check_wire(tap, 'accepted_sync', 1, 'dsync0', 1);
  pfb_fir_taps_init(tap, 'n_taps', 1, 'async', 'off');
  check_wire(tap, 'sync', 1, 'dsync0', 1);
  for stale = {'sync_delay1', 'sync_delay2', 'accepted_sync1', 'accepted_sync', 'en'}
    assert(getSimulinkBlockHandle([tap,'/',stale{1}]) == -1);
  end
  collision = [root,'/data_bits'];
  add_block('casper_library_pfbs/pfb_fir_taps', collision, 'n_taps', '1', 'async', 'off');
  add_block('built-in/Inport', [root,'/drive']);
  add_block('built-in/Outport', [root,'/capture']);
  add_line(root, 'drive/1', 'data_bits/2');
  add_line(root, 'data_bits/2', 'capture/1');
  for latency = [2 3]
    set_param(collision, 'n_taps', '4', 'add_latency', num2str(latency));
    assert(getSimulinkBlockHandle([collision,'/data_bits']) ~= -1);
    check_wire(root, 'drive', 1, 'data_bits', 2);
    check_wire(root, 'data_bits', 2, 'capture', 1);
  end
  check_products();
  check_async_marker();
  check_async_cascade(0:17, [17; 19], [2; 4]);
  check_async_cascade([0:7 16:25], [27; 28], [4; 5]);
  check_custom_windows(root);
end

function check_broadcast(bus, width)
  assert(strcmp(get_param([bus,'/a*b_bussify'], 'inputNum'), '4'));
  for name = {'a_debus', 'b_debus'}
    expand = [bus,'/',name{1}];
    assert(strcmp(get_param(expand, 'outputWidth'), mat2str(repmat(width, 1, 4))));
    assert(strcmp(get_param(expand, 'outputBinaryPt'), '[0 0 0 0]'));
    assert(strcmp(get_param(expand, 'outputArithmeticType'), '[0 0 0 0]'));
  end
end

function check_custom_windows(root)
  directory = tempname;
  mkdir(directory);
  addpath(directory, '-begin');
  cleanup = onCleanup(@() remove_window(directory));
  write_window(directory, 'ones(n,1)/8');

  generic = [root,'/generic'];
  add_block('casper_library_pfbs/pfb_fir_generic', generic, 'TotalTaps', '4', ...
            'PFBSize', '3', 'n_inputs', '0', 'WindowType', 'userwindow', 'fwidth', '0');
  % Exercise a repeated initializer call with identical arguments. Read the
  % evaluated table saved by the RAM initializer, not its mask expression.
  args = {'TotalTaps', 4, 'PFBSize', 3, 'n_inputs', 0, 'WindowType', 'userwindow', ...
          'fwidth', 0, 'complex', 'off', 'async', 'off'};
  pfb_fir_generic_init(generic, args{:});
  rom = [generic,'/pfb_fir_coeff_gen/rom'];
  state = get_param(rom, 'UserData');
  assert(isequal(state.parameters.init_vector, ones(8,2)/8));
  assert(strcmp(get_param([generic,'/bus_scale'], 'scale_factor'), '0'));
  assert(strcmp(get_param([generic,'/bus_convert'], 'overflow'), '1'));
  check_wire([generic,'/pfb_fir_taps'], 'sync_delay3', 1, 'dsync0', 1);
  state = get_param(generic, 'UserData');
  assert(state.parameters.draw_version == 5);
  singleton_fir = [root,'/singleton_fir'];
  add_block('casper_library_pfbs/pfb_fir', singleton_fir, 'PFBSize', '3', 'n_inputs', '0', ...
            'TotalTaps', '1', 'mult_spec', '2');
  check_block_version(singleton_fir, 5);
  for lane = 1:2
    assert(strcmp(get_param([singleton_fir,'/pol1_in1_convert',num2str(lane)], 'overflow'), 'Saturate'));
  end

  write_window(directory, '[zeros(n/2,1); 3*ones(n/2,1)/4]');
  pfb_fir_generic_init(generic, args{:});
  state = get_param(rom, 'UserData');
  assert(isequal(state.parameters.init_vector, [zeros(8,2), 3*ones(8,2)/4]));
  assert(strcmp(get_param([generic,'/bus_scale'], 'scale_factor'), '-1'));

  % A change at the rounding threshold leaves the mask expression
  % and folded geometry unchanged. Read the physical BRAM's packed words.
  standalone = [root,'/standalone'];
  add_block('casper_library_pfbs/pfb_fir_coeff_gen', standalone, ...
            'pfb_size', '3', 'n_inputs', '0', 'n_taps', '4', ...
            'n_bits_coeff', '8', 'WindowType', 'userwindow', 'fwidth', '0');
  args = {'pfb_size', 3, 'n_inputs', 0, 'n_taps', 4, 'n_bits_coeff', 8, ...
          'WindowType', 'userwindow', 'fwidth', 0};
  windows = {'0.5039062499999997*ones(n,1)', '0.5039062500000003*ones(n,1)'};
  for draw = 1:2
    write_window(directory, windows{draw});
    pfb_fir_coeff_gen_init(standalone, args{:});
    ram = get_param([standalone,'/rom/bram0_0'], 'UserData');
    assert(isequal(ram.initVector, repmat(257*(63+draw), 1, 8)));
  end

  rounding = 'Round  (unbiased: Even Values)';
  args = {'PFBSize', 4, 'n_inputs', 0, 'TotalTaps', int32(4), 'mult_spec', [2 2 2 2], ...
          'bram_latency', uint8(2), 'mult_latency', uint16(3), ...
          'WindowType', 'userwindow', 'fwidth', 0, 'BitWidthIn', 5, ...
          'CoeffBitWidth', 5, 'BitWidthOut', 9, 'quantization', rounding};
  for kind = {'pfb_fir', 'pfb_fir_real'}
    [probe, probe_cleanup] = new_vmc_model();
    fir = [probe,'/fir'];
    write_window(directory, 'ones(n,1)/8');
    add_block(['casper_library_pfbs/',kind{1}], fir, 'PFBSize', '4', 'n_inputs', '0', ...
              'TotalTaps', 'int32(4)', 'mult_spec', '[2 2 2 2]', 'WindowType', 'userwindow', ...
              'bram_latency', 'uint8(2)', 'mult_latency', 'uint16(3)', ...
              'fwidth', '0', 'BitWidthIn', '5', 'CoeffBitWidth', '5', ...
              'BitWidthOut', '9', 'quantization', rounding);
    time = (0:220)';
    iq = strcmp(kind{1}, 'pfb_fir');
    stimulus(probe, 'impulse', time, (1+32*iq)*(time == 100), 5*(1+iq), false);
    stimulus(probe, 'sync', time, time == 0, 1, true);
    add_line(probe, 'sync/1', 'fir/1');
    add_line(probe, 'impulse/1', 'fir/2');
    record(probe, 'fir/2', 'filtered');
    for draw = 1:2
      if draw == 1
        code = 2; scale = 0; mode = 'Truncate';
      else
        write_window(directory, '11*ones(n,1)/16');
        code = 11; scale = -2; mode = rounding;
      end
      feval([kind{1},'_init'], fir, args{:});
      state = get_param(fir, 'UserData');
      check_block_version(fir, 4 + iq);
      assert(isa(state.parameters.mult_latency, 'uint16'));
      first = [fir,'/pol1_in1_first_tap'];
      bram = eval(get_param(first, 'bram_latency'));
      assert(isa(bram, 'uint8') && bram == 2);
      assert(str2double(get_param(first, 'mult_latency')) == 3);
      if ~iq
        count = eval(get_param([fir,'/adder_1_1'], 'n_inputs'));
        assert(isa(count, 'int32') && count == 4);
      end
      gen = [fir,'/pol1_in1_coeffs'];
      for tap = 1:4
        rom = [gen,'/ROM',num2str(tap)];
        words = eval(get_param(rom, 'initVector')) * 2^str2double(get_param(rom, 'bin_pt'));
        assert(isequal(words, repmat(code, 1, 16)));
      end
      if strcmp(kind{1}, 'pfb_fir')
        tree = [fir,'/pol1_in1_last_tap/pfb_add_tree'];
        for lane = 1:2
          check_cast([tree,'/convert',num2str(lane)], [tree,'/scale',num2str(lane)], scale, mode);
        end
      else
        check_cast([fir,'/convert_1_1'], [fir,'/scale_1_1'], scale, mode);
      end
      result = sim(probe, 'StopTime', '220', 'ReturnWorkspaceOutputs', 'on');
      values = double(result.get('filtered'));
      assert(numel(values) == numel(time));
      if iq
        values = values/(2^9+1); % both packed components carry the same output code
      else
        values = values*2^8;     % Q1.8 output
      end
      pulses = values(time >= 100 & values ~= 0);
      assert(isequal(pulses, repmat(1+draw, 4, 1)));
    end
    clear probe_cleanup;
  end
end

function check_block_version(blk, expected)
  state = get_param(blk, 'UserData');
  defaults = state.parameters.defaults;
  idx = find(strcmp(defaults(1:2:end), 'block_version'));
  assert(isscalar(idx) && defaults{2*idx} == expected);
end

function check_cast(cast, scaler, scale, mode)
  assert(str2double(get_param(scaler, 'scale_factor')) == scale);
  assert(str2double(get_param(cast, 'bin_pt')) == 8);
  assert(strcmp(get_param(cast, 'quantization'), mode));
  assert(strcmp(get_param(cast, 'overflow'), 'Saturate'));
end

function check_wire(root, src, output, dst, input)
  from = get_param([root,'/',src], 'PortHandles');
  to = get_param([root,'/',dst], 'PortHandles');
  assert(get_param(get_param(to.Inport(input), 'Line'), 'SrcPortHandle') == from.Outport(output));
end

function write_window(directory, expression)
  fid = fopen(fullfile(directory, 'userwindow.m'), 'w');
  assert(fid ~= -1);
  fprintf(fid, 'function w = userwindow(n)\nw = %s;\nend\n', expression);
  fclose(fid);
  clear userwindow;
  rehash;
end

function remove_window(directory)
  clear userwindow;
  rmpath(directory);
  delete(fullfile(directory, 'userwindow.m'));
  rmdir(directory);
end

function check_products()
  [root, cleanup] = new_vmc_model();
  time = (0:35)';
  tag = time == 8;
  stimulus(root, 'tag', time, tag, 1, true);

  template = 'casper_library_bus/bus_mult';
  formats = {'floating_point', 'on', 'float_type', 'single', 'max_fanout', '1', ...
             'n_bits_a', '[8 8]', 'n_bits_b', '[8 8]', 'n_bits_out', '[16 16]', ...
             'type_out', '[1 1]', 'bin_pt_out', '[14 14]', 'mult_latency', '2'};
  packed(root, 'iq', typecast(single([1 1 1 1]), 'uint32'), 32);
  packed(root, 'gains', typecast(single([2 3]), 'uint32'), 32);
  packed(root, 'fixed_iq', 1:6, 8);
  packed(root, 'fixed_gains', [2 3], 8);
  for orientation = 1:2
    name = ['mixed',num2str(orientation)];
    operands = {'iq', 'gains'};
    complex = {'on', 'off'};
    if orientation == 2
      operands = fliplr(operands);
      complex = fliplr(complex);
    end
    add_block(template, [root,'/',name], formats{:}, 'input_vec_a', '2', 'input_vec_b', '2', ...
              'cmplx_a', complex{1}, 'cmplx_b', complex{2}, 'misc', 'off');
    add_line(root, [operands{1},'/1'], [name,'/1']);
    add_line(root, [operands{2},'/1'], [name,'/2']);
    record_bus(root, [name,'/1'], [name,'_result'], 4, 32);

    name = ['column',num2str(orientation)];
    widths = {'uint8([8 8 8])', 'uint16([8;8])'};
    if orientation == 2
      widths = fliplr(widths);
    end
    bus = [root,'/',name];
    add_block(template, bus, 'floating_point', 'off', 'max_fanout', '3', ...
              'n_bits_a', widths{1}, 'n_bits_b', widths{2}, 'bin_pt_a', '0', 'bin_pt_b', '0', ...
              'type_a', 'true', 'type_b', 'true', 'cmplx_a', complex{1}, 'cmplx_b', complex{2}, ...
              'n_bits_out', '16', 'bin_pt_out', '0', 'type_out', 'true', 'misc', 'off');
    ports = {'a_debus','b_debus'};
    for n = 1:2
      count = 4 + 2*strcmp(complex{n}, 'on');
      expand = [bus,'/',ports{n}];
      assert(strcmp(get_param(expand, 'outputWidth'), mat2str(8*ones(1,count))));
      assert(strcmp(get_param(expand, 'outputBinaryPt'), mat2str(zeros(1,count))));
      assert(strcmp(get_param(expand, 'outputArithmeticType'), mat2str(ones(1,count))));
      add_line(root, ['fixed_',operands{n},'/1'], [name,'/',num2str(n)]);
    end
    record_bus(root, [name,'/1'], [name,'_result'], 6, 16);
  end

  % Both complex lanes get (+2.5,-2.5) and then (+1.5,-1.5) at unit gain.
  half_codes = 5*double(tag) + 3*double(time == 9);
  pair = [half_codes, mod(-half_codes, 256)];
  stimulus(root, 'signed_halves', time, [pair pair] * (256.^(3:-1:0))', 32, false);
  packed(root, 'unit_gains', [1 1], 8);
  add_block(template, [root,'/ties'], 'cmplx_a', 'on', 'cmplx_b', 'off', ...
            'n_bits_a', '[8 8]', 'bin_pt_a', '1', 'type_a', '1', ...
            'n_bits_b', '[8 8]', 'bin_pt_b', '0', 'type_b', '1', ...
            'n_bits_out', '[8 8]', 'bin_pt_out', '0', 'type_out', '1', ...
            'quantization', '[2 1]', 'overflow', '[1 0]', 'mult_latency', '2', 'misc', 'on');
  add_line(root, 'signed_halves/1', 'ties/1');
  add_line(root, 'unit_gains/1', 'ties/2');
  add_line(root, 'tag/1', 'ties/3');
  record_bus(root, 'ties/1', 'ties_product', 4, 8);
  record(root, 'ties/2', 'ties_misc');

  % Tag one operand and the misc input on the same clock.
  packed(root, 'one', typecast(single([1 0]), 'uint32'), 32);
  packed(root, 'zero', uint32([0 0]), 32);
  select_tag(root, 'one');
  cm = [root,'/pipelined'];
  add_block(template, cm, formats{:}, 'input_vec_a', '1', 'input_vec_b', '1', ...
            'cmplx_a', 'on', 'cmplx_b', 'on', 'misc', 'on', 'fan_latency', '1', ...
            'add_latency', '1', 'pipeline_cmult_en', 'on', 'pipeline_latency', '2', ...
            'multiplier_implementation', 'embedded multiplier core');
  add_line(root, 'one_tagged/1', 'pipelined/1');
  add_line(root, 'one/1', 'pipelined/2');
  add_line(root, 'tag/1', 'pipelined/3');
  for n = 0:3
    pipe = [cm,'/cmult1/pipeline',num2str(n)];
    assert(strcmp(get_param(pipe, 'csp_latency'), '2'));
    check_wire(pipe, 'Register0', 1, 'Register1', 1);
  end
  misc_pipe = [cm,'/dmisc'];
  assert(strcmp(get_param(misc_pipe, 'latency'), '6'));
  check_wire(cm, 'misci', 1, 'dmisc', 1);
  check_wire(cm, 'dmisc', 1, 'misco', 1);
  record_bus(root, 'pipelined/1', 'cm_result', 2, 32);
  record(root, 'pipelined/2', 'cm_misc');

  % Keep the direct redraw in place when the temporary model compiles.
  scalar = [root,'/scalar'];
  add_block(template, scalar, 'floating_point', 'off', 'cmplx_a', 'off', 'cmplx_b', 'off', ...
            'n_bits_a', '8', 'n_bits_b', '8', 'bin_pt_a', '0', 'bin_pt_b', '0', ...
            'n_bits_out', '16', 'bin_pt_out', '0', 'misc', 'on', 'fan_latency', '0', 'mult_latency', '3');
  saved = get_param(scalar, 'UserData');
  params = rmfield(saved.parameters, 'defaults');
  params.mult_latency = uint8(2);
  args = [fieldnames(params), struct2cell(params)].';
  set_param(scalar, 'MaskInitialization', '');
  bus_mult_init(scalar, args{:});
  assert(strcmp(get_param(scalar, 'mult_latency'), '3'));
  assert(strcmp(get_param([scalar,'/scalar_mult1'], 'latency'), '2'));
  assert(strcmp(get_param([scalar,'/dmisc'], 'latency'), '2'));
  stimulus(root, 'three_tagged', time, 3*double(tag), 8, false);
  stimulus(root, 'two', time, 2*ones(size(time)), 8, false);
  add_line(root, 'three_tagged/1', 'scalar/1');
  add_line(root, 'two/1', 'scalar/2');
  add_line(root, 'tag/1', 'scalar/3');
  record(root, 'scalar/1', 'scalar_product');
  record(root, 'scalar/2', 'scalar_misc');

  % Fixed complex products also pass through the output converters.
  stimulus(root, 'fixed_tag', time, 256*double(tag), 16, false);
  packed(root, 'fixed_one', [1 0], 8);
  for checkbox = {'on','off'}
    name = ['fixed_',checkbox{1}];
    add_block(template, [root,'/',name], 'floating_point', 'off', ...
              'n_bits_a', '8', 'n_bits_b', '8', 'bin_pt_a', '0', 'bin_pt_b', '0', ...
              'n_bits_out', '16', 'bin_pt_out', '0', 'cmplx_a', 'on', 'cmplx_b', 'on', ...
              'fan_latency', '1', 'mult_latency', '2', 'add_latency', '1', 'conv_latency', '2', ...
              'pipeline_cmult_en', checkbox{1}, 'pipeline_latency', '2', 'misc', 'on', ...
              'multiplier_implementation', 'embedded multiplier core');
    add_line(root, 'fixed_tag/1', [name,'/1']);
    add_line(root, 'fixed_one/1', [name,'/2']);
    add_line(root, 'tag/1', [name,'/3']);
    record_bus(root, [name,'/1'], [name,'_product'], 2, 16);
    record(root, [name,'/2'], [name,'_misc']);
  end

  % Only the oldest complex product contributes. The two Q1.7 codes of
  % 64 multiply an isolated (2,-4) input by 1/2 four samples later.
  tap = [root,'/three_taps'];
  add_block('casper_library_pfbs/pfb_fir_taps', tap, 'pfb_size', '1', ...
            'n_inputs', '0', 'n_streams', '1', 'n_taps', '3', 'complex', 'on', ...
            'floating_point', 'on', 'float_type', 'single', 'async', 'off', ...
            'n_bits_coeff', '8', 'bin_pt_coeff', '7', 'mult_latency', '2', ...
            'add_latency', '1', 'bram_latency', '1', 'fan_latency', '1', 'fixed_float_latency', '0');
  packed(root, 'sample', typecast(single([2 -4]), 'uint32'), 32);
  select_tag(root, 'sample');
  packed(root, 'coefficients', [0 0 0 0 64 64], 8);
  stimulus(root, 'no_sync', time, false(size(time)), 1, true);
  add_line(root, 'no_sync/1', 'three_taps/1');
  add_line(root, 'sample_tagged/1', 'three_taps/2');
  add_line(root, 'coefficients/1', 'three_taps/3');
  record_bus(root, 'three_taps/2', 'fir_result', 2, 32);

  % P=1. Stall both the handoff and the final output. Ungated stage 1
  % would load stage 2 at clock 1 and emit an extra marker at clock 2.
  valid = ismember(time, [0 2 4 5]);
  stimulus(root, 'gap_valid', time, valid, 1, true);
  stimulus(root, 'gap_sync', time, time == 0, 1, true);
  stimulus(root, 'gap_data', time, 64*double(time == 0), 8, false);
  stimulus(root, 'gap_coeff', time, 64*ones(size(time)), 24, false);
  add_block('casper_library_pfbs/pfb_fir_taps', [root,'/gap'], ...
            'pfb_size', '0', 'n_inputs', '0', 'n_streams', '1', 'n_taps', '3', ...
            'complex', 'off', 'floating_point', 'off', 'async', 'on', ...
            'n_bits_data', '8', 'n_bits_coeff', '8', 'bin_pt_coeff', '7', ...
            'bram_latency', '1', 'fan_latency', '1', 'mult_latency', '2', 'add_latency', '1');
  add_line(root, 'gap_sync/1', 'gap/1');
  add_line(root, 'gap_data/1', 'gap/2');
  add_line(root, 'gap_coeff/1', 'gap/3');
  add_line(root, 'gap_valid/1', 'gap/4');
  record(root, 'gap/1', 'gap_marker');
  record(root, 'gap/2', 'gap_product');
  record(root, 'gap/3', 'gap_dv');

  % Idle-cycle sync (sync=1 while en=0 at clock 1 after phase advances to 1)
  % must load sync_delay_en and reset counter in lockstep, surviving a stall
  % at clock 3 when Counter==1.
  idle_valid = ismember(time, [0 2 4 5]);
  stimulus(root, 'idle_valid', time, idle_valid, 1, true);
  stimulus(root, 'idle_sync', time, time == 1, 1, true);
  stimulus(root, 'idle_data', time, 64*double(time == 2), 8, false);
  stimulus(root, 'idle_coeff', time, 64*ones(size(time)), 16, false);
  add_block('casper_library_pfbs/pfb_fir_taps', [root,'/idle'], ...
            'pfb_size', '1', 'n_inputs', '0', 'n_streams', '1', 'n_taps', '2', ...
            'complex', 'off', 'floating_point', 'off', 'async', 'on', ...
            'n_bits_data', '8', 'n_bits_coeff', '8', 'bin_pt_coeff', '7', ...
            'bram_latency', '1', 'fan_latency', '1', 'mult_latency', '2', 'add_latency', '1');
  add_line(root, 'idle_sync/1', 'idle/1');
  add_line(root, 'idle_data/1', 'idle/2');
  add_line(root, 'idle_coeff/1', 'idle/3');
  add_line(root, 'idle_valid/1', 'idle/4');
  record(root, 'idle/1', 'idle_marker');
  record(root, 'idle/2', 'idle_product');
  record(root, 'idle/3', 'idle_dv');

  % Periodic 1-per-spectrum sync (mod(t, P) == 0 with P = 4 and n_taps = 3)
  % must propagate every period P after (n_taps - 1) periods without starving.
  stimulus(root, 'per_valid', time, true(size(time)), 1, true);
  stimulus(root, 'per_sync', time, mod(time, 4) == 0, 1, true);
  stimulus(root, 'per_data', time, zeros(size(time)), 8, false);
  stimulus(root, 'per_coeff', time, zeros(size(time)), 24, false);
  add_block('casper_library_pfbs/pfb_fir_taps', [root,'/periodic'], ...
            'pfb_size', '2', 'n_inputs', '0', 'n_streams', '1', 'n_taps', '3', ...
            'complex', 'off', 'floating_point', 'off', 'async', 'on', ...
            'n_bits_data', '8', 'n_bits_coeff', '8', 'bin_pt_coeff', '7', ...
            'bram_latency', '1', 'fan_latency', '1', 'mult_latency', '2', 'add_latency', '1');
  add_line(root, 'per_sync/1', 'periodic/1');
  add_line(root, 'per_data/1', 'periodic/2');
  add_line(root, 'per_coeff/1', 'periodic/3');
  add_line(root, 'per_valid/1', 'periodic/4');
  add_block('built-in/Terminator', [root,'/unused_periodic_data']);
  add_line(root, 'periodic/2', 'unused_periodic_data/1');
  record(root, 'periodic/1', 'periodic_marker');
  record(root, 'periodic/3', 'periodic_dv');

  result = sim(root, 'StopTime', '35', 'ReturnWorkspaceOutputs', 'on');
  % Two history, two multiply and two reduction clocks.
  fabric = 2 + 2 + 2;
  dv = logical(result.get('gap_dv'));
  marker = logical(result.get('gap_marker'));
  products = double(result.get('gap_product'));
  assert(isequal(time(dv), time(valid)+fabric));
  assert(isequal(marker, time == 4+fabric) && all(dv(marker)));
  assert(isequal(time(dv & products ~= 0), time(marker)));
  idle_fabric = 2 + 2 + 1;
  idle_dv = logical(result.get('idle_dv'));
  idle_marker = logical(result.get('idle_marker'));
  idle_products = double(result.get('idle_product'));
  assert(isequal(time(idle_dv), time(idle_valid)+idle_fabric));
  assert(isequal(idle_marker, time == 4+idle_fabric) && all(idle_dv(idle_marker)));
  assert(isequal(time(idle_dv & idle_products ~= 0), 5+idle_fabric));
  periodic_dv = logical(result.get('periodic_dv'));
  periodic_marker = logical(result.get('periodic_marker'));
  assert(isequal(periodic_marker, time >= 8+fabric & mod(time-fabric, 4) == 0) && all(periodic_dv(periodic_marker)));
  assert(isequal(double(result.get('scalar_product')), 6*double(time == 10)));
  assert(isequal(logical(result.get('scalar_misc')), time == 10));
  assert(isequal(logical(result.get('ties_misc')), time == 10));
  tied = double(time == 10)*[2 -2 3 -3] + double(time == 11)*[2 -2 2 -2];
  for n = 1:4
    words = result.get(sprintf('ties_product_%d', 5-n));
    assert(numel(words) == numel(time));
    assert(isequal(mod(double(words(:)) + 128, 256) - 128, tied(:,n)));
  end
  expected = [2 2 3 3];
  for orientation = 1:2
    for n = 1:4
      words = result.get(sprintf('mixed%d_result_%d', orientation, 5-n));
      assert(numel(words) == numel(time));
      assert(all(typecast(uint32(words(4:end)), 'single') == expected(n)));
    end
  end
  % At fanout three the split pair selects the second gain (2, 3, 3).
  expected_fixed = [2 4 9 12 15 18];
  for orientation = 1:2
    for n = 1:6
      words = result.get(sprintf('column%d_result_%d', orientation, 7-n));
      assert(numel(words) == numel(time));
      assert(all(double(words(5:end)) == expected_fixed(n)));
    end
  end
  for checkbox = {'on','off'}
    name = ['fixed_',checkbox{1}];
    expected_tag = time == 14 + 2*strcmp(checkbox{1}, 'on');
    words = result.get([name,'_product_2']);
    assert(isequal(double(words(:)), double(expected_tag)));
    assert(isequal(logical(result.get([name,'_misc'])), expected_tag));
  end
  % One fan clock, two multiply clocks, two extra registers, one add.
  expected_tag = time == 14;
  misc = result.get('cm_misc');
  real = result.get('cm_result_2');
  assert(isequal(logical(misc(:)), expected_tag));
  assert(isequal(typecast(uint32(real(:)), 'single'), single(expected_tag)));
  for n = 1:2
    words = result.get(sprintf('fir_result_%d', 3-n));
    gains = [1 -2];
    assert(isequal(typecast(uint32(words(:)), 'single'), single(time == 18)*gains(n)));
  end
end

function check_async_marker()
  [root, cleanup] = new_vmc_model();
  time = (0:54)';
  % Name, address bits, BRAM clocks, accepted clocks, sync in, sync out, marked valid IDs.
  cases = {
    'full',          2, 2, 0:30,          8,       12,       6;
    'single_gap',    2, 2, [0:11 13:30],  8,       12,       6;
    'isolated',      1, 3, 7,             7,        9,       [];
    'burst',         1, 3, 0:3,           3,        5,       10;
    'shallow_gap',   1, 3, [0:6 8:15],    8,        9,       14;
    'after_idle',    1, 3, [0:4 12 13],  12,       15,       13;
    'overlap',       4, 2, [0:19 23:50], [16 32], [35; 48], [14; 27];
  };
  for row = 1:size(cases,1)
    [name, bits, latency, clocks, sync] = cases{row,1:5};
    valid = ismember(time, clocks);
    ids = max(0, cumsum(valid)-1) + 10*(bits == 1);
    add_block('casper_library_pfbs/tap_async', [root,'/',name], 'this_tap', '1', 'total_taps', '2', ...
              'pfb_bits', num2str(bits), 'simul_bits', '0', 'bram_latency', num2str(latency), ...
              'mult_latency', '2', 'coeff_bits', '8', 'data_in_bits', '8', 'debug_mode', 'on');
    stimulus(root, [name,'_id'], time, ids, 16, false);
    stimulus(root, [name,'_sync'], time, ismember(time, sync), 1, true);
    stimulus(root, [name,'_coeff'], time, 256*(30+time)+2, 16, false);
    stimulus(root, [name,'_valid'], time, valid, 1, true);
    inputs = {'id','sync','coeff','valid'};
    for n = 1:numel(inputs)
      add_line(root, [name,'_',inputs{n},'/1'], [name,'/',num2str(n)]);
    end
    record(root, [name,'/1'], [name,'_data']);
    record(root, [name,'/2'], [name,'_marker']);
    record(root, [name,'/3'], [name,'_coeff_out']);
    record(root, [name,'/4'], [name,'_dv']);
    record(root, [name,'/5'], [name,'_product']);
  end
  result = sim(root, 'StopTime', num2str(time(end)), 'ReturnWorkspaceOutputs', 'on');
  for row = 1:size(cases,1)
    [name, bits, latency, clocks] = cases{row,1:4};
    clocks = clocks(:);
    ids = (0:numel(clocks)-1)' + 10*(bits == 1);
    dv = logical(result.get([name,'_dv']));
    data = double(result.get([name,'_data']));
    marked = logical(result.get([name,'_marker']));
    coeff = double(result.get([name,'_coeff_out']));
    product = double(result.get([name,'_product']));
    assert(all([numel(dv), numel(data), numel(marked), numel(coeff), numel(product)] == numel(time)));
    assert(isequal(time(dv), clocks+latency));
    expected = [zeros(2^bits,1); ids];
    assert(isequal(data(dv), expected(1:numel(clocks))));
    assert(isequal(time(marked), cases{row,6}));
    assert(isequal(data(dv & marked), cases{row,7}(:)));
    assert(isequal(coeff(dv), 30+clocks));
    assert(isequal(product(ismember(time, clocks+latency+2)), 2*ids));
  end
end

function check_async_cascade(clocks, marker_clocks, marked_samples)
  [root, cleanup] = new_vmc_model();
  time = (0:40)';
  valid = ismember(time, clocks);
  stimulus(root, 'sample', time, max(0, cumsum(valid)-1), 16, false);
  stimulus(root, 'sync_in', time, ismember(time, clocks([9 11])), 1, true);
  % Only the last tap contributes. Its gain of eight cancels the tree scale.
  stimulus(root, 'coeff', time, (8*2^16)*ones(size(time)), 24, false);
  stimulus(root, 'valid', time, valid, 1, true);
  common = {'total_taps', '3', 'coeff_bits', '8', 'data_in_bits', '8', ...
            'mult_latency', '2', 'debug_mode', 'on'};
  for tap = 1:2
    add_block('casper_library_pfbs/tap_async', [root,'/tap',num2str(tap)], common{:}, ...
              'pfb_bits', '1', 'simul_bits', '0', 'bram_latency', '3', 'this_tap', num2str(tap));
  end
  add_block('casper_library_pfbs/last_tap_async', [root,'/terminal'], common{:}, ...
            'add_latency', '1', 'data_out_bits', '8');
  inputs = {'sample','sync_in','coeff','valid'};
  for n = 1:4
    add_line(root, [inputs{n},'/1'], ['tap1/',num2str(n)]);
  end
  for n = 1:5
    port = ['/',num2str(n)];
    add_line(root, ['tap1',port], ['tap2',port]);
    add_line(root, ['tap2',port], ['terminal',port]);
  end
  record(root, 'terminal/1', 'sample_out');
  record(root, 'terminal/2', 'sync_out');
  record(root, 'terminal/3', 'valid_out');
  result = sim(root, 'StopTime', '40', 'ReturnWorkspaceOutputs', 'on');
  dv = logical(result.get('valid_out'));
  sync = logical(result.get('sync_out'));
  samples = double(result.get('sample_out'));
  assert(all([numel(dv), numel(sync), numel(samples)] == numel(time)));
  % Six RAM clocks, two multiply clocks, two adder clocks and one convert.
  assert(isequal(time(dv), clocks(:)+11));
  assert(isequal(samples(dv), [zeros(4,1); (0:numel(clocks)-5)']));
  assert(isequal(time(sync), marker_clocks) && all(dv(sync)));
  assert(isequal(samples(sync), marked_samples));
end

function [mdl, cleanup] = new_vmc_model()
  tmp_dir = tempname;
  [~, mdl] = fileparts(tmp_dir);
  mkdir(tmp_dir);
  cleanup = onCleanup(@() close_vmc_model(mdl, tmp_dir));
  new_system(mdl);
  set_param(mdl, 'Solver', 'FixedStepDiscrete', 'FixedStep', '1');
  load_system('vmcUtilities');
  hub = [mdl '/Hub'];
  add_block('vmcUtilities/Vitis Model Composer Hub', hub);
  save_system(mdl, fullfile(tmp_dir, [mdl '.slx']));
  vmchub_set_param(hub, mdl, 'SelectHardware', 'xczu48dr-ffvg1517-2-e');
end

function close_vmc_model(mdl, tmp_dir)
  if bdIsLoaded(mdl), close_system(mdl, 0); end
  if isfolder(tmp_dir), rmdir(tmp_dir, 's'); end
end

function stimulus(root, name, time, values, width, boolean)
  ws = get_param(root, 'ModelWorkspace');
  variable = [name,'_samples'];
  ws.assignin(variable, [time, double(values)]);
  add_block('simulink/Sources/From Workspace', [root,'/',name,'_source'], ...
            'VariableName', variable, 'Interpolate', 'off', 'SampleTime', '1', ...
            'OutputAfterFinalValue', 'Holding final value');
  if boolean
    format = {'gui_display_data_type', 'Boolean', 'arith_type', 'Boolean'};
  else
    format = {'gui_display_data_type', 'Fixed-point', 'arith_type', 'Unsigned', ...
              'n_bits', num2str(width), 'bin_pt', '0'};
  end
  add_block('xbsIndex_r4/Gateway In', [root,'/',name], format{:}, 'period', '1');
  add_line(root, [name,'_source/1'], [name,'/1']);
end

function packed(root, name, words, width)
  add_block('xbsIndex_r4/Concat', [root,'/',name], 'num_inputs', num2str(numel(words)));
  for n = 1:numel(words)
    field = [name,'_',num2str(n)];
    add_block('xbsIndex_r4/Constant', [root,'/',field], 'const', sprintf('%u', words(n)), ...
              'gui_display_data_type', 'Fixed-point', 'arith_type', 'Unsigned', ...
              'n_bits', num2str(width), 'bin_pt', '0', ...
              'explicit_period', 'on', 'period', '1');
    add_line(root, [field,'/1'], [name,'/',num2str(n)]);
  end
end

function select_tag(root, name)
  mux = [name,'_tagged'];
  add_block('xbsIndex_r4/Mux', [root,'/',mux], 'inputs', '2', 'latency', '0');
  add_line(root, 'tag/1', [mux,'/1']);
  add_line(root, 'zero/1', [mux,'/2']);
  add_line(root, [name,'/1'], [mux,'/3']);
end

function record_bus(root, source, name, count, width)
  add_block('casper_library_flow_control/bus_expand', [root,'/',name], ...
            'mode', 'divisions of equal size', 'outputNum', num2str(count), ...
            'outputWidth', num2str(width), 'outputBinaryPt', '0', 'outputArithmeticType', '0', ...
            'outputToWorkspace', 'off', 'outputToModelAsWell', 'on');
  add_line(root, source, [name,'/1']);
  % bus_expand exposes the most significant word on port 1.
  for port = 1:count
    record(root, sprintf('%s/%d', name, port), sprintf('%s_%d', name, count+1-port));
  end
end

function record(root, source, name)
  % Expose the observed signal as a normal HDL output in the VMC harness.
  add_block('xbsIndex_r4/Gateway Out', [root,'/',name,'_gw']);
  add_block('simulink/Sinks/To Workspace', [root,'/',name], 'VariableName', name, 'SaveFormat', 'Array');
  add_line(root, source, [name,'_gw/1']);
  add_line(root, [name,'_gw/1'], [name,'/1']);
end
