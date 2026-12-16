
% Generate cos/sin
%
% cosin_init(blk, varargin)
%
% blk = The block to be configured.
% varargin = {'varname', 'value', ...} pairs
%
% Valid varnames for this block are:

%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%
%                                                                             %
%   Karoo Array Telesope                                                      %
%   http://www.kat.ac.za                                                      %
%   Copyright (C) 2013 Andrew Martens                                         %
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

%TODO logic for where conditions don't allow optimization 

function cosin_init(blk,varargin)

  %floating_point = true;
  debug = false;

  clog('entering cosin_init',{'trace', 'cosin_init_debug'});
  check_mask_type(blk, 'cosin');

  % Set default vararg values.
  % reg_retiming is not an actual parameter of this block, but it is included
  % in defaults so that same_state will return false for blocks drawn prior to
  % adding reg_retiming='on' to some of the underlying Delay blocks.
  defaults = { ...
    'drawing_version', 9, ...
    'output0',      'cos', ...     
    'output1',      '-sin', ...  
    'indep_theta', 'off', ...
    'phase',        0, ...
    'fraction',     3, ... 
    'store',        3, ...   
    'table_bits',   5, ...  
    'n_bits',       18, ...      
    'bin_pt',       17, ...    
    'bram_latency', 2, ...
    'add_latency',  1, ... 
    'mux_latency',  1, ... 
    'neg_latency',  1, ... 
    'conv_latency', 1, ...
    'floating_point', '0', ...
    'float_type', 'single', ...
    'exp_width', 8, ...
    'frac_width', 24, ...
    'pack',         'off', ...
    'bram',         'BRAM', ... %'BRAM' or 'distributed RAM'
    'misc',         'off', ...
    'reg_retiming', 'on', ...
    'init_version', 4, ...
    'vmc_parameter_version', 3, ...
  };
  state = {'defaults', defaults, varargin{:}};
  display_code = get_param(blk, 'MaskDisplay');
  legacy_display = is_legacy_mask_display(display_code);
  if same_state_exact(blk, state{:}) && ~legacy_display, return, end
  % The display migration also changes the block before its lines are removed.
  invalidate_state(blk);
  munge_block(blk, varargin{:});
  if legacy_display
    set_param(blk, 'MaskDisplay', cosin_mask_display());
  end

  output0       = get_var('output0', 'defaults', defaults, varargin{:});
  output1       = get_var('output1', 'defaults', defaults, varargin{:});
  indep_theta   = get_var('indep_theta', 'defaults', defaults, varargin{:});
  phase         = get_var('phase', 'defaults', defaults, varargin{:});
  fraction      = get_var('fraction', 'defaults', defaults, varargin{:});
  store         = get_var('store', 'defaults', defaults, varargin{:});
  table_bits    = get_var('table_bits', 'defaults', defaults, varargin{:});
  n_bits        = get_var('n_bits', 'defaults', defaults, varargin{:});
  bin_pt        = get_var('bin_pt', 'defaults', defaults, varargin{:});
  bram_latency  = get_var('bram_latency', 'defaults', defaults, varargin{:});
  add_latency   = get_var('add_latency', 'defaults', defaults, varargin{:});
  mux_latency   = get_var('mux_latency', 'defaults', defaults, varargin{:});
  neg_latency   = get_var('neg_latency', 'defaults', defaults, varargin{:});
  conv_latency  = get_var('conv_latency', 'defaults', defaults, varargin{:});
  pack          = get_var('pack', 'defaults', defaults, varargin{:});
  bram          = get_var('bram', 'defaults', defaults, varargin{:});         
  misc              = get_var('misc', 'defaults', defaults, varargin{:});   
  floating_point    = get_var('floating_point', 'defaults', defaults, varargin{:});
  float_type        = get_var('float_type', 'defaults', defaults, varargin{:});
  exp_width         = get_var('exp_width', 'defaults', defaults, varargin{:});
  frac_width        = get_var('frac_width', 'defaults', defaults, varargin{:});
 
  delete_lines(blk);
  
  % Old masks can pass literal selections instead of evaluated values.
  floating_point = any(strcmpi(floating_point, {'on', '1'})) || isequal(double(floating_point), 1);
  custom_float = floating_point && ...
    (any(strcmpi(float_type, {'custom', '2'})) || isequal(double(float_type), 2));
  if custom_float
    float_precision = 'Custom';
  else
    float_precision = 'Single';
    exp_width = 8;
    frac_width = 24;
  end
  has_second_output = ~strcmp(output1, 'none');
  independent = strcmp(indep_theta, 'on');

  %default case for storage in the library
  if table_bits == 0,
    clean_blocks(blk);
    set_param(blk, 'AttributesFormatString', '');
    save_state(blk, state{:});
    clog('exiting cosin_init',{'trace', 'cosin_init_debug'});
    return;
  end %if

  % Compute table geometry in double while preserving the saved mask arguments.
  table_bits = double(table_bits);
  fraction = double(fraction);
  store = double(store);
  phase = double(phase);

  %%%%%%%%%%%%%%%
  % input ports %
  %%%%%%%%%%%%%%%
  port_n=1;

  reuse_block(blk, 'theta', 'built-in/Inport', 'Port', int2str(port_n), 'Position', [10 88 40 102]);

  reuse_block(blk, 'assert', 'xbsIndex_r4/Assert', ...
          'assert_type', 'on', ...
          'type_source', 'Explicitly', ...
          'arith_type', 'Unsigned', ...
          'n_bits', num2str(table_bits), 'bin_pt', '0', ...
          'Position', [70 85 115 105]);
  add_line(blk, 'theta/1', 'assert/1');
  port_n =port_n +1;

  if independent
    reuse_block(blk, 'theta2', 'built-in/Inport', 'Port', int2str(port_n), 'Position', [10 188 40 202]);
    if has_second_output
      reuse_block(blk, 'assert2', 'xbsIndex_r4/Assert', ...
              'assert_type', 'on', ...
              'type_source', 'Explicitly', ...
              'arith_type', 'Unsigned', ...
              'n_bits', num2str(table_bits), 'bin_pt', '0', ...
              'Position', [70 185 115 205]);
      add_line(blk, 'theta2/1', 'assert2/1');
    else
      reuse_block(blk, 'unused_theta2', 'built-in/Terminator', 'Position', [70 185 90 205]);
      add_line(blk, 'theta2/1', 'unused_theta2/1');
    end
    port_n = port_n + 1;
  end

  if strcmp(misc, 'on'),
    reuse_block(blk, 'misci', 'built-in/Inport', 'Port', int2str(port_n), 'Position', [10 238 40 252]);
  else
    reuse_block(blk, 'misci', 'xbsIndex_r4/Constant', ...
            'const', '0', 'n_bits', '1', 'arith_type', 'Unsigned', ...
            'bin_pt', '0', 'explicit_period', 'on', 'period', '1', ...
            'Position', [10 238 40 252]);
  end


  %%%%%%%%%%%%%%%%%%%%%%%%%%%%%%
  % address manipulation logic %
  %%%%%%%%%%%%%%%%%%%%%%%%%%%%%%

  %make sure not storing more than outputting and not storing too few points
  if (store < fraction) || (fraction <= 2 && store > 2), 
    clog(['need 1/',num2str(fraction),' cycle but want to store 1/',num2str(store),', forcing 1/',num2str(fraction)],{'warning','cosin_init_debug'});
    warning(['need 1/',num2str(fraction),' cycle but want to store 1/',num2str(store),', forcing 1/',num2str(fraction)]);
    store = fraction; 
  end

  full_cycle_bits = table_bits + fraction;

  %need full_cycle_bits to be at least 3 so can cut 2 above and 1 low in add_convert
  if (full_cycle_bits < 3),
    if ~(store == fraction && strcmp(pack,'on')),
      clog('forcing all values storage for small number of points',{'trace', 'cosin_init_debug'});
      warning('forcing all value storage for small number of points');
    end
    store = fraction; pack = 'on';
  end
  
  if (fraction > 2),
    if ~(store == fraction && strcmp(pack,'on')),
      clog('forcing full storage for output cycle fraction less than a quarter',{'trace', 'cosin_init_debug'});
      warning('forcing full storage for output cycle fraction less than a quarter');
    end
    store = fraction; pack = 'on';
  end

  %force separate, complete storage if we have an initial phase offset
  if phase ~= 0, 
    if ~(store == fraction && strcmp(pack,'on')),
      clog('forcing full storage for non zero initial phase',{'trace', 'cosin_init_debug'});
      warning('forcing full storage for non zero initial phase');
    end
    store = fraction; pack = 'on';
  end %if phase

  packed = strcmp(pack, 'on');
  if packed
    lookup0 = output0;
    lookup1 = output1;
  elseif store == 2
    lookup0 = 'sin';
    lookup1 = 'sin';
  else
    lookup0 = 'cos';
    lookup1 = 'cos';
  end

  % Two components share one packed word only up to 32 bits each.
  wide_fixed = ~floating_point && double(n_bits) > 32;
  use_symmetry = ~packed || store > fraction;
  quarter_wave_endpoint_needed = (floating_point || wide_fixed) && store == 2 && use_symmetry;
  if wide_fixed && use_symmetry && (store == 1 || store == 2)
    % Store -1 exactly and saturate the quadrant negate at the positive rail.
    % Negating an already saturated +1 would miss the negative rail by one LSB.
    lookup0 = ['-', strrep(lookup0, '-', '')];
    lookup1 = ['-', strrep(lookup1, '-', '')];
  end

  lookup_bits = full_cycle_bits - store;
  % With the entire requested span stored per waveform, theta already is
  % the lookup address. This also covers one- and two-bit full cycles.
  address_cycle_bits = full_cycle_bits;
  if packed && store == fraction
    address_cycle_bits = table_bits;
  end
  reuse_block(blk, 'add_convert0', 'built-in/SubSystem', 'Position', [195 80 265 140]);
  add_convert_init([blk,'/add_convert0'], address_cycle_bits, table_bits, lookup_bits, lookup0, output0);
  add_line(blk, 'assert/1', 'add_convert0/1');

  misc_lane = 'add_convert0';
  address0 = 'add_convert0/2';
  address1 = '';
  if has_second_output
    reuse_block(blk, 'add_convert1', 'built-in/SubSystem', 'Position', [195 200 265 260]);
    add_convert_init([blk,'/add_convert1'], address_cycle_bits, table_bits, lookup_bits, lookup1, output1);
    if independent
      add_line(blk, 'assert2/1', 'add_convert1/1');
    else
      add_line(blk, 'assert/1', 'add_convert1/1');
    end
    misc_lane = 'add_convert1';
    address1 = 'add_convert1/2';

    reuse_block(blk, 'Constant4', 'xbsIndex_r4/Constant', ...
            'const', '0', 'arith_type', 'Unsigned', 'n_bits', '1', 'bin_pt', '0', ...
            'explicit_period', 'on', 'Position', [150 115 175 135]);
    reuse_block(blk, 'Terminator', 'built-in/Terminator', 'Position', [285 120 305 140]);
    add_line(blk, 'Constant4/1', 'add_convert0/2');
    add_line(blk, 'add_convert0/3', 'Terminator/1');
  end
  add_line(blk, 'misci/1', [misc_lane,'/2']);

  reuse_block(blk, 'Delay', 'xbsIndex_r4/Delay', ...
          'latency', 'double(bram_latency)', ...
          'reg_retiming', 'on', ...
          'Position', [450 336 480 354]);
  add_line(blk, [misc_lane,'/3'], 'Delay/1');

  if strcmp(bram, 'BRAM')
    distributed_mem = 'Block RAM';
  else
    distributed_mem = 'Distributed memory';
  end

  if packed && ~floating_point
    % Quantize and size the packed words in double, regardless of mask class.
    n_bits = double(n_bits);
    bin_pt = double(bin_pt);
    vec_len = 2^lookup_bits;
    vals0 = gen_vals(lookup0, phase, full_cycle_bits, vec_len);
    if has_second_output && ~independent && ~wide_fixed
      vals1 = gen_vals(lookup1, phase, full_cycle_bits, vec_len);
      words = doubles2unsigned([vals0(:), vals1(:)], n_bits, bin_pt, 2*n_bits);
      rom = unsigned_coeff_rom(blk, 'ROM', words, 2*n_bits, 'double(bram_latency)', ...
        distributed_mem, address0, [435 150 490 190]);
      reuse_block(blk, 'Terminator4', 'built-in/Terminator', 'Position', [285 220 305 240]);
      add_line(blk, address1, 'Terminator4/1');
      reuse_block(blk, 'c_to_ri', 'casper_library_misc/c_to_ri', ...
        'n_bits', 'double(n_bits)', 'bin_pt', 'double(bin_pt)', 'Position', [550 204 590 246]);
      add_line(blk, rom, 'c_to_ri/1');
      src0 = 'c_to_ri/1';
      src1 = 'c_to_ri/2';
    else
      src0 = draw_fixed_waveform_rom(blk, 'ROM0', vals0, n_bits, bin_pt, ...
        distributed_mem, address0, [435 150 490 190]);
      if has_second_output
        vals1 = gen_vals(lookup1, phase, full_cycle_bits, vec_len);
        src1 = draw_fixed_waveform_rom(blk, 'ROM1', vals1, n_bits, bin_pt, ...
          distributed_mem, address1, [435 240 490 280]);
      end
    end
  else
    % Set the display mode on reused constants in both directions. Floating
    % constants also need valid width fields independent of the fixed mask.
    if custom_float
      % The Constant mask counts the leading significand bit, as in Single (24).
      data_type = {'gui_display_data_type', 'Floating-point', ...
        'arith_type', 'Floating-point', 'preci_type', 'Custom', ...
        'exp_width', num2str(exp_width), 'frac_width', num2str(frac_width), ...
        'n_bits', num2str(double(exp_width) + double(frac_width)), 'bin_pt', '0', 'explicit_period', 'on'};
    elseif floating_point
      data_type = {'gui_display_data_type', 'Floating-point', ...
        'arith_type', 'Floating-point', 'preci_type', 'Single', ...
        'exp_width', '8', 'frac_width', '24', 'n_bits', '32', 'bin_pt', '0', 'explicit_period', 'on'};
    else
      data_type = {'gui_display_data_type', 'Fixed-point', ...
        'arith_type', 'Signed (2''s comp)', 'n_bits', 'double(n_bits)', 'bin_pt', 'double(bin_pt)', ...
        'explicit_period', 'off'};
    end

    init_vector = lookup_expression(lookup0, phase, full_cycle_bits, lookup_bits);
    if packed
      % Each floating waveform has its own memory and native data type.
      draw_waveform_ram(blk, 'lookup0', init_vector, lookup_bits, distributed_mem, ...
        data_type, address0, '', [435 145 490 205]);
      src0 = 'lookup0/1';
      if has_second_output
        init_vector = lookup_expression(lookup1, phase, full_cycle_bits, lookup_bits);
        draw_waveform_ram(blk, 'lookup1', init_vector, lookup_bits, distributed_mem, ...
          data_type, address1, '', [435 230 490 290]);
        src1 = 'lookup1/1';
      end
    elseif wide_fixed && double(n_bits) > 53
      vals = gen_vals(lookup0, phase, full_cycle_bits, 2^lookup_bits);
      [src0, src1] = draw_split_waveform_ram(blk, vals, double(n_bits), double(bin_pt), ...
        lookup_bits, distributed_mem, address0, address1);
    else
      if wide_fixed
        init_vector = component_init_vector(gen_vals(lookup0, phase, full_cycle_bits, 2^lookup_bits), ...
          double(n_bits), double(bin_pt));
      end
      draw_waveform_ram(blk, 'lookup', init_vector, lookup_bits, distributed_mem, ...
        data_type, address0, address1, [435 137 490 298]);
      src0 = 'lookup/1';
      src1 = 'lookup/2';
    end
  end

  if quarter_wave_endpoint_needed
    % The endpoint has the stored sample format and runs at the data rate.
    if floating_point
      endpoint_format = data_type;
      encode_endpoint = @num2str;
    else
      endpoint_format = {'gui_display_data_type', 'Fixed-point', ...
        'arith_type', 'Signed (2''s comp)', 'n_bits', 'double(n_bits)', 'bin_pt', 'double(bin_pt)', ...
        'explicit_period', 'on'};
      encode_endpoint = @(value) component_init_vector(value, double(n_bits), double(bin_pt));
    end
    src0 = quarter_wave_endpoint(blk, 0, src0, lookup0, lookup_bits, endpoint_format, encode_endpoint);
    if has_second_output
      src1 = quarter_wave_endpoint(blk, 1, src1, lookup1, lookup_bits, endpoint_format, encode_endpoint);
    end
  end

  %%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%
  % delays for negate outputs from address manipulation block % 
  %%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%

  if has_second_output
    reuse_block(blk, 'Delay8', 'xbsIndex_r4/Delay', ...
            'latency', 'double(bram_latency)', ...
            'reg_retiming', 'on', ...
            'Position', [450 116 480 134]);
    add_line(blk,'add_convert1/1','Delay8/1');
  end

  reuse_block(blk, 'Delay10', 'xbsIndex_r4/Delay', ...
          'latency', 'double(bram_latency)', ...
          'reg_retiming', 'on', ...
          'Position', [450 81 480 99]);
  add_line(blk,'add_convert0/1','Delay10/1');

  %%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%
  % data manipulation before output %
  %%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%

  draw_waveform_output(blk, 'invert0', 'convert0', 'Delay11', 'Delay10/1', src0, ...
    floating_point, float_precision, exp_width, frac_width, [800 80 850 142], [590 81 610 99]);

  misc_invert = 'invert0';
  if has_second_output
    draw_waveform_output(blk, 'invert1', 'convert1', 'Delay9', 'Delay8/1', src1, ...
      floating_point, float_precision, exp_width, frac_width, [800 160 850 222], [590 116 610 134]);

    reuse_block(blk, 'Terminator1', 'built-in/Terminator', ...
            'Position', [880 115 900 135]);
    add_line(blk,'invert0/2','Terminator1/1');

    reuse_block(blk, 'Constant5', 'xbsIndex_r4/Constant', ...
            'const', '0', ...
            'arith_type', 'Unsigned', ...
            'n_bits', '1', ...
            'bin_pt', '0', ...
            'explicit_period', 'on', ...
            'Position', [770 122 785 138]);
    add_line(blk,'Constant5/1','invert0/3');
    misc_invert = 'invert1';
  end

  if debug && has_second_output
      reuse_block(blk, 'gwout0', 'xbsIndex_r4/Gateway Out');
      set_param([blk,'/gwout0'], 'Position', [700 30 750 50]);
      add_line(blk,'Delay8/1','gwout0/1');


      reuse_block(blk, 'ws0', 'built-in/ToWorkspace');
      var_str_split = strsplit(blk,'/');
      var_str_len = length(var_str_split);
      var_str = '';

      if var_str_len < 5
        for i = 1:var_str_len
            var_str = strcat(var_str,string(var_str_split(i)),'_');
        end

      else
        var_str = strcat(string(var_str_split(var_str_len-4)),'_',string(var_str_split(var_str_len-3)),'_',string(var_str_split(var_str_len-2)),'_',string(var_str_split(var_str_len-1)),'_',string(var_str_split(var_str_len)));
      end

      set_param([blk,'/ws0'], 'Position', [800 30 850 50], 'VariableName',strcat(string(var_str), 'ws0'));
      add_line(blk,'gwout0/1','ws0/1');

      reuse_block(blk, 'gwout1', 'xbsIndex_r4/Gateway Out');
      set_param([blk,'/gwout1'], 'Position', [700 0 750 20]);
      add_line(blk,'Delay10/1','gwout1/1');

      reuse_block(blk, 'ws1', 'built-in/ToWorkspace');
      set_param([blk,'/ws1'], 'Position', [800 0 850 20], 'VariableName',strcat(string(var_str), 'ws1'));
      add_line(blk,'gwout1/1','ws1/1');
  end

  misc_source = 'Delay/1';
  if floating_point
    reuse_numeric_block(blk, 'Delay1', 'xbsIndex_r4/Delay', ...
      'latency', 'conv_latency', 'reg_retiming', 'on', 'Position', [590 336 610 354]);
    add_line(blk, misc_source, 'Delay1/1');
    misc_source = 'Delay1/1';
  end
  add_line(blk, misc_source, [misc_invert,'/3']);

  % Number the surviving ports after removing obsolete ones from retuned blocks.
  port0 = output0;
  port1 = output1;
  if strcmp(output0, output1)
    port0 = [output0,'0'];
    port1 = [output1,'1'];
  end
  reuse_block(blk, port0, 'built-in/Outport', 'Position', [875 88 905 102]);
  add_line(blk, 'invert0/1', [port0,'/1']);
  if has_second_output
    reuse_block(blk, port1, 'built-in/Outport', 'Position', [875 168 905 182]);
    add_line(blk, 'invert1/1', [port1,'/1']);
  end

  if strcmp(misc, 'on')
    reuse_block(blk, 'misco', 'built-in/Outport', 'Position', [875 198 905 212]);
  else
    reuse_block(blk, 'misco', 'built-in/Terminator', 'Position', [875 198 905 212]);
  end
  add_line(blk, [misc_invert,'/2'], 'misco/1');

  clean_blocks(blk);
  set_param([blk,'/',port0], 'Port', '1');
  if has_second_output
    set_param([blk,'/',port1], 'Port', '2');
  end
  if strcmp(misc, 'on')
    set_param([blk,'/misco'], 'Port', num2str(2 + has_second_output));
  end

  set_param(blk, 'AttributesFormatString', '');
  save_state(blk, state{:});
  clog('exiting cosin_init',{'trace', 'cosin_init_debug'});

