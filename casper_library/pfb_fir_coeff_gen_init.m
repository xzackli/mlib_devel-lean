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

function pfb_fir_coeff_gen_init(blk, varargin)
  log_group = 'pfb_fir_coeff_gen_init_debug';
  clog('entering pfb_fir_coeff_gen_init', {'trace', log_group});

  defaults = { ...
    'n_inputs', 2, ...
    'pfb_size', 5, ...
    'n_taps', 4, ...
    'n_bits_coeff', 18, ...
    'WindowType', 'hamming', ...
    'fwidth', 1, ...
    'async', 'off', ...
    'bram_latency', 2, ...
    'fan_latency', 2, ...
    'add_latency', 1, ...
    'max_fanout', 1, ...
    'bram_optimization', 'Area', ...
  };
  
  check_mask_type(blk, 'pfb_fir_coeff_gen');

  yinc = 40;

%  if same_state(blk, 'defaults', defaults, varargin{:}), return, end
  munge_block(blk, varargin{:});

  n_inputs                    = double(get_var('n_inputs', 'defaults', defaults, varargin{:}));
  pfb_size                    = double(get_var('pfb_size', 'defaults', defaults, varargin{:}));
  n_taps                      = double(get_var('n_taps', 'defaults', defaults, varargin{:}));
  n_bits_coeff                = double(get_var('n_bits_coeff', 'defaults', defaults, varargin{:}));
  WindowType                  = get_var('WindowType', 'defaults', defaults, varargin{:});
  fwidth                      = double(get_var('fwidth', 'defaults', defaults, varargin{:}));
  async                       = get_var('async', 'defaults', defaults, varargin{:});
  bram_latency                = double(get_var('bram_latency', 'defaults', defaults, varargin{:}));
  fan_latency                 = double(get_var('fan_latency', 'defaults', defaults, varargin{:}));
  add_latency                 = double(get_var('add_latency', 'defaults', defaults, varargin{:}));
  max_fanout                  = double(get_var('max_fanout', 'defaults', defaults, varargin{:}));
  bram_optimization           = get_var('bram_optimization', 'defaults', defaults, varargin{:});

  delete_lines(blk);

  %default empty block for storage in library
  if n_taps == 0,
    clean_blocks(blk);
    set_param(blk, 'AttributesFormatString', '');
    save_state(blk, 'defaults', defaults, varargin{:});  % Save and back-populate mask parameter values
    clog('exiting pfb_fir_coeff_gen_init', {'trace', log_group});
    return;
  end

  %check parameters
  if n_taps < 4,
    clog('need at least 4 taps', {'error', log_group});
    error('need at least 4 taps');
    return;
  end
  
  if mod(n_taps, 2) ~= 0,
    clog('Number of taps must be an even number', {'error', log_group});
    error('Number of taps must be an even number');
    return;
  end
    
  %get hardware platform from XSG block
  try
    xsg_blk = find_system(bdroot, 'SearchDepth', 1,'FollowLinks','on','LookUnderMasks','all','Tag','xps:xsg');
    hw_sys = xps_get_hw_plat(get_param(xsg_blk{1},'hw_sys'));
  catch,
    clog('Could not find hardware platform - is there an XSG block in this model? Defaulting platform to ROACH.', {log_group});
    warning('pfb_fir_coeff_gen_init: Could not find hardware platform - is there an XSG block in this model? Defaulting platform to ROACH.');
    hw_sys = 'ROACH';
  end %try/catch

  %parameters to decide optimisation parameters
  switch hw_sys
    case 'ROACH'
      port_width = 36; %upper limit
    case 'ROACH2'
      port_width = 36; %upper limit
  end %switch

  yoff = 226;

  %%%%%%%%%%%%%%%%%
  % sync pipeline %
  %%%%%%%%%%%%%%%%%

  reuse_block(blk, 'sync', 'built-in/Inport', 'Port', '1', 'Position', [15 23 45 37]);
  reuse_block(blk, 'sync_delay', 'xbsIndex_r4/Delay', 'reg_retiming', 'on', ...	  
    'latency', num2str(fan_latency+bram_latency), 'Position', [255 22 670 38]);
  add_line(blk,'sync/1', 'sync_delay/1');
  reuse_block(blk, 'sync_out', 'built-in/Outport', 'Port', '1', 'Position', [755 23 785 37]);
  add_line(blk,'sync_delay/1', 'sync_out/1');
 
  %%%%%%%%%%%%%%%%
  % din pipeline %
  %%%%%%%%%%%%%%%%

  reuse_block(blk, 'din', 'built-in/Inport', 'Port', '2', 'Position', [15 68 45 82]);
  reuse_block(blk, 'din_delay', 'xbsIndex_r4/Delay', 'reg_retiming', 'on',...
    'latency', num2str(fan_latency+bram_latency), 'Position', [255 67 670 83]);
  add_line(blk, 'din/1', 'din_delay/1');
  reuse_block(blk, 'dout', 'built-in/Outport', 'Port', '2', 'Position', [755 68 785 82]);
  add_line(blk,'din_delay/1', 'dout/1');

  %%%%%%%%%%%%%%%%%%%%%%%%%%
  % coefficient generation %
  %%%%%%%%%%%%%%%%%%%%%%%%%%

  % address generation
  phase_bits = pfb_size - n_inputs;
  forward_address = 'counter/1';
  if phase_bits == 0,
    reuse_block(blk, 'phase_zero', 'xbsIndex_r4/Constant', ...
      'gui_display_data_type', 'Fixed-point', ...
      'const', '0', 'arith_type', 'Unsigned', 'n_bits', '1', 'bin_pt', '0', ...
      'explicit_period', 'on', 'period', '1', ...
      'Position', [95 228 145 248]);
    forward_address = 'phase_zero/1';
  else
    reuse_block(blk, 'counter', 'xbsIndex_r4/Counter', ...
      'cnt_type', 'Free Running', 'operation', 'Up', 'start_count', '0', 'cnt_by_val', '1', ...
      'n_bits', num2str(phase_bits), 'arith_type', 'Unsigned', 'bin_pt', '0', ...
      'rst', 'on', 'en', async, ...
      'Position', [95 211 145 264]);
    add_line(blk, 'sync/1', 'counter/1');
  end

  % ROM generation
  lanes = 2^n_inputs;
  fwidth_text = sprintf('%.17g', fwidth);
  all_coeffs = pfb_coeff_gen_calc(pfb_size, n_taps, WindowType, n_inputs, 0, fwidth, -1, false);
  % Match the rounding and saturation used by doubles2unsigned for Q1 coefficients.
  scale = 2^(n_bits_coeff-1);
  quantized = min(max(round(all_coeffs*scale), -scale), scale-1);
  folded = isequal(quantized, fliplr(quantized));
  reverse_address = forward_address;
  stored_taps = n_taps;
  if folded
    stored_taps = n_taps/2;
    if phase_bits > 0
      reuse_block(blk, 'inverter', 'xbsIndex_r4/Inverter', ...
        'latency', '0', 'Position', [175 318 210 342]);
      add_line(blk, forward_address, 'inverter/1');
      reverse_address = 'inverter/1';
    end
  end
  outputs_required = lanes*stored_taps;

  % constants
  reuse_block(blk, 'rom_din', 'xbsIndex_r4/Constant', ...
        'const', '0', 'gui_display_data_type', 'Fixed-point', 'arith_type', 'Unsigned', ...
        'n_bits', num2str(outputs_required*n_bits_coeff), 'bin_pt', '0', ...
        'explicit_period', 'on', 'period', '1', ...
        'Position', [255 262 275 278]);
  reuse_block(blk, 'rom_we', 'xbsIndex_r4/Constant', ...
        'const', '0', 'gui_display_data_type', 'Boolean', 'arith_type', 'Boolean', ...
        'explicit_period', 'on', 'period', '1', ...
        'Position', [255 292 275 308]);

  % rom
  init_vector = '';
  for tap_index = 1:stored_taps,
    for input_index = 0:lanes-1,
      vec = ['pfb_coeff_gen_calc(', num2str(pfb_size), ', ', num2str(n_taps), ', ''', WindowType, ''', ', num2str(n_inputs), ', ', num2str(input_index), ', ', fwidth_text, ', ', num2str(tap_index), ', false)'''];
      if(tap_index == 1 && input_index == 0), init_vector = vec; 
      else, init_vector = [init_vector, ', ', vec];
      end
    end %for input_index
  end %for tap_index

  init_vector = ['[', init_vector, ']'];
  existing_rom = getSimulinkBlockHandle([blk,'/rom']);
  if existing_rom ~= -1 && strcmp(WindowType, 'userwindow')
    % Its expression can stay identical while a replacement function changes
    % a packed word. Force the RAM callback even with identical mask values.
    delete_block(existing_rom);
  elseif existing_rom ~= -1 && strcmp(get_param(existing_rom, 'MaskType'), 'bus_dual_port_ram') && ...
      ~strcmp(get_param(existing_rom, 'init_vector'), init_vector)
    % The RAM cache hashes evaluated doubles and can miss a rounding-boundary
    % change when a new expression differs beyond its serialization precision.
    state = get_param(existing_rom, 'UserData');
    if isstruct(state) && isfield(state, 'state')
      state.state = [];
      set_param(existing_rom, 'UserData', state);
    end
  end

  reuse_block(blk, 'rom', 'casper_library_bus/bus_dual_port_ram', ...
          'n_bits', mat2str(repmat(n_bits_coeff, 1, outputs_required)), ...
          'bin_pts', mat2str(repmat(n_bits_coeff-1, 1, outputs_required)), ...
          'init_vector', init_vector, ...
          'max_fanout', num2str(max_fanout), ...
          'mem_type', 'Block RAM', 'bram_optimization', bram_optimization, ...
          'async_a', 'off', 'async_b', 'off', 'misc', 'off', ...
          'bram_latency', num2str(bram_latency), ...
          'fan_latency', num2str(fan_latency), ...
          'addra_register', 'on', 'addra_implementation', 'core', ...
          'dina_register', 'off', 'dina_implementation', 'behavioral', ...
          'wea_register', 'off', 'wea_implementation', 'behavioral', ...
          'addrb_register', 'on', 'addrb_implementation', 'core', ...
          'dinb_register', 'off', 'dinb_implementation', 'behavioral', ...
          'web_register', 'off', 'web_implementation', 'behavioral', ...
          'Position', [330 226 385 404]);
  add_line(blk, forward_address, 'rom/1');
  add_line(blk, 'rom_din/1', 'rom/2');
  add_line(blk, 'rom_din/1', 'rom/5');
  add_line(blk, 'rom_we/1', 'rom/3');
  add_line(blk, 'rom_we/1', 'rom/6');

  reuse_block(blk, 'coeffs', 'built-in/Outport', 'Port', '3', ...
    'Position', [755 323 785 337]);
  if folded
    % Mirror both address and lane order to recover the second half.
    add_line(blk, reverse_address, 'rom/4');
    reuse_block(blk, 'munge', 'casper_library_flow_control/munge', ...
      'divisions', num2str(outputs_required), ...
      'div_size', mat2str(repmat(n_bits_coeff, 1, outputs_required)), ...
      'order', mat2str(outputs_required-1:-1:0), ...
      'arith_type_out', 'Unsigned', 'bin_pt_out', '0', ...
      'Position', [435 377 475 403]);
    add_line(blk, 'rom/2', 'munge/1');

    reuse_block(blk, 'concat', 'xbsIndex_r4/Concat', ...
      'num_inputs', '2', 'Position', [645 210 670 450]);
    add_line(blk, 'rom/1', 'concat/1');
    add_line(blk, 'munge/1', 'concat/2');
    add_line(blk, 'concat/1', 'coeffs/1');
  else
    % The full table on port A has the same tap/lane order and read latency.
    add_line(blk, forward_address, 'rom/4');
    reuse_block(blk, 'unused_rom_b', 'built-in/Terminator', 'Position', [435 377 455 397]);
    add_line(blk, 'rom/2', 'unused_rom_b/1');
    add_line(blk, 'rom/1', 'coeffs/1');
  end

  % asynchronous pipeline
  if strcmp(async, 'on'),
    yoff = 226;

    reuse_block(blk, 'en', 'built-in/Inport', 'Port', '3', ...
      'Position', [15 243 45 257]);
    if phase_bits > 0, add_line(blk, 'en/1', 'counter/2');
    end
 
    reuse_block(blk, 'den0', 'xbsIndex_r4/Delay', 'reg_retiming', 'on', ...
      'latency', num2str(fan_latency+bram_latency), ...
      'Position', [255 546 670 564]);
    add_line(blk, 'en/1', 'den0/1');
    
    reuse_block(blk, 'dvalid', 'built-in/Outport', 'Port', '4', ...
      'Position', [755 548 785 562]);
    add_line(blk, 'den0/1', 'dvalid/1');
  end %if async

  clean_blocks(blk);
  set_param(blk, 'AttributesFormatString', '');
  save_state(blk, 'defaults', defaults, varargin{:});  % Save and back-populate mask parameter values
  clog('exiting pfb_fir_coeff_gen_init', {'trace', log_group});

end %pfb_fir_coeff_gen_init
