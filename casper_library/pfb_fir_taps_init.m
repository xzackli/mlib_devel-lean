%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%
%                                                                             %
%   SKA Africa                                                                %
%   http://www.kat.ac.za                                                      %
%   Copyright (C) 2013 Andrew Martens (andrew@ska.ac.za)                      %
%                                                                             %
%   This program is free software; you can redistribute it and/or modify      %
%   it under the terms of the GNU General Public License as published by      %
%   the Free Software Foundation; either version 2 of the License, or         %
%   (at your option) any later version.                                       %
%                                                                             %
%   This program is distributed in the hope that it will be useful,           %
%   but WITHOUT ANY WARRANTY; without even the implied warranty of            %
%   MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the             %
%   GNU General Public License for more details.                              %
%                                                                             %
%   You should have received a copy of the GNU General Public License along   %
%   with this program; if not, write to the Free Software Foundation, Inc.,   %
%   51 Franklin Street, Fifth Floor, Boston, MA 02110-1301 USA.               %
%                                                                             %
%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%

%TODO Dave's adder width optimisation

function pfb_fir_taps_init(blk, varargin)
  clog('entering pfb_fir_taps_init', 'trace');

  defaults = { ...
    'n_streams', 1, ...
    'n_inputs', 2, ...
    'pfb_size', 5, ...
    'n_taps', 4, ...
    'n_bits_data', 8, ...
    'n_bits_coeff', 12, ...
    'bin_pt_coeff', 11, ...
    'complex', 'off', ...
    'floating_point', 'off', ...
    'float_type', 'single', ...
    'exp_width', 8, ...
    'frac_width', 24, ...  
    'fixed_float_latency', 0, ...
    'async', 'on', ...
    'mult_latency', 3, ...
    'add_latency', 2, ...
    'fan_latency', 2, ... 
    'bram_latency', 2, ...
    'multiplier_implementation', 'behavioral HDL', ... 'embedded multiplier core' 'standard core' ...
    'bram_optimization', 'Area', ... 'Speed', 'Area'
    'block_version', 6, ...
  };
  
  check_mask_type(blk, 'pfb_fir_taps');

  state_args = {'defaults', defaults, 'draw_version', 6, 'drawing_version', 3, varargin{:}};
  if same_state(blk, state_args{:}), return, end
  munge_block(blk, varargin{:});

  n_streams                   = double(get_var('n_streams', 'defaults', defaults, varargin{:}));
  n_inputs                    = double(get_var('n_inputs', 'defaults', defaults, varargin{:}));
  pfb_size                    = double(get_var('pfb_size', 'defaults', defaults, varargin{:}));
  n_taps                      = double(get_var('n_taps', 'defaults', defaults, varargin{:}));
  n_bits_data                 = double(get_var('n_bits_data', 'defaults', defaults, varargin{:}));
  n_bits_coeff                = double(get_var('n_bits_coeff', 'defaults', defaults, varargin{:}));
  bin_pt_coeff                = double(get_var('bin_pt_coeff', 'defaults', defaults, varargin{:}));
  complex                     = get_var('complex', 'defaults', defaults, varargin{:});
  floating_point              = get_var('floating_point', 'defaults', defaults, varargin{:});
  float_type                  = get_var('float_type', 'defaults', defaults, varargin{:});
  exp_width                   = double(get_var('exp_width', 'defaults', defaults, varargin{:}));
  frac_width                  = double(get_var('frac_width', 'defaults', defaults, varargin{:}));
  fixed_float_latency         = double(get_var('fixed_float_latency', 'defaults', defaults, varargin{:}));
  async                       = get_var('async', 'defaults', defaults, varargin{:});
  mult_latency                = double(get_var('mult_latency', 'defaults', defaults, varargin{:}));
  add_latency                 = double(get_var('add_latency', 'defaults', defaults, varargin{:}));
  bram_latency                = double(get_var('bram_latency', 'defaults', defaults, varargin{:}));
  fan_latency                 = double(get_var('fan_latency', 'defaults', defaults, varargin{:}));
  multiplier_implementation   = get_var('multiplier_implementation', 'defaults', defaults, varargin{:});
  bram_optimization           = get_var('bram_optimization', 'defaults', defaults, varargin{:});

  if strcmp(complex, 'on'), mult_factor = 2;
  else, mult_factor = 1;
  end

  n_outputs = (2^n_inputs)*n_streams;
  phase_bits = pfb_size - n_inputs;
  component_count = mult_factor*n_outputs;
  product_count = n_taps*component_count;
  history_latency = fan_latency+bram_latency;
  phase_count = 2^phase_bits;

  % Accept both the evaluated checkbox and the literal from older masks.
  floating_point = strcmp(floating_point, 'on') || ...
    ((isnumeric(floating_point) || islogical(floating_point)) && isscalar(floating_point) && floating_point == 1);

  % Check for floating point
  if (floating_point == 1)
      float_en = 'on';
      
      if isequal(float_type, 2) || strcmp(float_type, 'custom')
          float_type_sel = 'custom';
          float_precision = 'Custom';

      else
          float_type_sel = 'single';
          float_precision = 'Single';
          exp_width = 8;
          frac_width = 24;
      end
      % The public floating mask disables n_bits_data and may still hold 8.
      n_bits_data = double(exp_width) + double(frac_width);
  else
      float_en = 'off';  
      float_type_sel = 'single';
      exp_width = 8;
      frac_width = 24;
      fixed_float_latency = 0; % Disable if floating point not enabled 
  end
  

  % A child mask can fail after these lines are removed.
  previous = get_param(blk, 'UserData');
  if isstruct(previous) && isfield(previous, 'state'),
    previous.state = [];
    set_param(blk, 'UserData', previous);
  end
  delete_lines(blk);

  %default empty block for storage in library
  if n_taps == 0 | n_streams == 0,
    clean_blocks(blk);
    set_param(blk, 'AttributesFormatString', '');
    save_state(blk, state_args{:});  % Save and back-populate mask parameter values
    clog('exiting pfb_fir_taps_init','trace');
    return;
  end

  reduction_latency = nextpow2(n_taps) * add_latency;

  % sync

  reuse_block(blk, 'sync', 'built-in/Inport', 'Port', '1', 'Position', [70 23 100 37]);

  reuse_block(blk, 'dsync0', 'xbsIndex_r4/Delay', 'reg_retiming', 'on', ...
    'latency', num2str(history_latency), 'Position', [415 40 450 60]);
  


  if (fixed_float_latency > 0)
    reuse_block(blk, 'dsync_ffl', 'xbsIndex_r4/Delay', 'reg_retiming', 'on', ...
        'latency', num2str(fixed_float_latency), 'Position', [695 40 730 60]);
        add_line(blk, 'dsync0/1', 'dsync_ffl/1');

        reuse_block(blk, 'dsync1', 'xbsIndex_r4/Delay', 'reg_retiming', 'on', ...
        'latency', num2str(mult_latency), 'Position', [695 40 730 60]);
        add_line(blk, 'dsync_ffl/1', 'dsync1/1');
  else
        reuse_block(blk, 'dsync1', 'xbsIndex_r4/Delay', 'reg_retiming', 'on', ...
        'latency', num2str(mult_latency), 'Position', [695 40 730 60]);
        add_line(blk, 'dsync0/1', 'dsync1/1'); 
  end
  
  
  reuse_block(blk, 'dsync2', 'xbsIndex_r4/Delay', 'reg_retiming', 'on', ...
    'latency', num2str(reduction_latency), 'Position', [925 40 960 60]);
  add_line(blk, 'dsync1/1', 'dsync2/1');
  
  reuse_block(blk, 'sync_out', 'built-in/Outport', 'Port', '1', 'Position', [1065 43 1095 57]);
  add_line(blk, 'dsync2/1', 'sync_out/1');
  
  % din
  
  reuse_block(blk, 'din', 'built-in/Inport', 'Port', '2', 'Position', [70 448 100 462]);
  
  reuse_block(blk, 'ddin', 'xbsIndex_r4/Delay', 'reg_retiming', 'off', ...
    'latency', num2str(history_latency), 'Position', [415 445 450 465]);
  data_input = 'din/1';
  if n_taps > 1
    % Store raw words so a phase register and a RAM read have identical types.
    reuse_block(blk, 'data_bits', 'xbsIndex_r4/Reinterpret', ...
      'force_arith_type', 'on', 'arith_type', 'Unsigned', ...
      'force_bin_pt', 'on', 'bin_pt', '0', 'Position', [125 445 155 465]);
    add_line(blk, 'din/1', 'data_bits/1');
    data_input = 'data_bits/1';
  end
  add_line(blk, data_input, 'ddin/1');
  
  % coeffs

  reuse_block(blk, 'coeffs', 'built-in/Inport', 'Port', '3', 'Position', [70 503 100 517]);

  reuse_block(blk, 'dcoeffs', 'xbsIndex_r4/Delay', 'reg_retiming', 'on', ...
    'latency', num2str(history_latency), 'Position', [415 500 450 520]);
  add_line(blk, 'coeffs/1', 'dcoeffs/1');
  
  % en

  if strcmp(async, 'on'),
    reuse_block(blk, 'en', 'built-in/Inport', 'Port', '4', 'Position', [70 98 100 112]);

    reuse_block(blk, 'den0', 'xbsIndex_r4/Delay', 'reg_retiming', 'on', ...
      'latency', num2str(history_latency), 'Position', [415 95 450 115]);
    add_line(blk, 'en/1', 'den0/1');
    
    
    if (fixed_float_latency > 0)
        reuse_block(blk, 'den_ffl', 'xbsIndex_r4/Delay', 'reg_retiming', 'on', ...
          'latency', num2str(fixed_float_latency), 'Position', [695 95 730 115]);
        add_line(blk, 'den0/1', 'den_ffl/1'); 
        
        reuse_block(blk, 'den1', 'xbsIndex_r4/Delay', 'reg_retiming', 'on', ...
          'latency', num2str(mult_latency), 'Position', [695 95 730 115]);
        add_line(blk, 'den_ffl/1', 'den1/1'); 
        
    else
        reuse_block(blk, 'den1', 'xbsIndex_r4/Delay', 'reg_retiming', 'on', ...
          'latency', num2str(mult_latency), 'Position', [695 95 730 115]);
        add_line(blk, 'den0/1', 'den1/1');        
    end
       

    
    reuse_block(blk, 'den2', 'xbsIndex_r4/Delay', 'reg_retiming', 'on', ...
      'latency', num2str(reduction_latency), 'Position', [925 95 960 115]);
    add_line(blk, 'den1/1', 'den2/1');

  end

  % sync delay so that sync emerges at same point in data stream it entered delays

  enable = '';
  if strcmp(async, 'on')
    delay_type = 'casper_library_delays/sync_delay_en';
    enable = 'en/1';
  else
    delay_type = 'casper_library_delays/sync_delay';
  end

  if n_taps == 1
    add_line(blk, 'sync/1', 'dsync0/1');
  else
    sync_source = 'sync/1';
    % Each counter can expire and reload on the same spectrum boundary.
    % Only the first stage sees raw sync, just like the phase counter.
    stage_delay = num2str(phase_count);
    for stage = 1:n_taps-1
      stage_name = ['sync_delay', num2str(stage)];
      % Keep the cascade between the enable and history rows. Wrap very
      % long chains to the right of the datapath within Simulink coordinates.
      x_stage = 240 + 155*mod(stage-1, 180);
      y_stage = 135 + 85*floor((stage-1)/180);
      if stage > 180
        x_stage = x_stage + 920;
      end
      reuse_block(blk, stage_name, delay_type, ...
        'DelayLen', stage_delay, 'Position', [x_stage y_stage x_stage+55 y_stage+50]);
      add_line(blk, sync_source, [stage_name, '/1']);
      sync_source = [stage_name, '/1'];
      if ~isempty(enable)
        add_line(blk, enable, [stage_name, '/2']);
        % sync_delay_en holds count==1 across disabled clocks and reloads even
        % when en==0; gate every stage output with en so downstream stages and
        % dsync0 observe only the single enabled due beat.
        if stage == n_taps-1
          qual_name = 'accepted_sync';
        else
          qual_name = ['accepted_sync', num2str(stage)];
        end
        sync_source = qualify(blk, qual_name, sync_source, enable, y_stage+8, x_stage+90);
      end
    end
    add_line(blk, sync_source, 'dsync0/1');
  end

  % Preserve tap-major order, with the current sample first and the oldest last.
  mult_data = 'ddin/1';
  if n_taps > 1
    if phase_count > 1
      reuse_block(blk, 'counter', 'xbsIndex_r4/Counter', ...
        'cnt_type', 'Free Running', 'operation', 'Up', 'start_count', '0', ...
        'cnt_by_val', '1', 'arith_type', 'Unsigned', 'n_bits', num2str(phase_bits), ...
        'bin_pt', '0', 'rst', 'on', 'en', async, 'Position', [155 133 200 182]);
      add_line(blk, 'sync/1', 'counter/1');
      if ~isempty(enable)
        add_line(blk, enable, 'counter/2');
      end
    end

    word_width = component_count*n_bits_data;
    history_width = (n_taps-1)*word_width;
    if phase_count <= history_latency || phase_count == 1 || history_latency == 0
      % A register bank reads and updates a phase in one clock, even on early sync.
      history = phase_registers(blk, data_input, enable, phase_count, phase_bits, ...
        history_width, word_width);
      history = delay_signal(blk, 'history_align', history, history_latency, [415 270 450 290]);
    else
      % Port B writes the result of a read made history_latency clocks earlier.
      % Both ports have the same internal address-register delay.
      daddr = delay_signal(blk, 'daddr', 'counter/1', history_latency, [415 150 450 170]);
      delayed_enable = '';
      if ~isempty(enable)
        delayed_enable = 'den0/1';
      end
      reuse_block(blk, 'never', 'xbsIndex_r4/Constant', ...
        'const', '0', 'gui_display_data_type', 'Boolean', 'arith_type', 'Boolean', ...
        'explicit_period', 'on', 'period', '1', ...
        'Position', [255 266 275 284]);

      reuse_block(blk, 'tap_delays', 'casper_library_bus/bus_dual_port_ram', ...
              'n_bits', mat2str(repmat(n_bits_data, 1, component_count*(n_taps-1))), ...
              'bin_pts', mat2str(zeros(1, component_count*(n_taps-1))), ...
              'init_vector', ['repmat(zeros(', mat2str(2^(pfb_size-n_inputs)), ', 1), 1, ', num2str(component_count*(n_taps-1)), ')'], ...
              'max_fanout', '1', 'mem_type', 'Block RAM', 'bram_optimization', bram_optimization, ...
              'async_a', 'off', 'async_b', 'off', 'misc', 'off', ...
              'bram_latency', num2str(bram_latency), 'fan_latency', num2str(fan_latency), ...
              'addra_register', 'on', 'addra_implementation', 'core', ...
              'dina_register', 'off', 'dina_implementation', 'behavioral', ...
              'wea_register', 'off', 'wea_implementation', 'behavioral', ...
              'ena_register', 'off', 'ena_implementation', 'behavioral', ...
              'addrb_register', 'on', 'addrb_implementation', 'core', ...
              'dinb_register', 'on', 'dinb_implementation', 'core', ...
              'web_register', 'on', 'web_implementation', 'core', ...
              'enb_register', 'off', 'enb_implementation', 'behavioral', ...
              'Position', [400 202 465 378]);
      reuse_block(blk, 'unused_ram_din', 'xbsIndex_r4/Constant', ...
        'const', '0', 'gui_display_data_type', 'Fixed-point', ...
        'arith_type', 'Unsigned', 'n_bits', num2str(history_width), 'bin_pt', '0', ...
        'explicit_period', 'on', 'period', '1', 'Position', [255 222 275 240]);
      add_line(blk, 'counter/1', 'tap_delays/1');
      add_line(blk, 'unused_ram_din/1', 'tap_delays/2');
      add_line(blk, 'never/1', 'tap_delays/3');
      add_line(blk, daddr, 'tap_delays/4', 'autorouting', 'on');
      if isempty(delayed_enable)
        reuse_block(blk, 'always', 'xbsIndex_r4/Constant', ...
          'const', '1', 'gui_display_data_type', 'Boolean', 'arith_type', 'Boolean', ...
          'explicit_period', 'on', 'period', '1', 'Position', [325 356 345 374]);
        add_line(blk, 'always/1', 'tap_delays/6');
      else
        add_line(blk, delayed_enable, 'tap_delays/6', 'autorouting', 'on');
      end
      reuse_block(blk, 'arnold', 'built-in/Terminator', 'Position', [580 325 600 345]);
      add_line(blk, 'tap_delays/2', 'arnold/1');

      % Ignore a cross-port collision and forward that write's complete history.
      % Then prepend any younger accepted samples of this phase still in flight.
      % This also handles repeated sync resets before regular phase wraparound.
      reuse_block(blk, 'collision_data', 'xbsIndex_r4/Delay', ...
        'latency', num2str(history_latency), 'reg_retiming', 'off', 'Position', [530 240 565 260]);
      collision = 'collision_data/1';
      history = 'tap_delays/1';
      for age = history_latency:-1:1
        tag = num2str(age);
        y = 270+40*(history_latency-age);
        prior_phase = delay_signal(blk, ['prior_phase',tag], daddr, age, [545 y 575 y+16]);
        prior_enable = '';
        if ~isempty(delayed_enable)
          prior_enable = delay_signal(blk, ['prior_valid',tag], delayed_enable, age, [545 y+18 575 y+34]);
        end
        hit = phase_matches(blk, ['phase_match',tag], daddr, prior_phase, y);
        hit = qualify(blk, ['accepted_match',tag], hit, prior_enable, y);
        if age == history_latency
          forwarded = collision;
        else
          prior_data = delay_signal(blk, ['prior_data',tag], 'ddin/1', age, [680 y 715 y+16]);
          forwarded = prepend_history(blk, ['forward_data',tag], prior_data, history, ...
            history_width, word_width, y);
        end
        history = select_history(blk, ['history_mux',tag], hit, {history, forwarded}, [825 y 855 y+32]);
      end
      write_history = prepend_history(blk, 'bram_din', 'ddin/1', history, history_width, word_width, 340);
      add_line(blk, write_history, 'collision_data/1');
      add_line(blk, write_history, 'tap_delays/5', 'autorouting', 'on');
    end

    reuse_block(blk, 'mult_din', 'xbsIndex_r4/Concat', 'num_inputs', '2', 'Position', [575 438 605 507]);
    add_line(blk, 'ddin/1', 'mult_din/1');
    add_line(blk, history, 'mult_din/2', 'autorouting', 'on');
    mult_data = 'mult_din/1';
  end

  %multiplication of tap coefficients with data
  
  
  if (floating_point == 1)

      reuse_block(blk, 'bus_mult', 'casper_library_bus/bus_mult', ...
        'n_bits_a', num2str(n_bits_data), 'bin_pt_a', '0', 'type_a', '0', 'cmplx_a', 'off', ...
        'n_bits_b', num2str(n_bits_data), 'bin_pt_b', '0', 'type_b', '0', 'cmplx_b', 'off', ...
        'n_bits_out', num2str(n_bits_data), 'bin_pt_out', '0', 'type_out', '0', ...
        'floating_point', float_en, ...
        'float_type', float_type_sel, ...
        'exp_width', num2str(exp_width), ...
        'frac_width', num2str(frac_width), ...
        'input_vec_a', num2str(product_count), ...
        'input_vec_b', num2str(product_count), ...
        'quantization', '0', 'overflow', '0', ...
        'mult_latency', num2str(mult_latency), 'add_latency', '0', 'conv_latency', '0', ...
        'max_fanout', '1', 'fan_latency', '0', ...
        'multiplier_implementation', multiplier_implementation, 'misc', 'off', ...
        'Position', [685 457 740 528]);
    if (fixed_float_latency > 0)
        reuse_block(blk, 'mult_del_ffl', 'xbsIndex_r4/Delay', 'reg_retiming', 'on', ...
        'latency', num2str(fixed_float_latency), 'Position', [695 95 730 115]);
        add_line(blk, mult_data, 'mult_del_ffl/1');
        add_line(blk, 'mult_del_ffl/1', 'bus_mult/1');          
        
    else
        add_line(blk, mult_data, 'bus_mult/1');
    end

      

      % The library fixed_to_float block has a single saved converter.
      % Draw one signed coefficient conversion per physical product lane.
      reuse_block(blk, 'coeff_split', 'casper_library_flow_control/bus_expand', ...
        'mode', 'divisions of equal size', 'outputNum', num2str(product_count), ...
        'outputWidth', num2str(n_bits_coeff), 'outputBinaryPt', num2str(bin_pt_coeff), ...
        'outputArithmeticType', '1', 'Position', [490 540 530 560+20*product_count]);
      reuse_block(blk, 'coeff_float_bus', 'casper_library_flow_control/bus_create', ...
        'inputNum', num2str(product_count), 'Position', [630 540 665 560+20*product_count]);
      add_line(blk, 'dcoeffs/1', 'coeff_split/1');
      for lane = 1:product_count
        port = num2str(lane);
        conv = ['coeff_float_',port];
        y = 520+20*lane;
        reuse_block(blk, conv, 'xbsIndex_r4/Convert', ...
          'gui_display_data_type', 'Floating-point', 'arith_type', 'Floating-point', ...
          'float_type', float_precision, ...
          'exp_bits', num2str(exp_width), 'fraction_bits', num2str(frac_width), ...
          'latency', num2str(fixed_float_latency), 'Position', [560 y 600 y+16]);
        add_line(blk, ['coeff_split/',port], [conv,'/1']);
        add_line(blk, [conv,'/1'], ['coeff_float_bus/',port]);
      end
      add_line(blk, 'coeff_float_bus/1', 'bus_mult/2');

      if n_taps > 1
        reuse_block(blk, 'tap_split', 'casper_library_flow_control/bus_expand', ...
          'mode', 'divisions of equal size', ...
          'outputNum', num2str(n_taps), ...
          'outputWidth', num2str(component_count*n_bits_data), ...
          'outputBinaryPt', '0', 'outputArithmeticType', '0', ...
          'Position', [800 455 850 455+(n_taps*20)]);
        add_line(blk, 'bus_mult/1', 'tap_split/1');

        reuse_block(blk, 'bus_adder_tree', 'casper_library_bus/bus_adder_tree', ...
          'n_busses', num2str(n_taps), ...
          'n_bits', mat2str(repmat(n_bits_data, 1, component_count)), ...
          'bin_pts', num2str(0), 'dtypes', '0', ...
          'floating_point', float_en, ...
          'float_type', float_type_sel, ...
          'exp_width', num2str(exp_width), ...
          'frac_width', num2str(frac_width), ...
          'num_float_vec', num2str(component_count), ...
          'add_latency', num2str(add_latency), 'misc', 'off', ...
          'first_stage_hdl', 'on', 'adder_imp', 'Behavioral', ...
          'Position', [914 455 964 455+(n_taps*20)]);
        for n = 0:n_taps-1,
          add_line(blk, ['tap_split/', num2str(n+1)], ['bus_adder_tree/', num2str(n+1)]);
        end
      end
      
      
  else
      product_width = n_bits_data + n_bits_coeff;
      product_bin_pt = n_bits_data - 1 + bin_pt_coeff;
      reuse_block(blk, 'bus_mult', 'casper_library_bus/bus_mult', ...
        'n_bits_a', mat2str(repmat(n_bits_data, 1, product_count)), ...
        'bin_pt_a', num2str(n_bits_data-1), 'type_a', '1', 'cmplx_a', 'off', ...
        'n_bits_b', mat2str(repmat(n_bits_coeff, 1, product_count)), ...
        'bin_pt_b', num2str(bin_pt_coeff), 'type_b', '1', 'cmplx_b', 'off', ...
        'n_bits_out', num2str(product_width), 'bin_pt_out', num2str(product_bin_pt), 'type_out', '1', ...
        'floating_point', float_en, ...
        'float_type', float_type_sel, ...
        'exp_width', num2str(exp_width), ...
        'frac_width', num2str(frac_width), ...    
        'quantization', '0', 'overflow', '0', ...
        'mult_latency', num2str(mult_latency), 'add_latency', '0', 'conv_latency', '0', ...
        'max_fanout', '1', 'fan_latency', '0', ...
        'multiplier_implementation', multiplier_implementation, 'misc', 'off', ...
        'Position', [685 457 740 528]);
      add_line(blk, mult_data, 'bus_mult/1');
      add_line(blk, 'dcoeffs/1', 'bus_mult/2');

      if n_taps > 1
        reuse_block(blk, 'tap_split', 'casper_library_flow_control/bus_expand', ...
          'mode', 'divisions of equal size', ...
          'outputNum', num2str(n_taps), ...
          'outputWidth', num2str(component_count*product_width), ...
          'outputBinaryPt', '0', 'outputArithmeticType', '0', ...
          'Position', [800 455 850 455+(n_taps*20)]);
        add_line(blk, 'bus_mult/1', 'tap_split/1');

        reuse_block(blk, 'bus_adder_tree', 'casper_library_bus/bus_adder_tree', ...
          'n_busses', num2str(n_taps), ...
          'n_bits', mat2str(repmat(product_width, 1, component_count)), ...
          'bin_pts', num2str(product_bin_pt), 'dtypes', '1', ...
          'floating_point', float_en, ...
          'float_type', float_type_sel, ...
          'exp_width', num2str(exp_width), ...
          'frac_width', num2str(frac_width), ...
          'add_latency', num2str(add_latency), 'misc', 'off', ...
          'first_stage_hdl', 'on', 'adder_imp', 'Behavioral', ...
          'Position', [914 455 964 455+(n_taps*20)]);
        for n = 0:n_taps-1,
          add_line(blk, ['tap_split/', num2str(n+1)], ['bus_adder_tree/', num2str(n+1)]);
        end
      end
  end

  
  reuse_block(blk, 'dout', 'built-in/Outport', 'Port', '2', 'Position', [1065 453 1095 467]);
  if n_taps == 1
    add_line(blk, 'bus_mult/1', 'dout/1');
  else
    add_line(blk, 'bus_adder_tree/1', 'dout/1');
  end
  
  if strcmp(async, 'on'),
    reuse_block(blk, 'dvalid', 'built-in/Outport', 'Port', '3', 'Position', [1065 98 1095 112]);
    add_line(blk, 'den2/1', 'dvalid/1');
  end

  clean_blocks(blk);
  set_param(blk, 'AttributesFormatString', '');
  save_state(blk, state_args{:});  % Save and back-populate mask parameter values
  clog('exiting pfb_fir_taps_init','trace');

