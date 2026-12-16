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
  };
  
  check_mask_type(blk, 'pfb_fir_taps');

  state_args = {'defaults', defaults, 'draw_version', 5, 'drawing_version', 3, varargin{:}};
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
  exp_width                   = get_var('exp_width', 'defaults', defaults, varargin{:});
  frac_width                  = get_var('frac_width', 'defaults', defaults, varargin{:});  
  fixed_float_latency      = get_var('fixed_float_latency', 'defaults', defaults, varargin{:});  
  async                       = get_var('async', 'defaults', defaults, varargin{:});
  mult_latency                = get_var('mult_latency', 'defaults', defaults, varargin{:});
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

  floating_point = strcmp(floating_point, 'on') || ...
    ((isnumeric(floating_point) || islogical(floating_point)) && isscalar(floating_point) && floating_point == 1);

  if floating_point
      float_en = 'on';
      
      if strcmp(float_type, 'custom') || isequal(float_type, 2)
          float_type_sel = 'custom';
          coeff_float_type = 'Custom';
      else
          float_type_sel = 'single';
          coeff_float_type = 'Single';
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
  

  % A child mask can fail before the outputs are reconnected.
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
    'latency', num2str(fan_latency+bram_latency), 'Position', [415 40 450 60]);
  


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
    'latency', num2str(fan_latency+bram_latency), 'Position', [415 445 450 465]);
  
  % coeffs

  reuse_block(blk, 'coeffs', 'built-in/Inport', 'Port', '3', 'Position', [70 503 100 517]);

  reuse_block(blk, 'dcoeffs', 'xbsIndex_r4/Delay', 'reg_retiming', 'on', ...
    'latency', num2str(bram_latency+fan_latency), 'Position', [415 500 450 520]);
  add_line(blk, 'coeffs/1', 'dcoeffs/1');
  
  % en

  if strcmp(async, 'on'),
    reuse_block(blk, 'en', 'built-in/Inport', 'Port', '4', 'Position', [70 98 100 112]);

    reuse_block(blk, 'den0', 'xbsIndex_r4/Delay', 'reg_retiming', 'on', ...
      'latency', num2str(fan_latency+bram_latency), 'Position', [415 95 450 115]);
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

  if strcmp(async, 'on'), delay_type = 'casper_library_delays/sync_delay_en';
  else delay_type = 'casper_library_delays/sync_delay';
  end

  reuse_block(blk, 'sync_delay', delay_type , ...
          'DelayLen', num2str((2^(pfb_size-n_inputs))*(n_taps-1)), ...
          'Position', [240 13 290 82]);
  add_line(blk, 'sync/1', 'sync_delay/1');
  add_line(blk, 'sync_delay/1', 'dsync0/1');
  
  if strcmp(async, 'on'), add_line(blk, 'en/1', 'sync_delay/2');
  end

  % tap data delays

  components_per_tap = mult_factor*n_outputs;
  mult_data = 'ddin/1';
  if phase_bits == 0,
    % The next accepted sample can arrive before a RAM feedback write.
    % Advance the history on input acceptance, then align the full tap bus
    % with the coefficients and valid signal on the free-running pipeline.
    tap_data = accepted_taps(blk, n_taps, async);
    add_line(blk, tap_data, 'ddin/1');
  else
    add_line(blk, 'din/1', 'ddin/1');
    reuse_block(blk, 'youngest', 'xbsIndex_r4/Slice', ...
            'nbits', num2str(n_bits_data*components_per_tap*(n_taps-2)), ...
            'mode', 'Upper Bit Location + Width', 'bit1', '0', 'base1', 'MSB of Input', ...
            'Position', [160 341 190 359]);

    reuse_block(blk, 'bram_din', 'xbsIndex_r4/Concat', 'num_inputs', '2', 'Position', [250 298 280 367]);
    add_line(blk, 'ddin/1', 'bram_din/1', 'autorouting', 'on');
    add_line(blk, 'youngest/1', 'bram_din/2');

    reuse_block(blk, 'mult_din', 'xbsIndex_r4/Concat', 'num_inputs', '2', 'Position', [575 438 605 507]);
    add_line(blk, 'ddin/1', 'mult_din/1');

    % address generation

    reuse_block(blk, 'counter', 'xbsIndex_r4/Counter', ...
      'cnt_type', 'Free Running', ...
      'n_bits', num2str(phase_bits), 'bin_pt', '0', ...
      'rst', 'on', 'en', async, 'Position', [155 133 200 182]);
    add_line(blk, 'sync/1', 'counter/1');
    if strcmp(async, 'on'), add_line(blk, 'en/1', 'counter/2'); end

    reuse_block(blk, 'daddr', 'xbsIndex_r4/Delay', 'reg_retiming', 'on', ...
      'latency', num2str(fan_latency+bram_latency), 'Position', [415 150 450 170]);
    add_line(blk, 'counter/1', 'daddr/1');

    reuse_block(blk, 'never', 'xbsIndex_r4/Constant', ...
      'const', '0', 'gui_display_data_type', 'Boolean', 'arith_type', 'Boolean', ...
      'explicit_period', 'on', 'period', '1', ...
      'Position', [255 266 275 284]);

    reuse_block(blk, 'tap_delays', 'casper_library_bus/bus_dual_port_ram', ...
            'n_bits', mat2str(repmat(n_bits_data, 1, mult_factor*n_outputs*(n_taps-1))), ...
            'bin_pts', mat2str(zeros(1, mult_factor*n_outputs*(n_taps-1))), ...
            'init_vector', ['repmat(zeros(', mat2str(2^(pfb_size-n_inputs)), ', 1), 1, ', num2str(mult_factor*n_outputs*(n_taps-1)), ')'], ...
            'max_fanout', '1', 'mem_type', 'Block RAM', 'bram_optimization', bram_optimization, ...
            'misc', 'off', ...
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
    add_line(blk, 'counter/1', 'tap_delays/1');
    add_line(blk, 'bram_din/1', 'tap_delays/2');
    add_line(blk, 'never/1', 'tap_delays/3');
    add_line(blk, 'daddr/1', 'tap_delays/4', 'autorouting', 'on');
    add_line(blk, 'bram_din/1', 'tap_delays/5', 'autorouting', 'on');
    if strcmp(async, 'on'),
      add_line(blk, 'den0/1', 'tap_delays/6', 'autorouting', 'on');
    else,
      reuse_block(blk, 'always', 'xbsIndex_r4/Constant', ...
        'const', '1', 'gui_display_data_type', 'Boolean', 'arith_type', 'Boolean', ...
        'explicit_period', 'on', 'period', '1', ...
        'Position', [325 356 345 374]);

      add_line(blk, 'always/1', 'tap_delays/6');
    end
    reuse_block(blk, 'arnold', 'built-in/Terminator', 'Position', [580 325 600 345]);
    add_line(blk, 'tap_delays/2', 'arnold/1');

    add_line(blk, 'tap_delays/1', 'mult_din/2', 'autorouting', 'on');
    add_line(blk, 'tap_delays/1', 'youngest/1', 'autorouting', 'on');
    mult_data = 'mult_din/1';
  end

  %multiplication of tap coefficients with data
  
  
  if (floating_point == 1)

      % Each complex input has two packed physical components.
      n_components = components_per_tap*n_taps;
      reuse_block(blk, 'bus_mult', 'casper_library_bus/bus_mult', ...
        'n_bits_a', num2str(n_bits_data), 'bin_pt_a', '0', 'type_a', '0', 'cmplx_a', 'off', ...
        'n_bits_b', num2str(n_bits_data), 'bin_pt_b', '0', 'type_b', '0', 'cmplx_b', 'off', ...
        'n_bits_out', num2str(n_bits_data), 'bin_pt_out', '0', 'type_out', '0', ...
        'floating_point', float_en, ...
        'float_type', float_type_sel, ...
        'exp_width', num2str(exp_width), ...
        'frac_width', num2str(frac_width), ...
        'input_vec_a', num2str(n_components), ...
        'input_vec_b', num2str(n_components), ...
        'quantization', '0', 'overflow', '0', ...
        'mult_latency', 'mult_latency', 'add_latency', '0', 'conv_latency', '0', ...
        'max_fanout', '1', 'fan_latency', '0', ...
        'multiplier_implementation', 'behavioral HDL', 'misc', 'off', ...
        'Position', [685 457 740 528]);
    if (fixed_float_latency > 0)
        reuse_block(blk, 'mult_del_ffl', 'xbsIndex_r4/Delay', 'reg_retiming', 'on', ...
        'latency', num2str(fixed_float_latency), 'Position', [695 95 730 115]);
        add_line(blk, mult_data, 'mult_del_ffl/1');
        add_line(blk, 'mult_del_ffl/1', 'bus_mult/1');          
        
    else
        add_line(blk, mult_data, 'bus_mult/1');
    end

      

      % Split and repack in the same component order used by the multiplier.
      reuse_block(blk, 'coeff_split', 'casper_library_flow_control/bus_expand', ...
        'mode', 'divisions of equal size', 'outputNum', num2str(n_components), ...
        'outputWidth', num2str(n_bits_coeff), 'outputBinaryPt', num2str(bin_pt_coeff), ...
        'outputArithmeticType', '1', ...
        'show_format', 'on', 'outputToWorkspace', 'off', 'outputToModelAsWell', 'on', ...
        'Position', [480 540 530 540+25*n_components]);
      reuse_block(blk, 'coeff_bus', 'casper_library_flow_control/bus_create', ...
        'inputNum', num2str(n_components), 'Position', [690 540 740 540+25*n_components]);
      add_line(blk, 'dcoeffs/1', 'coeff_split/1');

      for component = 1:n_components
          conv_name = sprintf('coeff_conv%d', component);
          port = num2str(component);
          y = 540 + 25*(component-1);
          reuse_block(blk, conv_name, 'xbsIndex_r4/Convert', ...
            'arith_type', 'Floating-point', 'float_type', coeff_float_type, ...
            'exp_bits', num2str(exp_width), 'fraction_bits', num2str(frac_width), ...
            'latency', num2str(fixed_float_latency), 'Position', [585 y 625 y+20]);
          add_line(blk, ['coeff_split/', port], [conv_name, '/1']);
          add_line(blk, [conv_name, '/1'], ['coeff_bus/', port]);
      end
      add_line(blk, 'coeff_bus/1', 'bus_mult/2');

      reuse_block(blk, 'tap_split', 'casper_library_flow_control/bus_expand', ...
        'mode', 'divisions of equal size', ...
        'outputNum', num2str(n_taps), ...
        'outputWidth', num2str(components_per_tap*n_bits_data), ...
        'outputBinaryPt', '0', 'outputArithmeticType', '0', ...
        'Position', [800 455 850 455+(n_taps*20)]);
      add_line(blk, 'bus_mult/1', 'tap_split/1');      
      
      reuse_block(blk, 'bus_adder_tree', 'casper_library_bus/bus_adder_tree', ...
        'n_busses', num2str(n_taps), ...
        'n_bits', mat2str(repmat(n_bits_data, 1, components_per_tap)), ...
        'bin_pts', num2str(0), 'dtypes', '0', ...
        'floating_point', float_en, ...
        'float_type', float_type_sel, ...
        'exp_width', num2str(exp_width), ...
        'frac_width', num2str(frac_width), ... 
        'num_float_vec', num2str(mult_factor*n_outputs), ...
        'add_latency', num2str(add_latency), 'misc', 'off', ...
        'first_stage_hdl', 'on', 'adder_imp', 'Behavioral', ...
        'Position', [914 455 964 455+(n_taps*20)]); 
      for n = 0:n_taps-1,
        add_line(blk, ['tap_split/', num2str(n+1)], ['bus_adder_tree/', num2str(n+1)]);
      end
      
      
  else
      reuse_block(blk, 'bus_mult', 'casper_library_bus/bus_mult', ...
        'n_bits_a', mat2str(repmat(n_bits_data, 1, mult_factor*n_outputs*n_taps)), ...
        'bin_pt_a', num2str(n_bits_data-1), 'type_a', '1', 'cmplx_a', 'off', ...
        'n_bits_b', mat2str(repmat(n_bits_coeff, 1, mult_factor*n_outputs*n_taps)), ...
        'bin_pt_b', num2str(bin_pt_coeff), 'type_b', '1', 'cmplx_b', 'off', ...
        'n_bits_out', num2str(n_bits_data+n_bits_coeff), 'bin_pt_out', num2str(n_bits_data-1+bin_pt_coeff), 'type_out', '1', ...
        'floating_point', float_en, ...
        'float_type', float_type_sel, ...
        'exp_width', num2str(exp_width), ...
        'frac_width', num2str(frac_width), ...    
        'quantization', '0', 'overflow', '0', ...
        'mult_latency', 'mult_latency', 'add_latency', '0', 'conv_latency', '0', ...
        'max_fanout', '1', 'fan_latency', '0', ...
        'multiplier_implementation', 'behavioral HDL', 'misc', 'off', ...
        'Position', [685 457 740 528]);
      add_line(blk, mult_data, 'bus_mult/1');
      add_line(blk, 'dcoeffs/1', 'bus_mult/2');

      reuse_block(blk, 'tap_split', 'casper_library_flow_control/bus_expand', ...
        'mode', 'divisions of equal size', ...
        'outputNum', num2str(n_taps), ...
        'outputWidth', num2str(mult_factor*n_outputs*(n_bits_data+n_bits_coeff)), ...
        'outputBinaryPt', '0', 'outputArithmeticType', '0', ...
        'Position', [800 455 850 455+(n_taps*20)]);
      add_line(blk, 'bus_mult/1', 'tap_split/1');

      reuse_block(blk, 'bus_adder_tree', 'casper_library_bus/bus_adder_tree', ...
        'n_busses', num2str(n_taps), ...
        'n_bits', mat2str(repmat(n_bits_data+n_bits_coeff, 1, mult_factor*n_outputs)), ...
        'bin_pts', num2str(n_bits_data-1+bin_pt_coeff), 'dtypes', '1', ...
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

  
  reuse_block(blk, 'dout', 'built-in/Outport', 'Port', '2', 'Position', [1065 453 1095 467]);
  add_line(blk, 'bus_adder_tree/1', 'dout/1');
  
  if strcmp(async, 'on'),
    reuse_block(blk, 'dvalid', 'built-in/Outport', 'Port', '3', 'Position', [1065 98 1095 112]);
    add_line(blk, 'den2/1', 'dvalid/1');
  end

  clean_blocks(blk);
  set_param(blk, 'AttributesFormatString', '');
  save_state(blk, state_args{:});  % Save and back-populate mask parameter values
  clog('exiting pfb_fir_taps_init','trace');

end % pfb_fir_taps_init

function tap_data = accepted_taps(blk, n_taps, async)
  tap_data = 'din/1';
  if n_taps == 1, return; end

  reuse_block(blk, 'tap_data', 'xbsIndex_r4/Concat', 'num_inputs', num2str(n_taps), ...
    'Position', [345 242 375 290]);
  add_line(blk, tap_data, 'tap_data/1');
  previous = tap_data;
  for tap = 1:n_taps-1,
    reg = ['tap_history_', num2str(tap)];
    y = 242 + (tap-1)*36;
    reuse_block(blk, reg, 'xbsIndex_r4/Register', 'en', async, 'rst', 'off', ...
      'Position', [225 y 255 y+22]);
    add_line(blk, previous, [reg, '/1']);
    if strcmp(async, 'on'), add_line(blk, 'en/1', [reg, '/2']); end
    previous = [reg, '/1'];
    add_line(blk, previous, ['tap_data/', num2str(tap+1)]);
  end
  tap_data = 'tap_data/1';
end