end %cosin_init

function legacy = is_legacy_mask_display(display_code)
  current_display = cosin_mask_display();
  if strcmp(display_code, current_display)
    legacy = false;
    return;
  end
  stock_display = sprintf([ ...
    'if ~(table_bits == 0),\n' ...
    'color(''black'');port_label(''output'',1,output0);\n' ...
    'color(''black'');port_label(''output'',2,output1);\n' ...
    'color(''black'');disp([''z^{-'',num2str(add_latency+mux_latency+conv_latency+bram_latency+neg_latency+mux_latency),''}''],''texmode'',''on'');\n' ...
    'color(''black'');port_label(''input'',1,''theta'');\n' ...
    'if strcmp(misc, ''on''),\n' ...
    'color(''black'');port_label(''input'',2,''misci'');\n' ...
    'color(''black'');port_label(''output'',3,''misco'');\n' ...
    'end\nend']);
  % Ignore formatting whitespace outside quoted text.
  token = '''(?:[^'']|'''')*''|[A-Za-z_]\w*|\d+|\S';
  % The previous generated icon had the current port labels but summed uncast latencies.
  previous_display = regexprep(current_display, 'double\((\w+_latency)\)', '$1');
  tokens = regexp(display_code, token, 'match');
  legacy = isequal(tokens, regexp(stock_display, token, 'match')) || ...
    isequal(tokens, regexp(previous_display, token, 'match'));