end % pfb_fir_taps_init


function history = phase_registers(blk, data, enable, phase_count, phase_bits, history_width, word_width)
  registers = cell(1, phase_count);
  for phase = 0:phase_count-1
    tag = num2str(phase);
    y = 210+42*phase;
    name = ['phase_history',tag];
    write_enable = enable;
    if phase_count > 1
      addr = ['phase_addr',tag];
      reuse_block(blk, addr, 'xbsIndex_r4/Constant', ...
        'const', tag, 'gui_display_data_type', 'Fixed-point', ...
        'arith_type', 'Unsigned', 'n_bits', num2str(phase_bits), 'bin_pt', '0', ...
        'explicit_period', 'on', 'period', '1', 'Position', [215 y 245 y+16]);
      hit = phase_matches(blk, ['phase_select',tag], 'counter/1', [addr,'/1'], y);
      write_enable = qualify(blk, ['phase_write',tag], hit, enable, y);
    end
    reg_enable = 'off';
    if ~isempty(write_enable)
      reg_enable = 'on';
    end
    reuse_block(blk, name, 'xbsIndex_r4/Register', 'en', reg_enable, 'rst', 'off', ...
      'Position', [400 y 430 y+26]);
    registers{phase+1} = [name,'/1'];
    updated = prepend_history(blk, ['phase_data',tag], data, registers{phase+1}, ...
      history_width, word_width, y);
    add_line(blk, updated, [name,'/1']);
    if ~isempty(write_enable)
      add_line(blk, write_enable, [name,'/2']);
    end
  end
  if phase_count == 1
    history = registers{1};
  else
    history = select_history(blk, 'phase_history', 'counter/1', registers, [460 210 490 250]);
  end