end

function draw_waveform_output(blk, name, converter, sign_delay, sign_source, data_source, ...
    floating_point, float_precision, exp_width, frac_width, position, sign_position)
  reuse_block(blk, name, 'built-in/SubSystem', 'Position', position);
  invert_gen([blk,'/',name], floating_point);
  if floating_point
    reuse_numeric_block(blk, sign_delay, 'xbsIndex_r4/Delay', ...
      'latency', 'conv_latency', 'reg_retiming', 'on', 'Position', sign_position);
    add_line(blk, sign_source, [sign_delay,'/1']);
    sign_source = [sign_delay,'/1'];

    reuse_numeric_block(blk, converter, 'xbsIndex_r4/Convert', ...
      'gui_display_data_type', 'Floating-point', 'arith_type', 'Floating-point', ...
      'float_type', float_precision, ...
      'exp_bits', num2str(exp_width), 'fraction_bits', num2str(frac_width), ...
      'latency', 'conv_latency', 'Position', position + [-50 20 -65 -22]);
    add_line(blk, data_source, [converter,'/1']);
    data_source = [converter,'/1'];
  end
  add_line(blk, sign_source, [name,'/1']);
  add_line(blk, data_source, [name,'/2']);
end

function reuse_numeric_block(blk, name, source, varargin)
  % Resolve numeric mask variables as doubles, including each term in a sum.
  numeric_options = ismember(varargin(1:2:end), {'latency', 'bin_pt'});
  for index = find(numeric_options)
    value_index = 2 * index;
    varargin{value_index} = regexprep(varargin{value_index}, '\<[A-Za-z_]\w*\>', 'double($0)');
  end
  reuse_block(blk, name, source, varargin{:});