end

function out = prepend_history(blk, name, sample, history, history_width, word_width, y)
  % A two-tap filter saves just the newest word. Longer filters drop the oldest.
  out = sample;
  if history_width > word_width
    youngest = [name,'_youngest'];
    reuse_block(blk, youngest, 'xbsIndex_r4/Slice', ...
      'nbits', num2str(history_width-word_width), 'mode', 'Upper Bit Location + Width', ...
      'bit1', '0', 'base1', 'MSB of Input', 'Position', [720 y+18 750 y+34]);
    reuse_block(blk, name, 'xbsIndex_r4/Concat', 'num_inputs', '2', ...
      'Position', [770 y 800 y+34]);
    add_line(blk, history, [youngest,'/1']);
    add_line(blk, sample, [name,'/1']);
    add_line(blk, [youngest,'/1'], [name,'/2']);
    out = [name,'/1'];
  end
end

function out = delay_signal(blk, name, source, latency, position)
  reuse_block(blk, name, 'xbsIndex_r4/Delay', ...
    'latency', num2str(latency), 'reg_retiming', 'off', 'Position', position);
  add_line(blk, source, [name,'/1']);
  out = [name,'/1'];
end

function out = phase_matches(blk, name, phase, other, y)
  reuse_block(blk, name, 'xbsIndex_r4/Relational', 'mode', 'a=b', 'latency', '0', ...
    'Position', [590 y 620 y+34]);
  add_line(blk, phase, [name,'/1']);
  add_line(blk, other, [name,'/2']);
  out = [name,'/1'];
end

function out = qualify(blk, name, signal, enable, y, x)
  if nargin < 6, x = 635; end
  out = signal;
  if ~isempty(enable)
    reuse_block(blk, name, 'xbsIndex_r4/Logical', ...
      'logical_function', 'AND', 'inputs', '2', 'latency', '0', 'Position', [x y x+30 y+34]);
    add_line(blk, signal, [name,'/1']);
    add_line(blk, enable, [name,'/2']);
    out = [name,'/1'];
  end
end

function out = select_history(blk, name, selector, inputs, position)
  reuse_block(blk, name, 'xbsIndex_r4/Mux', 'inputs', num2str(length(inputs)), ...
    'latency', '0', 'Position', position);
  add_line(blk, selector, [name,'/1']);
  for k = 1:length(inputs)
    add_line(blk, inputs{k}, [name,'/',num2str(k+1)]);
  end
  out = [name,'/1'];
end