end

function expression = lookup_expression(waveform, phase, cycle_bits, lookup_bits)
  % sinpi and cospi give exact axis values on the binary phase grid.
  expression = sprintf('%spi(2*(%.17g + (0:%d)/2^%d))', ...
    waveform, phase, 2^lookup_bits-1, cycle_bits);
end

function src = quarter_wave_endpoint(blk, index, src, lookup, lookup_bits, lookup_format, encode_endpoint)
  % A mirrored address can equal the table depth at the quadrant boundary.
  % Carry that bit alongside the RAM read and supply the missing endpoint.
  suffix = num2str(index);
  address = ['add_convert', suffix];
  addr_blk = [blk, '/', address];
  reuse_block(addr_blk, 'endpoint_bit', 'xbsIndex_r4/Slice', ...
      'mode', 'Lower Bit Location + Width', 'bit0', num2str(lookup_bits), ...
      'nbits', '1', 'boolean_output', 'on', 'Position', [740 250 775 275]);
  reuse_block(addr_blk, 'endpoint', 'built-in/Outport', 'Port', '4', 'Position', [840 255 870 269]);
  add_line(addr_blk, 'Mux/1', 'endpoint_bit/1');
  add_line(addr_blk, 'endpoint_bit/1', 'endpoint/1');

  delay = ['endpoint_delay', suffix];
  constant = ['endpoint_value', suffix];
  mux = ['endpoint_mux', suffix];
  y = 110 + 95*index;
  reuse_numeric_block(blk, delay, 'xbsIndex_r4/Delay', 'latency', 'conv_latency+bram_latency', ...
      'reg_retiming', 'on', 'Position', [500 y 540 y+20]);
  value = double(strcmp(lookup, 'sin')) - double(strcmp(lookup, '-sin'));
  reuse_block(blk, constant, 'xbsIndex_r4/Constant', lookup_format{:}, ...
      'const', encode_endpoint(value), 'period', '1', 'Position', [500 y+35 540 y+55]);
  reuse_block(blk, mux, 'xbsIndex_r4/Mux', 'latency', '0', 'Position', [580 y 605 y+65]);
  add_line(blk, [address, '/4'], [delay, '/1']);
  add_line(blk, [delay, '/1'], [mux, '/1']);
  add_line(blk, src, [mux, '/2']);
  add_line(blk, [constant, '/1'], [mux, '/3']);
  src = [mux, '/1'];
end

function vector = component_init_vector(values, n_bits, bin_pt)
  % Round and saturate before ROM initialization so, for example, cos(0)
  % cannot wrap at the upper end of a Q1.39 word.
  scale = 2^bin_pt;
  limit = 2^(n_bits-1);
  values = max(-limit, min(limit-1, round(values*scale)))/scale;
  vector = mat2str(values, 17);
end

function source = draw_fixed_waveform_rom(blk, name, values, n_bits, bin_pt, memory, address, position)
  if n_bits > 64
    error('cosin_init:InvalidRomWidth', 'A packed waveform ROM supports up to 64 bits per word.');
  end
  scaled = round(pow2(values(:), bin_pt));
  % A double cannot hold every rail or two's-complement word at this width.
  sign_bit = bitshift(uint64(1), n_bits - 1);
  mask = bitshift(intmax('uint64'), n_bits - 64);
  words = uint64(max(scaled, 0));
  words(scaled >= double(sign_bit)) = sign_bit - uint64(1);
  negative = scaled < 0;
  magnitude = uint64(min(-scaled(negative), double(sign_bit)));
  words(negative) = mask - magnitude + uint64(1);
  rom = unsigned_coeff_rom(blk, name, words, n_bits, 'double(bram_latency)', memory, address, position);
  cast = [name,'_signed'];
  reuse_numeric_block(blk, cast, 'xbsIndex_r4/Reinterpret', ...
    'force_arith_type', 'on', 'arith_type', 'Signed  (2''s comp)', ...
    'force_bin_pt', 'on', 'bin_pt', 'bin_pt', 'Position', position + [80 0 60 0]);
  add_line(blk, rom, [cast,'/1']);
  source = [cast,'/1'];
end

function [src0, src1] = draw_split_waveform_ram(blk, values, width, point, lookup_bits, memory, address0, address1)
  % Share both RAM halves between the translated addresses. A Q1.63 positive
  % rail would round to +1 if serialized as a single floating-point literal.
  words = doubles2unsigned(values(:), width, point, width);
  high = bitshift(words, -32);
  low = bitand(words, uint64(intmax('uint32')));
  word_type = {'gui_display_data_type', 'Fixed-point', 'arith_type', 'Unsigned', ...
    'bin_pt', '0', 'explicit_period', 'off', 'n_bits'};
  draw_waveform_ram(blk, 'lookup_high', mat2str(double(high.'), 17), lookup_bits, memory, ...
    [word_type, {num2str(width-32)}], address0, address1, [405 390 460 550]);
  draw_waveform_ram(blk, 'lookup_low', mat2str(double(low.'), 17), lookup_bits, memory, ...
    [word_type, {'32'}], address0, address1, [405 580 460 740]);

  % Concatenation and signed reinterpretation add no cycles to either read.
  sources = {'', ''};
  for port = 1:(1 + ~isempty(address1))
    suffix = num2str(port);
    join = ['lookup_join', suffix];
    cast = ['lookup_signed', suffix];
    y = 405 + 180*(port-1);
    reuse_block(blk, join, 'xbsIndex_r4/Concat', 'num_inputs', '2', 'Position', [520 y 545 y+70]);
    add_line(blk, ['lookup_high/', suffix], [join, '/1']);
    add_line(blk, ['lookup_low/', suffix], [join, '/2']);
    reuse_block(blk, cast, 'xbsIndex_r4/Reinterpret', ...
      'force_arith_type', 'on', 'arith_type', 'Signed  (2''s comp)', ...
      'force_bin_pt', 'on', 'bin_pt', num2str(point), 'Position', [575 y 625 y+40]);
    add_line(blk, [join, '/1'], [cast, '/1']);
    sources{port} = [cast, '/1'];
  end
  src0 = sources{1};
  src1 = sources{2};
end

function draw_waveform_ram(blk, name, init_vector, lookup_bits, memory, data_type, address0, address1, position)
  if isempty(address1)
    primitive = 'xbsIndex_r4/Single Port RAM';
    options = {'en', 'off'};
  else
    primitive = 'xbsIndex_r4/Dual Port RAM';
    options = {};
  end
  reuse_block(blk, name, primitive, options{:}, ...
    'initVector', init_vector, 'depth', sprintf('2^%d', lookup_bits), ...
    'latency', 'double(bram_latency)', 'distributed_mem', memory, 'Position', position);

  add_line(blk, address0, [name,'/1']);
  tie_ram_write_port(blk, name, 2, data_type, position(1:2) + [-55 24]);
  if ~isempty(address1)
    add_line(blk, address1, [name,'/4']);
    % Distributed dual-port RAM has only one write-data port.
    if strcmp(memory, 'Block RAM')
      tie_ram_write_port(blk, name, 5, data_type, position(1:2) + [-55 104]);
    end
  end
end

function tie_ram_write_port(blk, ram, data_port, data_type, top_left)
  data = [ram,'_data',num2str(data_port)];
  enable = [ram,'_we',num2str(data_port)];
  reuse_block(blk, data, 'xbsIndex_r4/Constant', 'const', '0', data_type{:}, ...
    'Position', [top_left, top_left + [20 20]]);
  reuse_block(blk, enable, 'xbsIndex_r4/Constant', ...
    'const', '0', 'gui_display_data_type', 'Boolean', 'arith_type', 'Boolean', ...
    'Position', [top_left + [0 25], top_left + [20 45]]);
  add_line(blk, [data,'/1'], [ram,'/',num2str(data_port)]);
  add_line(blk, [enable,'/1'], [ram,'/',num2str(data_port + 1)]);
end

function add_convert_init(blk, full_cycle_bits, address_bits, lookup_bits, lookup_function, output)

  clog(sprintf('full_cycle_bits = %d, address_bits = %d, lookup_bits = %d. lookup_function = %s, output = %s', full_cycle_bits, address_bits, lookup_bits, lookup_function, output), {'add_convert_init_debug', 'cosin_init_debug'});

  pad_bits = full_cycle_bits - address_bits;   %need to pad address bits in to get to full cycle 

  diff_bits = full_cycle_bits - lookup_bits;   %what fraction of a cycle are we storing 

  %reference using cos as lookup
  names = {'cos', '-sin', '-cos', 'sin'};
  
  %find how far lookup function is from our reference
  base = find(strcmp(lookup_function,names));

  %now find how far the required output is from our reference
  offset = find(strcmp(output,names));
  
  %find how many quadrants to shift address by to get to lookup function
  direction_offset = mod(offset - base,4);

  if (diff_bits == 2) && (strcmp(lookup_function, 'cos') || strcmp(lookup_function, '-cos')),
    negate_offset = mod(direction_offset + 1,4);
  else
    negate_offset = direction_offset;
  end  

  clog(sprintf('direction offset = %d, diff_bits = %d', direction_offset, diff_bits), {'add_convert_init_debug', 'cosin_init_debug'});

  reuse_block(blk, 'theta', 'built-in/Inport', 'Port', '1', 'Position', [20 213 50 227]);

  if pad_bits ~= 0,
    reuse_block(blk, 'pad', 'xbsIndex_r4/Constant', 'const', '0', ...
            'arith_type', 'Unsigned', 'n_bits', num2str(pad_bits), ...
            'bin_pt', '0', 'Position', [65 185 85 205]);

    reuse_block(blk, 'fluff', 'xbsIndex_r4/Concat', ...
            'num_inputs', '2', 'Position', [105 180 130 235]);
    add_line(blk, 'theta/1', 'fluff/2');    
    add_line(blk, 'pad/1', 'fluff/1');    
  end
  
  reuse_block(blk, 'add', 'built-in/Outport', 'Port', '2', 'Position', [840 203 870 217]);

  reuse_block(blk, 'new_add', 'xbsIndex_r4/Slice', ...
          'nbits', num2str(lookup_bits), ...
          'mode', 'Lower Bit Location + Width', ...
          'Position', [380 242 410 268]);

  %%%%%%%%%%%%%%%%%%%%%%%
  % address translation %
  %%%%%%%%%%%%%%%%%%%%%%%

  if ~(direction_offset == 0 && diff_bits == 0),

    reuse_block(blk, 'quadrant', 'xbsIndex_r4/Slice', 'nbits', '2', 'Position', [150 172 180 198]);
    if pad_bits == 0, add_line(blk,'theta/1','quadrant/1');
    else add_line(blk, 'fluff/1', 'quadrant/1');
    end

    reuse_block(blk, 'direction_offset', 'xbsIndex_r4/Constant', ...
            'const', num2str(direction_offset), ...
            'arith_type', 'Unsigned', ...
            'n_bits', '2', ...
            'bin_pt', '0', ...
            'Position', [55 150 75 170]);

    reuse_block(blk, 'AddSub5', 'xbsIndex_r4/AddSub', ...
            'latency', '0', ...
            'precision', 'User Defined', ...
            'n_bits', '2', ...
            'bin_pt', '0', ...
            'use_behavioral_HDL', 'off', ...
            'Position', [240 148 285 197]);
    add_line(blk,'direction_offset/1','AddSub5/1');
    add_line(blk,'quadrant/1','AddSub5/2');

    reuse_block(blk, 'lookup', 'xbsIndex_r4/Slice', 'nbits', num2str(full_cycle_bits-2), 'mode', 'Lower Bit Location + Width', ...
            'Position', [150 252 180 278]);
    if pad_bits == 0, add_line(blk,'theta/1','lookup/1');
    else add_line(blk, 'fluff/1', 'lookup/1');
    end

    reuse_block(blk, 'Concat', 'xbsIndex_r4/Concat', 'num_inputs', '2', 'Position', [320 233 345 277]);
    add_line(blk,'lookup/1','Concat/2');
    add_line(blk,'AddSub5/1','Concat/1');

    add_line(blk,'Concat/1','new_add/1');
  else, 
    if diff_bits == 0, add_line(blk,'theta/1','new_add/1');
    else add_line(blk, 'fluff/1', 'new_add/1');
    end
  end %if diff_bits == 0

  reuse_numeric_block(blk, 'Delay14', 'xbsIndex_r4/Delay', ...
    'reg_retiming', 'off', 'latency', 'add_latency', 'Position', [540 201 570 219]);
  add_line(blk,'new_add/1','Delay14/1');

  reuse_numeric_block(blk, 'Convert2', 'xbsIndex_r4/Convert', ...
          'arith_type', 'Unsigned', ...
          'n_bits', num2str(lookup_bits), ...
          'bin_pt', '0', ...
          'overflow', 'Saturate', ...
          'latency', 'conv_latency', ...
          'pipeline', 'on', ...
          'Position', [785 201 810 219]);
  add_line(blk,'Convert2/1','add/1');

  %%%%%%%%%%%%%
  % backwards %
  %%%%%%%%%%%%%
  
  %only need backwards translation for quarter cycle operation
  if (diff_bits == 2),

    reuse_block(blk, 'backwards', 'xbsIndex_r4/Slice', ...
            'boolean_output', 'on', ...
            'mode', 'Lower Bit Location + Width', ...
            'bit0', '0', ...
            'Position', [380 166 410 184]);

    reuse_block(blk, 'Constant4', 'xbsIndex_r4/Constant', ...
            'const', num2str(2^lookup_bits), ...
            'arith_type', 'Unsigned', ...
            'n_bits', num2str(lookup_bits+1), ...
            'bin_pt', '0', ...
            'Position', [450 220 475 240]);

    reuse_numeric_block(blk, 'AddSub', 'xbsIndex_r4/AddSub', ...
            'mode', 'Subtraction', ...
            'latency', 'add_latency', ...
            'precision', 'User Defined', ...
            'n_bits',  num2str(lookup_bits+1), ...
            'bin_pt', '0', ...
            'pipelined', 'on', ...
            'Position', [530 217 575 268]);

    reuse_numeric_block(blk, 'Mux', 'xbsIndex_r4/Mux', 'latency', 'mux_latency', 'Position', [675 156 700 264]);

    reuse_numeric_block(blk, 'Delay13', 'xbsIndex_r4/Delay', ...
            'latency', 'add_latency', ...
            'reg_retiming', 'off', ...
            'Position', [540 166 570 184]);

    add_line(blk,'AddSub5/1','backwards/1');
    add_line(blk,'backwards/1','Delay13/1');
    add_line(blk,'new_add/1','AddSub/2');
    add_line(blk,'Constant4/1','AddSub/1');
    add_line(blk,'Delay13/1','Mux/1');
    add_line(blk,'Delay14/1','Mux/2');
    add_line(blk,'AddSub/1','Mux/3');
    add_line(blk,'Mux/1','Convert2/1');

  else,
    %no backwards translation so just delay and put new address through
    reuse_numeric_block(blk, 'Delay13', 'xbsIndex_r4/Delay', ...
      'reg_retiming', 'on', 'latency', 'mux_latency', 'Position', [675 201 705 219]);
    add_line(blk,'Delay14/1','Delay13/1');
    add_line(blk,'Delay13/1','Convert2/1');
  
  end %backwards translation

  %%%%%%%%%%%%%%%%%%%%%%
  % invert logic chain %
  %%%%%%%%%%%%%%%%%%%%%% 
 
  reuse_block(blk, 'negate', 'built-in/Outport', 'Port', '1', 'Position', [835 98 865 112]);

  %need inversion if not got full cycle 
  if (diff_bits ~= 0), 
   
    reuse_block(blk, 'invert', 'xbsIndex_r4/Slice', ...
        'boolean_output', 'on', ...
        'Position', [380 96 410 114]);

    %if different sized offset
    if (negate_offset ~= direction_offset), 
      reuse_block(blk, 'negate_offset', 'xbsIndex_r4/Constant', ...
              'const', num2str(negate_offset), ...
              'arith_type', 'Unsigned', ...
              'n_bits', '2', ...
              'bin_pt', '0', ...
              'Position', [55 80 75 100]);

      reuse_block(blk, 'AddSub1', 'xbsIndex_r4/AddSub', ...
              'latency', '0', ...
              'precision', 'User Defined', ...
              'n_bits', '2', ...
              'bin_pt', '0', ...
              'pipelined', 'on', ...
              'Position', [240 78 285 127]);
    
      add_line(blk,'negate_offset/1','AddSub1/1');
      add_line(blk,'quadrant/1','AddSub1/2');
      add_line(blk,'AddSub1/1','invert/1');
    else,
      add_line(blk,'AddSub5/1','invert/1');
    end
    
    reuse_numeric_block(blk, 'Delay2', 'xbsIndex_r4/Delay', ...
            'latency', 'add_latency+mux_latency+conv_latency', ...
            'reg_retiming', 'on', ...
            'Position', [675 96 705 114]);
    add_line(blk,'invert/1','Delay2/1');
    add_line(blk,'Delay2/1','negate/1');

  else, %otherwise no inversion required
      clog('no inversion required', {'add_convert_init_debug', 'cosin_init_debug'});
      reuse_block(blk, 'invert', 'xbsIndex_r4/Constant', ...
              'const', '0', ...
              'gui_display_data_type', 'Boolean', 'arith_type', 'Boolean', ...
              'explicit_period', 'on', ...
              'period', '1', ...
              'Position', [675 96 705 114]);
      add_line(blk, 'invert/1', 'negate/1'); 
  end

  %%%%%%%%%%%%%%
  % misc chain %
  %%%%%%%%%%%%%%
  
  reuse_block(blk, 'misci', 'built-in/Inport', ...
          'Port', '2', ...
          'Position', sprintf('[20 303 50 317]'));

  reuse_numeric_block(blk, 'Delay1', 'xbsIndex_r4/Delay', ...
          'latency', 'mux_latency+add_latency+conv_latency', ...
          'reg_retiming', 'on', ...
          'Position', [540 301 570 319]);
  add_line(blk,'misci/1','Delay1/1');

  reuse_block(blk, 'misco', 'built-in/Outport', ...
          'Port', '3', ...
          'Position', [835 303 865 317]);
  add_line(blk,'Delay1/1','misco/1');

end % add_convert_init

function vals = gen_vals(func, phase, table_bits, subset)
    % Evaluate binary turns directly so all four axes are exact before quantization.
    half_turns = 2*(phase + (0:subset-1)/2^table_bits);
    switch func
      case 'sin',  vals = sinpi(half_turns);
      case 'cos',  vals = cospi(half_turns);
      case '-sin', vals = -sinpi(half_turns);
      case '-cos', vals = -cospi(half_turns);
    end
end %gen_vals

function invert_gen(blk,floating_point)

	invert_mask(blk, floating_point);
	invert_init(blk,floating_point);
end % invert_gen

function invert_mask(blk, floating_point)

    % Disabled fixed-point mask fields need not resolve on a floating graph.
    mask_values = 'double(n_bits)|double(bin_pt)|double(neg_latency)|double(mux_latency)';
    if floating_point
        mask_values = '18|17|double(neg_latency)|double(mux_latency)';
    end

	set_param(blk, ...
		'Mask', 'on', ...
		'MaskSelfModifiable', 'off', ...
		'MaskPromptString', 'bit width|binary point|negate latency|mux latency', ...
		'MaskStyleString', 'edit,edit,edit,edit', ...
		'MaskCallbackString', '|||', ...
		'MaskEnableString', 'on,on,on,on', ...
		'MaskVisibilityString', 'on,on,on,on', ...
		'MaskToolTipString', 'on,on,on,on', ...
		'MaskVariables', 'n_bits=@1;bin_pt=@2;neg_latency=@3;mux_latency=@4;', ...
		'MaskValueString', mask_values, ...
		'BackgroundColor', 'white');

end % invert_mask

function invert_init(blk,floating_point)

	reuse_block(blk, 'negate', 'built-in/Inport', ...
		'Port', '1', ...
		'Position', [15 43 45 57]);

	reuse_block(blk, 'in', 'built-in/Inport', ...
		'Port', '2', ...
		'Position', [15 83 45 97]);

	reuse_block(blk, 'misci', 'built-in/Inport', ...
		'Port', '3', ...
		'Position', [15 193 45 207]);

	reuse_block(blk, 'Delay21', 'xbsIndex_r4/Delay', ...
		'latency', 'neg_latency', ...
                'reg_retiming', 'on', ...
		'Position', [110 41 140 59]);

	reuse_block(blk, 'Delay20', 'xbsIndex_r4/Delay', ...
		'latency', 'neg_latency', ...
                'reg_retiming', 'on', ...
		'Position', [110 81 140 99]);

	if floating_point
        reuse_block(blk, 'Negate', 'xbsIndex_r4/Negate', ...
            'precision', 'Full', ...
            'arith_type', 'Signed  (2''s comp)', ...
            'n_bits', 'n_bits', ...
            'bin_pt', 'bin_pt', ...
            'latency', 'neg_latency', ...
                    'overflow', 'Saturate', ...
            'Position', [100 119 155 141]);
    else
        reuse_block(blk, 'Negate', 'xbsIndex_r4/Negate', ...
            'precision', 'User Defined', ...
            'arith_type', 'Signed  (2''s comp)', ...
            'n_bits', 'n_bits', ...
            'bin_pt', 'bin_pt', ...
            'latency', 'neg_latency', ...
                    'overflow', 'Saturate', ...
            'Position', [100 119 155 141]);
    end
    

	reuse_block(blk, 'mux', 'xbsIndex_r4/Mux', ...
		'latency', 'mux_latency', ...
		'Position', [215 26 250 154]);

	reuse_block(blk, 'Delay1', 'xbsIndex_r4/Delay', ...
		'latency', 'mux_latency+neg_latency', ...
                'reg_retiming', 'on', ...
		'Position', [215 191 245 209]);

	reuse_block(blk, 'out', 'built-in/Outport', ...
		'Port', '1', ...
		'Position', [300 83 330 97]);

	reuse_block(blk, 'misco', 'built-in/Outport', ...
		'Port', '2', ...
		'Position', [300 193 330 207]);

	add_line(blk,'misci/1','Delay1/1');
	add_line(blk,'negate/1','Delay21/1');
	add_line(blk,'in/1','Negate/1');
	add_line(blk,'in/1','Delay20/1');
	add_line(blk,'Delay21/1','mux/1');
	add_line(blk,'Delay20/1','mux/2');
	add_line(blk,'Negate/1','mux/3');
	add_line(blk,'mux/1','out/1');
	add_line(blk,'Delay1/1','misco/1');
end % invert_init



