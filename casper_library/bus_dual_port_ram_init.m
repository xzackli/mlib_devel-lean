%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%
%                                                                             %
%   SKA Africa                                                                %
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

function bus_dual_port_ram_init(blk, varargin)
  log_group = 'bus_dual_port_ram_init_debug';

  clog('entering bus_dual_port_ram_init', {'trace', log_group});
  
  defaults = { ...
    'n_bits', repmat(10, 1, 8), 'bin_pts', repmat(0, 1, 8), ...
    'init_vector', repmat(zeros(8192, 1), 1, 8), ...
    'max_fanout', 3, 'mem_type', 'Block RAM', ... %'Distributed memory' 'Block RAM' 
    'bram_optimization', 'Speed', ...              %'Speed' 'Area' 
    'async_a', 'off', 'async_b', 'on', 'b_to_a_ratio_bits', 0, 'misc', 'off', ...
    'bram_latency', 1, 'fan_latency', 1, ...
    'addra_register', 'on', 'addra_implementation', 'behavioral', ...
    'dina_register', 'on', 'dina_implementation', 'behavioral', ...
    'wea_register', 'on', 'wea_implementation', 'behavioral', ...
    'ena_register', 'on', 'ena_implementation', 'behavioral', ...
    'addrb_register', 'on', 'addrb_implementation', 'behavioral', ...
    'dinb_register', 'on', 'dinb_implementation', 'behavioral', ...
    'web_register', 'on', 'web_implementation', 'behavioral', ...
    'enb_register', 'on', 'enb_implementation', 'behavioral', ...
  };  
  
  % A deep single-port instance draws this same circuit in a private
  % subsystem. Only the public masked block has a library link to disable.
  private_core = strcmp(get_param(blk, 'MaskType'), 'bus_single_port_ram_banks');
  if ~private_core, check_mask_type(blk, 'bus_dual_port_ram'); end

  % Read the previous drawing before munge_block or delete_lines changes it.
  % An explicit init argument can migrate an instance to 'word' order.
  [b_data_order, redraw_state] = saved_b_data_order(blk, varargin{:});
  state_args = {'defaults', defaults, 'drawing_version', 5, varargin{:}, 'b_data_order', b_data_order};
  if same_state(blk, state_args{:}), return, end
  if ~private_core, munge_block(blk, varargin{:}); end

  xpos = 50; xinc = 80;
  ypos = 50; yinc = 40;

  port_w = 30; port_d = 14;
  slice_w = 30; slice_d = 20; 
  rep_w = 50; rep_d = 25;
  bus_expand_w = 50; bus_expand_d = 10;
  bus_create_w = 50; bus_create_d = 10;
  bram_w = 50; bram_d = 55;
  del_w = 30; del_d = 20;
  maxy = 2^15; %Simulink coordinate limit is maxy-1

  n_bits                    = get_var('n_bits', 'defaults', defaults, varargin{:});
  bin_pts                   = get_var('bin_pts', 'defaults', defaults, varargin{:});
  init_vector               = get_var('init_vector', 'defaults', defaults, varargin{:});
  bram_latency              = get_var('bram_latency', 'defaults', defaults, varargin{:});
  mem_type                  = get_var('mem_type', 'defaults', defaults, varargin{:});
  bram_optimization         = get_var('bram_optimization', 'defaults', defaults, varargin{:});
  b_to_a_ratio_bits         = get_var('b_to_a_ratio_bits', 'defaults', defaults, varargin{:});
  misc                      = get_var('misc', 'defaults', defaults, varargin{:});
  async_a                   = get_var('async_a', 'defaults', defaults, varargin{:});
  async_b                   = get_var('async_b', 'defaults', defaults, varargin{:});
  max_fanout                = get_var('max_fanout', 'defaults', defaults, varargin{:});
  fan_latency               = get_var('fan_latency', 'defaults', defaults, varargin{:});
  addra_register            = get_var('addra_register', 'defaults', defaults, varargin{:});
  addra_implementation      = get_var('addra_implementation', 'defaults', defaults, varargin{:});
  dina_register             = get_var('dina_register', 'defaults', defaults, varargin{:});
  dina_implementation       = get_var('dina_implementation', 'defaults', defaults, varargin{:});
  wea_register              = get_var('wea_register', 'defaults', defaults, varargin{:});
  wea_implementation        = get_var('wea_implementation', 'defaults', defaults, varargin{:});
  ena_register              = get_var('ena_register', 'defaults', defaults, varargin{:});
  ena_implementation        = get_var('ena_implementation', 'defaults', defaults, varargin{:});
  addrb_register            = get_var('addrb_register', 'defaults', defaults, varargin{:});
  addrb_implementation      = get_var('addrb_implementation', 'defaults', defaults, varargin{:});
  dinb_register             = get_var('dinb_register', 'defaults', defaults, varargin{:});
  dinb_implementation       = get_var('dinb_implementation', 'defaults', defaults, varargin{:});
  web_register              = get_var('web_register', 'defaults', defaults, varargin{:});
  web_implementation        = get_var('web_implementation', 'defaults', defaults, varargin{:});
  enb_register              = get_var('enb_register', 'defaults', defaults, varargin{:});
  enb_implementation        = get_var('enb_implementation', 'defaults', defaults, varargin{:});

  %default state, do nothing 
  if ~isempty(n_bits) && n_bits(1) == 0,
    set_param(blk, 'UserData', redraw_state);
    delete_lines(blk);
    clean_blocks(blk);
    save_state(blk, state_args{:});  % Save and back-populate mask parameter values
    clog('exiting bus_dual_port_ram_init', {'trace', log_group});
    return;
  end

  if isempty(init_vector) || isempty(n_bits),
    error('Bus RAM requires a nonempty initialization matrix and data widths.');
  end
  [riv, civ]  = size(init_vector);
  [rnb, cnb]  = size(n_bits);
  [rbp, cbp]  = size(bin_pts);

  if (cnb ~= 1 && cbp ~= 1) && ((civ ~= cnb) || (civ ~= cbp)),
    clog('The number of columns in initialisation vector must match the number of values in binary point and number of bits parameter specifications', {'error', log_group});
    error('The number of columns in initialisation vector must match the number of values in binary point and number of bits parameter specifications');
  end

  %%%%%%%%%%%%%%%
  % input ports %
  %%%%%%%%%%%%%%%

  validateattributes(max_fanout, {'numeric', 'logical'}, {'real', 'scalar'}, mfilename, 'max_fanout');
  max_fanout = double(max_fanout);
  if ~isfinite(max_fanout) || max_fanout < 1 || max_fanout ~= fix(max_fanout),
    error('Maximum fanout must be a finite positive integer.');
  end
  validateattributes(b_to_a_ratio_bits, {'numeric', 'logical'}, {'real', 'scalar'}, mfilename, 'b_to_a_ratio_bits');
  b_to_a_ratio_bits = double(b_to_a_ratio_bits);
  if ~isfinite(b_to_a_ratio_bits) || b_to_a_ratio_bits ~= fix(b_to_a_ratio_bits),
    error('B-to-A ratio bits must be a finite integer.');
  end
  write_b = strcmp(mem_type, 'Block RAM');
  if write_b && abs(b_to_a_ratio_bits) > 5,
    error('Block RAM supports port width ratios from 1:32 to 32:1.');
  end
  if ~write_b && b_to_a_ratio_bits ~= 0,
    error('Distributed memory requires equal A- and B-port widths.');
  end
  ratio = 2^b_to_a_ratio_bits;
  if mod(riv, ratio) ~= 0,
    error('The initializer must contain a whole number of B-port rows.');
  end
  % Depth is specified in A words. Both ports must fit the same core.
  if write_b,
    maxa = 2^17 * min(1, ratio);
    min_depth = max(2, 2*ratio);
  else
    maxa = 2^16;
    min_depth = 16;
  end
  banks = ceil(riv / maxa);
  bank_bits = ceil(log2(banks));
  rows_per_bank = min(riv, maxa);
  a_row_bits = ceil(log2(rows_per_bank));
  b_row_bits = ceil(log2(rows_per_bank/ratio));
  bank_depth = max(rows_per_bank, min_depth);
  a_phys_bits = ceil(log2(bank_depth));
  b_phys_bits = ceil(log2(bank_depth/ratio));
  if ~write_b || strcmp(async_a, 'on') || strcmp(async_b, 'on'),
    bank_depth = 2^a_phys_bits;
  end
  padded = banks*bank_depth > riv;
  addra_latency = fan_latency * strcmp(addra_register, 'on');
  addrb_latency = fan_latency * strcmp(addrb_register, 'on');
  ena_latency = fan_latency * strcmp(ena_register, 'on');
  enb_latency = fan_latency * strcmp(enb_register, 'on');
  
  %The calculations below anticipate how BRAMs are to be configured by the Xilinx tools
  %(as detailed in UG190), explicitly generates these, and attempts to control fanout into
  %these
 
  %if optimizing for Area, do the best we can minimising fanout while still using whole BRAMs
  %fanout for very deep BRAMs will be large
  %TODO this should depend on FPGA architecture
  if strcmp(bram_optimization, 'Area'), 
    if      (rows_per_bank >= 2^12), max_word_size = 9;
    elseif  (rows_per_bank >= 2^11), max_word_size = 18;
    else,                  max_word_size = 36;
    end
  %if optimising for Speed, keep splitting word size even if wasting BRAM resources
  else, 
    if      (rows_per_bank >= 2^15), max_word_size = 1;
    elseif  (rows_per_bank >= 2^14), max_word_size = 2;
    elseif  (rows_per_bank >= 2^13), max_word_size = 4;
    elseif  (rows_per_bank >= 2^12), max_word_size = 9;
    elseif  (rows_per_bank >= 2^11), max_word_size = 18;
    else,                  max_word_size = 36;
    end
  end
  
  if cnb == 1,
    n_bits = repmat(n_bits, 1, civ);
    bin_pts = repmat(bin_pts, 1, civ);
  end
  total_bits = sum(double(n_bits));
  lane_count = max(1, 1/ratio);
  if total_bits < 1 || mod(total_bits, lane_count) ~= 0,
    error('A word of %d bits cannot be split into %d B words.', total_bits, lane_count);
  end

  % Every tile needs a whole number of bits on both ports. Align the
  % candidate A tile widths to the number of narrower B words it contains.
  candidates = [1 2 4 9 18 36];
  candidates = candidates(candidates >= max_word_size);
  candidates = unique(max(lane_count, floor(candidates/lane_count)*lane_count));
  stride = bram_d + yinc;
  tile_rows = 128;
  tile_pitch = 220;
  bank_top = 8000;
  for max_word_size = candidates,
    ctiv = ceil(total_bits/max_word_size);
    replication = ceil(ctiv/max_fanout);
    validateattributes(replication, {'double'}, {'scalar', 'finite', 'integer', 'positive', '<=', ctiv}, mfilename, 'replication');
    tile_span = tile_pitch*floor((max(ctiv, replication)-1)/tile_rows);
    bank_width = 560 + tile_span;
    input_ports = 2*ctiv + 6*replication;
    spacing = min(bus_expand_d, max(1, floor(4096/input_ports)));
    bank_height = 20 + max([400 + spacing*input_ports, ...
      40 + stride*min(tile_rows, max(ctiv, replication)), 2*(bus_create_d*ctiv + yinc)]);
    bank_rows_per_column = floor((maxy-1-bank_top)/bank_height);
    bank_columns = floor((maxy-1-450)/bank_width);
    if ctiv*bram_d <= maxy && banks <= bank_rows_per_column*bank_columns,
      break;
    elseif max_word_size == candidates(end),
      error('Bus RAM layout cannot fit %d banks of %d tiles in the Simulink drawing.', banks, ctiv);
    end
  end
  bus_expand_d = spacing;
  outputWidth = [mod(total_bits, max_word_size), ...
    repmat(max_word_size, 1, floor(total_bits/max_word_size))];
  outputWidth = outputWidth(outputWidth > 0);
  [translated_init_vecs, result] = doubles2unsigned(init_vector, n_bits, bin_pts, max_word_size);
  if result ~= 0 || ~isequal(size(translated_init_vecs), [riv ctiv]),
    error('Could not translate the initialization matrix into the selected RAM tiles.');
  end
  word_order = strcmp(b_data_order, 'word') && ctiv > 1;
  permute_a = word_order && ratio < 1;
  permute_b = word_order && ratio > 1;
  if permute_a,
    translated_init_vecs = pack_a_init(translated_init_vecs, outputWidth, lane_count);
  end

  set_param(blk, 'UserData', redraw_state);
  delete_lines(blk);

  ypos_tmp  = ypos + yinc + del_d;   %leave space for misc_port

  ypos_tmp  = ypos_tmp + yinc + slice_d; %space for slice

  ypos_tmp  = ypos_tmp + bus_expand_d*replication/2;
  reuse_block(blk, 'addrb', 'built-in/inport', ...
    'Port', '4', 'Position', [xpos-port_w/2 ypos_tmp-port_d/2 xpos+port_w/2 ypos_tmp+port_d/2]);
  ypos_tmp  = ypos_tmp + yinc + bus_expand_d*replication/2;
  
  ypos_tmp  = ypos_tmp + yinc + slice_d; %space for slice
  
  ypos_tmp  = ypos_tmp + bus_expand_d*replication/2;
  reuse_block(blk, 'addra', 'built-in/inport', ...
    'Port', '1', 'Position', [xpos-port_w/2 ypos_tmp-port_d/2 xpos+port_w/2 ypos_tmp+port_d/2]);
  ypos_tmp  = ypos_tmp + yinc + bus_expand_d*replication/2;

  ypos_tmp  = ypos_tmp + bus_expand_d*ctiv/2;
  reuse_block(blk, 'dina', 'built-in/inport', ...
    'Port', '2', 'Position', [xpos-port_w/2 ypos_tmp-port_d/2 xpos+port_w/2 ypos_tmp+port_d/2]);
  ypos_tmp  = ypos_tmp + yinc + bus_expand_d*ctiv/2;
 
  ypos_tmp  = ypos_tmp + bus_expand_d*replication/2;
  reuse_block(blk, 'wea', 'built-in/inport', ...
    'Port', '3', 'Position', [xpos-port_w/2 ypos_tmp-port_d/2 xpos+port_w/2 ypos_tmp+port_d/2]);
  ypos_tmp  = ypos_tmp + yinc + bus_expand_d*replication/2;

  port_index = 5;
  %if we are using Block RAM, then need ports for dinb and web
  if strcmp(mem_type, 'Block RAM'),
    ypos_tmp  = ypos_tmp + bus_expand_d*ctiv/2;
    reuse_block(blk, 'dinb', 'built-in/inport', ...
      'Port', num2str(port_index), 'Position', [xpos-port_w/2 ypos_tmp-port_d/2 xpos+port_w/2 ypos_tmp+port_d/2]);
    ypos_tmp  = ypos_tmp + yinc + bus_expand_d*ctiv/2;
    port_index = port_index + 1;    

    ypos_tmp  = ypos_tmp + bus_expand_d*replication/2;
    reuse_block(blk, 'web', 'built-in/inport', ...
      'Port', num2str(port_index), 'Position', [xpos-port_w/2 ypos_tmp-port_d/2 xpos+port_w/2 ypos_tmp+port_d/2]);
    ypos_tmp  = ypos_tmp + yinc + bus_expand_d*replication/2;
    port_index = port_index + 1;    
  end

  % asynchronous A port
  if strcmp(async_a, 'on'),
    ypos_tmp  = ypos_tmp + bus_expand_d*replication/2;
    reuse_block(blk, 'ena', 'built-in/inport', ...
      'Port', num2str(port_index), 'Position', [xpos-port_w/2 ypos_tmp-port_d/2 xpos+port_w/2 ypos_tmp+port_d/2]);
    ypos_tmp = ypos_tmp + yinc + bus_expand_d*replication/2;
    port_index = port_index + 1;
  end

  % asynchronous B port
  if strcmp(async_b, 'on'),
    ypos_tmp  = ypos_tmp + bus_expand_d*replication/2;
    reuse_block(blk, 'enb', 'built-in/inport', ...
      'Port', num2str(port_index), 'Position', [xpos-port_w/2 ypos_tmp-port_d/2 xpos+port_w/2 ypos_tmp+port_d/2]);
    ypos_tmp = ypos_tmp + yinc + bus_expand_d*replication/2;
    port_index = port_index + 1;
  end
  
  %misc port
  if strcmp(misc, 'on'),
    ypos_tmp = ypos + port_d/2;
    reuse_block(blk, 'misci', 'built-in/inport', ...
      'Port', num2str(port_index), 'Position', [xpos-port_w/2 ypos_tmp-port_d/2 xpos+port_w/2 ypos_tmp+port_d/2]);
  end

  xpos      = xpos + xinc + port_w/2; 

  %%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%
  % bank address bits and Boolean strobes                %
  %%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%
 
  xpos = xpos + slice_w/2;
  ypos_tmp  = ypos + del_d + yinc; %space for misc port

  raw_b = unsigned_address(blk, 'b', xpos-62, ypos_tmp+10);
  raw_a = unsigned_address(blk, 'a', xpos-62, ypos_tmp+110+bus_expand_d*replication);
  if (banks > 1),
    ypos_tmp = ypos_tmp + slice_d/2;
    reuse_block(blk, 'bmsbs_slice', 'xbsIndex_r4/Slice', ...
      'nbits', num2str(bank_bits), 'mode', 'Lower Bit Location + Width', ...
      'bit0', num2str(b_row_bits), 'base0', 'LSB of Input', ...
      'Position', [xpos-slice_w/2 ypos_tmp-slice_d/2 xpos+slice_w/2 ypos_tmp+slice_d/2]);
    add_line(blk, raw_b, 'bmsbs_slice/1');
    ypos_tmp = ypos_tmp + yinc + slice_d/2;

    ypos_tmp = ypos_tmp + yinc + bus_expand_d*replication; % addrb

    ypos_tmp = ypos_tmp + slice_d/2;
    reuse_block(blk, 'amsbs_slice', 'xbsIndex_r4/Slice', ...
      'nbits', num2str(bank_bits), 'mode', 'Lower Bit Location + Width', ...
      'bit0', num2str(a_row_bits), 'base0', 'LSB of Input', ...
      'Position', [xpos-slice_w/2 ypos_tmp-slice_d/2 xpos+slice_w/2 ypos_tmp+slice_d/2]);
    add_line(blk, raw_a, 'amsbs_slice/1');
    ypos_tmp = ypos_tmp + yinc + slice_d/2;
  end %if banks
  ypos_tmp  = ypos_tmp + yinc + bus_expand_d*replication; %addra

  ypos_tmp  = ypos_tmp + yinc + bus_expand_d*ctiv; %dina

  ypos_tmp = ypos_tmp + bus_expand_d*replication/2;
  reuse_block(blk, 'wea_slice', 'xbsIndex_r4/Slice', ...
    'nbits', '1', 'boolean_output', 'on', 'mode', 'Upper Bit Location + Width', ...
    'bit1', '0', 'base1', 'MSB of Input', ...
    'Position', [xpos-slice_w/2 ypos_tmp-slice_d/2 xpos+slice_w/2 ypos_tmp+slice_d/2]);
  ypos_tmp = ypos_tmp + yinc + bus_expand_d*replication/2;
  add_line(blk, 'wea/1', 'wea_slice/1');

  if strcmp(mem_type, 'Block RAM'),
    ypos_tmp  = ypos_tmp + yinc + bus_expand_d*ctiv; %dinb
    ypos_tmp = ypos_tmp + bus_expand_d*replication/2;
    reuse_block(blk, 'web_slice', 'xbsIndex_r4/Slice', ...
      'nbits', '1', 'boolean_output', 'on', 'mode', 'Upper Bit Location + Width', ...
      'bit1', '0', 'base1', 'MSB of Input', ...
      'Position', [xpos-slice_w/2 ypos_tmp-slice_d/2 xpos+slice_w/2 ypos_tmp+slice_d/2]);
    add_line(blk, 'web/1', 'web_slice/1');
    ypos_tmp = ypos_tmp + yinc + bus_expand_d*replication/2;
  end %if

  if strcmp(async_a, 'on'),
    ypos_tmp = ypos_tmp + bus_expand_d*replication/2;
    reuse_block(blk, 'ena_slice', 'xbsIndex_r4/Slice', ...
      'nbits', '1', 'boolean_output', 'on', 'mode', 'Upper Bit Location + Width', ...
      'bit1', '0', 'base1', 'MSB of Input', ...
      'Position', [xpos-slice_w/2 ypos_tmp-slice_d/2 xpos+slice_w/2 ypos_tmp+slice_d/2]);
    add_line(blk, 'ena/1', 'ena_slice/1');
    ypos_tmp = ypos_tmp + yinc + bus_expand_d*replication/2;
  end %if

  if strcmp(async_b, 'on'),
    ypos_tmp = ypos_tmp + bus_expand_d*replication/2;
    reuse_block(blk, 'enb_slice', 'xbsIndex_r4/Slice', ...
      'nbits', '1', 'boolean_output', 'on', 'mode', 'Upper Bit Location + Width', ...
      'bit1', '0', 'base1', 'MSB of Input', ...
      'Position', [xpos-slice_w/2 ypos_tmp-slice_d/2 xpos+slice_w/2 ypos_tmp+slice_d/2]);
    add_line(blk, 'enb/1', 'enb_slice/1');
    ypos_tmp = ypos_tmp + yinc + bus_expand_d*replication/2;
  end %if
  xpos = xpos + slice_w/2 + xinc;
  
  % Local row addresses and bank selectors follow the same address pipeline.
  ypos_tmp = ypos + yinc + del_d + yinc + slice_d;
  addrb_source = local_address(blk, 'b', raw_b, b_row_bits, b_phys_bits, xpos, ypos_tmp);
  ypos_tmp = ypos_tmp + 2*yinc + slice_d + bus_expand_d*replication;
  addra_source = local_address(blk, 'a', raw_a, a_row_bits, a_phys_bits, xpos, ypos_tmp);

  wea_source = 'wea_slice/1'; web_source = 'web_slice/1';
  ena_source = 'ena_slice/1'; enb_source = 'enb_slice/1';
  if banks > 1,
    reuse_block(blk, 'bank_a', 'xbsIndex_r4/Delay', ...
      'latency', num2str(addra_latency), 'reg_retiming', 'on', ...
      'Position', [xpos-20 ypos+80 xpos+20 ypos+100]);
    reuse_block(blk, 'bank_b', 'xbsIndex_r4/Delay', ...
      'latency', num2str(addrb_latency), 'reg_retiming', 'on', ...
      'Position', [xpos-20 ypos+40 xpos+20 ypos+60]);
    add_line(blk, 'amsbs_slice/1', 'bank_a/1');
    add_line(blk, 'bmsbs_slice/1', 'bank_b/1');
  end

  % Compare the full address before the bank and row slices discard bits.
  % Route the accepted range to every write group and the port read token.
  % Give each relay tree its own column above the bank grid.
  relay_x = 4800;
  relay_pitch = 600;
  in_range_a = address_in_range(blk, 'a', raw_a, riv, addra_latency, xpos, ypos+160);
  check_sync_a = padded && strcmp(async_a, 'off');
  check_sync_b = padded && strcmp(async_b, 'off');
  write_groups = banks*replication;
  range_a = fanout_sources(blk, 'range_a', in_range_a, ...
    write_groups + strcmp(async_a, 'on') + check_sync_a, relay_x, ypos);
  if write_b || strcmp(async_b, 'on') || check_sync_b,
    in_range_b = address_in_range(blk, 'b', raw_b, riv/ratio, addrb_latency, xpos, ypos+220);
    range_b = {in_range_b};
    if write_b,
      range_b = fanout_sources(blk, 'range_b', in_range_b, ...
        write_groups + strcmp(async_b, 'on') + check_sync_b, relay_x+relay_pitch, ypos);
    end
  end

  % Retain a simulation error on synchronous reads when a physical
  % primitive also has to cover padding or an asynchronous peer's bubbles.
  if check_sync_a, assert_sync_address(blk, 'a', range_a{end}, xpos+120, ypos+160); end
  if check_sync_b, assert_sync_address(blk, 'b', range_b{end}, xpos+120, ypos+220); end

  % Route every bank-wide input through bounded groups before its bank-local
  % address, data and strobe registers. All relay stages are combinational.
  addra_banks = fanout_sources(blk, 'addr_a', addra_source, banks, relay_x+2*relay_pitch, ypos);
  addrb_banks = fanout_sources(blk, 'addr_b', addrb_source, banks, relay_x+3*relay_pitch, ypos);
  data_a_in = 'dina/1';
  if permute_a,
    data_a_in = transpose_wide_data(blk, 'pack_a', data_a_in, ...
      repmat(outputWidth(:)*ratio, 1, lane_count), 1800, ypos);
  end
  dina_banks = fanout_sources(blk, 'din_a', data_a_in, banks, relay_x+4*relay_pitch, ypos);
  wea_banks = fanout_sources(blk, 'we_a', wea_source, banks, relay_x+5*relay_pitch, ypos);
  if write_b,
    data_b_in = 'dinb/1';
    if permute_b,
      data_b_in = transpose_wide_data(blk, 'pack_b', data_b_in, ...
        repmat(outputWidth(:), 1, ratio), 1800, ypos);
    end
    dinb_banks = fanout_sources(blk, 'din_b', data_b_in, banks, relay_x+6*relay_pitch, ypos);
    web_banks = fanout_sources(blk, 'we_b', web_source, banks, relay_x+7*relay_pitch, ypos);
  end
  if strcmp(async_a, 'on'),
    ena_banks = fanout_sources(blk, 'en_a', ena_source, banks+1, relay_x+8*relay_pitch, ypos);
  end
  enb_banks = {enb_source}; % Distributed B has only the read-valid destination.
  if write_b && strcmp(async_b, 'on'),
    enb_banks = fanout_sources(blk, 'en_b', enb_source, banks+1, relay_x+9*relay_pitch, ypos);
  end
  if banks > 1,
    % Each write group gets its own bank comparison. Share the selector
    % tree between those comparisons and the read selector delay.
    destinations = 1 + write_groups;
    select_a = fanout_sources(blk, 'bank_a', 'bank_a/1', destinations, relay_x+10*relay_pitch, ypos);
    if write_b,
      select_b = fanout_sources(blk, 'bank_b', 'bank_b/1', destinations, relay_x+11*relay_pitch, ypos);
    else
      select_b = {'bank_b/1'};
    end
  end

  xpos = xpos + xinc + bus_expand_w/2;

  %%%%%%%%%%%%%%%%%%%%
  % replicate inputs %
  %%%%%%%%%%%%%%%%%%%%

  xpos = xpos + xinc + slice_w/2;
  xpos = xpos + rep_w/2;
  rep_x = xpos;
  for bank_index = 0:banks-1,
    [dx, dy] = layout_offset(bank_index, bank_rows_per_column, bank_width, bank_height);
    xpos = rep_x + dx;
    ypos_tmp = bank_top + dy;
    
    % replicate addrb
    ypos_tmp  = ypos_tmp + bus_expand_d*replication/2;
    reuse_block(blk, ['rep_addrb', num2str(bank_index)], 'casper_library_bus/bus_replicate', ...
      'replication', num2str(replication), 'csp_latency', num2str(addrb_latency), 'misc', 'off', ...
      'implementation', addrb_implementation, ...
      'Position', [xpos-rep_w/2 ypos_tmp-rep_d/2 xpos+rep_w/2 ypos_tmp+rep_d/2]);
    add_line(blk, addrb_banks{bank_index+1}, ['rep_addrb', num2str(bank_index), '/1']);
    ypos_tmp  = ypos_tmp + yinc + bus_expand_d*replication/2;

    % space for a lsbs slice
    ypos_tmp = ypos_tmp + yinc + slice_d;    

    % replicate addra
    ypos_tmp  = ypos_tmp + bus_expand_d*replication/2;
    reuse_block(blk, ['rep_addra',num2str(bank_index)], 'casper_library_bus/bus_replicate', ...
      'replication', num2str(replication), 'csp_latency', num2str(addra_latency), 'misc', 'off', ...
      'implementation', addra_implementation, ...
      'Position', [xpos-rep_w/2 ypos_tmp-rep_d/2 xpos+rep_w/2 ypos_tmp+rep_d/2]);
    add_line(blk, addra_banks{bank_index+1}, ['rep_addra',num2str(bank_index),'/1']);
    ypos_tmp  = ypos_tmp + yinc + bus_expand_d*replication/2;

    % delay dina
    if strcmp(dina_implementation, 'core'), reg_retiming = 'off';
    else, reg_retiming = 'on';
    end
	  
    if strcmp(dina_register, 'on'), latency = fan_latency;
    else, latency = 0;
    end
    ypos_tmp  = ypos_tmp + bus_expand_d*ctiv/2;
    reuse_block(blk, ['ddina',num2str(bank_index)], 'xbsIndex_r4/Delay', ...
      'latency', num2str(latency), 'reg_retiming', reg_retiming, ...
      'Position', [xpos-del_w/2 ypos_tmp-del_d/2 xpos+del_w/2 ypos_tmp+del_d/2]);
    add_line(blk, dina_banks{bank_index+1}, ['ddina', num2str(bank_index), '/1']);
    ypos_tmp  = ypos_tmp + bus_expand_d*ctiv/2 + yinc;

    % replicate wea
    if strcmp(wea_register, 'on'), latency = fan_latency;
    else, latency = 0;
    end
    ypos_tmp  = ypos_tmp + bus_expand_d*replication/2;
    reuse_block(blk, ['rep_wea', num2str(bank_index)], 'casper_library_bus/bus_replicate', ...
      'replication', num2str(replication), 'csp_latency', num2str(latency), 'misc', 'off', ... 
      'implementation', wea_implementation, ...
      'Position', [xpos-rep_w/2 ypos_tmp-rep_d/2 xpos+rep_w/2 ypos_tmp+rep_d/2]);
    add_line(blk, wea_banks{bank_index+1}, ['rep_wea', num2str(bank_index), '/1']);
    ypos_tmp  = ypos_tmp + yinc + bus_expand_d*replication/2;

    if strcmp(mem_type, 'Block RAM'),
      % delay dinb
      if strcmp(dinb_implementation, 'core'), reg_retiming = 'off';
      else, reg_retiming = 'on';
      end

      if strcmp(dinb_register, 'on'), latency = fan_latency;
      else, latency = 0;
      end

      ypos_tmp  = ypos_tmp + bus_expand_d*ctiv/2;
      reuse_block(blk, ['ddinb',num2str(bank_index)], 'xbsIndex_r4/Delay', ...
        'latency', num2str(latency), 'reg_retiming', reg_retiming, ...
        'Position', [xpos-del_w/2 ypos_tmp-del_d/2 xpos+del_w/2 ypos_tmp+del_d/2]);
      add_line(blk, dinb_banks{bank_index+1}, ['ddinb',num2str(bank_index),'/1']);
      ypos_tmp  = ypos_tmp + bus_expand_d*ctiv/2 + yinc;
	  
      % replicate web
      if strcmp(web_register, 'on'), latency = fan_latency;
      else, latency = 0;
      end
      ypos_tmp  = ypos_tmp + bus_expand_d*replication/2;
      reuse_block(blk, ['rep_web', num2str(bank_index)], 'casper_library_bus/bus_replicate', ...
        'replication', num2str(replication), 'csp_latency', num2str(latency), 'misc', 'off', ... 
        'implementation', web_implementation, ...
        'Position', [xpos-rep_w/2 ypos_tmp-rep_d/2 xpos+rep_w/2 ypos_tmp+rep_d/2]);
      ypos_tmp  = ypos_tmp + yinc + bus_expand_d*replication/2;
      add_line(blk, web_banks{bank_index+1}, ['rep_web', num2str(bank_index), '/1']);
    end %if

    if strcmp(async_a, 'on'),
      % replicate ena
      ypos_tmp  = ypos_tmp + bus_expand_d*replication/2;
      reuse_block(blk, ['rep_ena', num2str(bank_index)], 'casper_library_bus/bus_replicate', ...
        'replication', num2str(replication), 'csp_latency', num2str(ena_latency), 'misc', 'off', ...
        'implementation', ena_implementation, ...
        'Position', [xpos-rep_w/2 ypos_tmp-rep_d/2 xpos+rep_w/2 ypos_tmp+rep_d/2]);
      add_line(blk, ena_banks{bank_index+1}, ['rep_ena', num2str(bank_index), '/1']);
      ypos_tmp  = ypos_tmp + yinc + bus_expand_d*replication/2;
    end

    if strcmp(async_b, 'on') && strcmp(mem_type, 'Block RAM'),
      % replicate enb
      ypos_tmp  = ypos_tmp + bus_expand_d*replication/2;
      reuse_block(blk, ['rep_enb', num2str(bank_index)], 'casper_library_bus/bus_replicate', ...
        'replication', num2str(replication), 'csp_latency', num2str(enb_latency), 'misc', 'off', ...
        'implementation', enb_implementation, ...
        'Position', [xpos-rep_w/2 ypos_tmp-rep_d/2 xpos+rep_w/2 ypos_tmp+rep_d/2]);
      add_line(blk, enb_banks{bank_index+1}, ['rep_enb', num2str(bank_index), '/1']);
      ypos_tmp  = ypos_tmp + yinc + bus_expand_d*replication/2;
    end 

  end % for bank_index   

  xpos = rep_x + xinc + rep_w/2;

  %%%%%%%%%%%%%%%%
  % debus inputs %
  %%%%%%%%%%%%%%%%
	  
  expand_x = xpos + bus_expand_w/2;
  for bank_index = 0:banks-1,
    [dx, dy] = layout_offset(bank_index, bank_rows_per_column, bank_width, bank_height);
    xpos = expand_x + dx;
    ypos_tmp = bank_top + dy;
 
    % debus addrb
    ypos_tmp  = ypos_tmp + bus_expand_d*replication/2;
    reuse_block(blk, ['debus_addrb',num2str(bank_index)], 'casper_library_flow_control/bus_expand', ...
      'mode', 'divisions of equal size', 'outputNum', num2str(replication), ...
      'outputWidth', mat2str(repmat(b_phys_bits, 1, replication)), ...
      'outputBinaryPt', mat2str(zeros(1, replication)), ...
      'outputArithmeticType', mat2str(zeros(1, replication)), 'show_format', 'on', 'outputToWorkspace', 'off', ...
      'variablePrefix', '', 'outputToModelAsWell', 'on', ...
      'Position', [xpos-bus_expand_w/2 ypos_tmp-bus_expand_d*replication/2 xpos+bus_expand_w/2 ypos_tmp+bus_expand_d*replication/2]);
    ypos_tmp  = ypos_tmp + bus_expand_d*replication/2 + yinc;
    add_line(blk, ['rep_addrb',num2str(bank_index),'/1'], ['debus_addrb',num2str(bank_index),'/1']);

    ypos_tmp  = ypos_tmp + yinc + slice_d; %a msbs
   
    % debus addra
    ypos_tmp  = ypos_tmp + bus_expand_d*replication/2;
    reuse_block(blk, ['debus_addra', num2str(bank_index)], 'casper_library_flow_control/bus_expand', ...
      'mode', 'divisions of equal size', 'outputNum', num2str(replication), ...
      'outputWidth', mat2str(repmat(a_phys_bits, 1, replication)), ...
      'outputBinaryPt', mat2str(zeros(1, replication)), ...
      'outputArithmeticType', mat2str(zeros(1,replication)), 'show_format', 'on', 'outputToWorkspace', 'off', ...
      'variablePrefix', '', 'outputToModelAsWell', 'on', ...
      'Position', [xpos-bus_expand_w/2 ypos_tmp-bus_expand_d*replication/2 xpos+bus_expand_w/2 ypos_tmp+bus_expand_d*replication/2]);
    ypos_tmp  = ypos_tmp + yinc + bus_expand_d*replication/2;
    add_line(blk, ['rep_addra',num2str(bank_index),'/1'], ['debus_addra',num2str(bank_index),'/1']);
	  
    % debus dina
    ypos_tmp        = ypos_tmp + bus_expand_d*ctiv/2;
    reuse_block(blk, ['debus_dina',num2str(bank_index)], 'casper_library_flow_control/bus_expand', ...
      'mode', 'divisions of arbitrary size', ...
      'outputWidth', mat2str(outputWidth), 'outputBinaryPt', mat2str(zeros(1, ctiv)), ...
      'outputArithmeticType', mat2str(zeros(1,ctiv)), 'show_format', 'on', 'outputToWorkspace', 'off', ...
      'variablePrefix', '', 'outputToModelAsWell', 'on', ...
      'Position', [xpos-bus_expand_w/2 ypos_tmp-bus_expand_d*ctiv/2 xpos+bus_expand_w/2 ypos_tmp+bus_expand_d*ctiv/2]);
    ypos_tmp  = ypos_tmp + bus_expand_d*ctiv/2 + yinc;
    add_line(blk, ['ddina',num2str(bank_index),'/1'], ['debus_dina',num2str(bank_index),'/1']);
    
    % debus wea
    ypos_tmp  = ypos_tmp + bus_expand_d*replication/2;
    reuse_block(blk, ['debus_wea', num2str(bank_index)], 'casper_library_flow_control/bus_expand', ...
      'mode', 'divisions of equal size', 'outputNum', num2str(replication), ...
      'outputWidth', mat2str(ones(1, replication)), ...
      'outputBinaryPt', mat2str(zeros(1, replication)), ...
      'outputArithmeticType', mat2str(repmat(2, 1, replication)), 'show_format', 'on', 'outputToWorkspace', 'off', ...
      'variablePrefix', '', 'outputToModelAsWell', 'on', ...
      'Position', [xpos-bus_expand_w/2 ypos_tmp-bus_expand_d*replication/2 xpos+bus_expand_w/2 ypos_tmp+bus_expand_d*replication/2]);
    ypos_tmp  = ypos_tmp + bus_expand_d*replication/2 + yinc;
    add_line(blk, ['rep_wea',num2str(bank_index),'/1'], ['debus_wea',num2str(bank_index),'/1']);
   
    %space for addrb slice
%    ypos_tmp  = ypos_tmp + yinc + slice_d;
     
    if strcmp(mem_type, 'Block RAM'),
      % debus dinb
      ypos_tmp        = ypos_tmp + bus_expand_d*ctiv/2;
      reuse_block(blk, ['debus_dinb',num2str(bank_index)], 'casper_library_flow_control/bus_expand', ...
        'mode', 'divisions of arbitrary size', ...
        'outputWidth', mat2str(outputWidth*ratio), 'outputBinaryPt', mat2str(zeros(1, ctiv)), ...
        'outputArithmeticType', mat2str(zeros(1,ctiv)), 'show_format', 'on', 'outputToWorkspace', 'off', ...
        'variablePrefix', '', 'outputToModelAsWell', 'on', ...
        'Position', [xpos-bus_expand_w/2 ypos_tmp-bus_expand_d*ctiv/2 xpos+bus_expand_w/2 ypos_tmp+bus_expand_d*ctiv/2]);
      ypos_tmp  = ypos_tmp + bus_expand_d*ctiv/2 + yinc;
      add_line(blk, ['ddinb',num2str(bank_index),'/1'], ['debus_dinb', num2str(bank_index),'/1']);
    
      % debus web
      ypos_tmp  = ypos_tmp + bus_expand_d*replication/2;
      reuse_block(blk, ['debus_web',num2str(bank_index)], 'casper_library_flow_control/bus_expand', ...
        'mode', 'divisions of equal size', 'outputNum', num2str(replication), ...
        'outputWidth', mat2str(ones(1, replication)), 'outputBinaryPt', mat2str(zeros(1, replication)), ...
        'outputArithmeticType', mat2str(repmat(2,1,replication)), ...
        'show_format', 'on', 'outputToWorkspace', 'off', 'variablePrefix', '', 'outputToModelAsWell', 'on', ...
        'Position', [xpos-bus_expand_w/2 ypos_tmp-bus_expand_d*replication/2 xpos+bus_expand_w/2 ypos_tmp+bus_expand_d*replication/2]);
      ypos_tmp  = ypos_tmp + bus_expand_d*replication/2 + yinc;
      add_line(blk, ['rep_web', num2str(bank_index), '/1'], ['debus_web',num2str(bank_index),'/1']);
    end %if mem_type
    
    if strcmp(async_a, 'on'),
      % debus ena 
      ypos_tmp  = ypos_tmp + bus_expand_d*replication/2;
      reuse_block(blk, ['debus_ena', num2str(bank_index)], 'casper_library_flow_control/bus_expand', ...
        'mode', 'divisions of equal size', 'outputNum', num2str(replication), ...
        'outputWidth', mat2str(ones(1, replication)), 'outputBinaryPt', mat2str(zeros(1, replication)), ...
        'outputArithmeticType', mat2str(repmat(2,1,replication)), ...
        'show_format', 'on', 'outputToWorkspace', 'off', 'variablePrefix', '', 'outputToModelAsWell', 'on', ...
        'Position', [xpos-bus_expand_w/2 ypos_tmp-bus_expand_d*replication/2 xpos+bus_expand_w/2 ypos_tmp+bus_expand_d*replication/2]);
      ypos_tmp  = ypos_tmp + bus_expand_d*replication/2 + yinc;
      add_line(blk, ['rep_ena', num2str(bank_index), '/1'], ['debus_ena', num2str(bank_index), '/1']);
    end 
    
    if strcmp(async_b, 'on') && strcmp(mem_type, 'Block RAM'),
      % debus enb 
      ypos_tmp  = ypos_tmp + bus_expand_d*replication/2;
      reuse_block(blk, ['debus_enb', num2str(bank_index)], 'casper_library_flow_control/bus_expand', ...
        'mode', 'divisions of equal size', 'outputNum', num2str(replication), ...
        'outputWidth', mat2str(ones(1, replication)), 'outputBinaryPt', mat2str(zeros(1, replication)), ...
        'outputArithmeticType', mat2str(repmat(2,1,replication)), ...
        'show_format', 'on', 'outputToWorkspace', 'off', 'variablePrefix', '', 'outputToModelAsWell', 'on', ...
        'Position', [xpos-bus_expand_w/2 ypos_tmp-bus_expand_d*replication/2 xpos+bus_expand_w/2 ypos_tmp+bus_expand_d*replication/2]);
      ypos_tmp  = ypos_tmp + bus_expand_d*replication/2 + yinc;
      add_line(blk, ['rep_enb', num2str(bank_index), '/1'], ['debus_enb', num2str(bank_index), '/1']);
    end 
  
  end %for bank_index
  xpos = expand_x;
  if strcmp(misc, 'on'),
    % The shared tag tracks both reads when their address delays agree.
    % For unequal delays retain the legacy timing of the fan_latency path.
    misc_latency = fan_latency;
    if addra_latency == addrb_latency,
      misc_latency = addra_latency;
    end
    % delay misc
    ypos_tmp = ypos + del_d/2;
    reuse_block(blk, 'dmisc0', 'xbsIndex_r4/Delay', ...
      'latency', num2str(misc_latency), 'reg_retiming', 'on', ...
      'Position', [xpos-del_w/2 ypos_tmp-del_d/2 xpos+del_w/2 ypos_tmp+del_d/2]);
    add_line(blk, 'misci/1', 'dmisc0/1');
  end
  
  xpos = xpos + xinc + bus_expand_w/2;
    
  %%%%%%%%%%%%%%
  % bram layer %
  %%%%%%%%%%%%%%

  xpos      = xpos + xinc + bram_w/2;
  ypos_tmp  = ypos;

  if strcmp(misc, 'on'),
    ypos_tmp = ypos_tmp + del_d/2;
    reuse_block(blk, 'dmisc1', 'xbsIndex_r4/Delay', ...
      'latency', num2str(bram_latency), 'reg_retiming', 'on', ...
      'Position', [xpos-del_w/2 ypos_tmp-del_d/2 xpos+del_w/2 ypos_tmp+del_d/2]);
    ypos_tmp = ypos_tmp + yinc + del_d/2;
    add_line(blk, 'dmisc0/1', 'dmisc1/1');
  end %if

  ram_x = xpos;
  for bank_index = 0:banks-1,
    [dx, dy] = layout_offset(bank_index, bank_rows_per_column, bank_width, bank_height);
    xpos = ram_x + dx;
    ram_y = bank_top + dy + 12;
    first_row = bank_index * maxa + 1;
    last_row = min(first_row + bank_depth - 1, riv);
    selectors_a = {}; selectors_b = {};
    group_indices = bank_index*replication + (1:replication);
    if banks > 1,
      selectors_a = select_a(group_indices+1);
      if write_b, selectors_b = select_b(group_indices+1); end
    end
    writes_a = bank_write_controls(blk, 'a', bank_index, bank_bits, selectors_a, ...
      range_a(group_indices), async_a, xpos, ram_y, tile_rows, tile_pitch, stride);
    if write_b,
      writes_b = bank_write_controls(blk, 'b', bank_index, bank_bits, selectors_b, ...
        range_b(group_indices), async_b, xpos, ram_y+24, tile_rows, tile_pitch, stride);
    end
    for bram_index = 1:ctiv,

      % bram self
    
      % because the string version of the initVector could be too long (Matlab has upper limits on the length of strings), 
      % we save the values in the UserData parameter of the dual port ram block (available on all Simulink blocks it seems)
      % and then reference that value from the mask
    
      initVector = zeros(1, bank_depth);
      initVector(1:last_row-first_row+1) = translated_init_vecs(first_row:last_row, bram_index)';
      UserData = struct('initVector', double(initVector));
  
      if strcmp(bram_optimization, 'Speed'), optimize = 'Speed';
      else, optimize = 'Area';
      end
  
      [tile_dx, tile_dy] = layout_offset(bram_index-1, tile_rows, tile_pitch, stride);
      x = xpos + tile_dx;
      y = ram_y + tile_dy;
      bram_name = ['bram',num2str(bank_index),'_',num2str(bram_index-1)];
      reuse_block(blk, bram_name, 'xbsIndex_r4/Dual Port RAM', ...
        'UserData', UserData, 'UserDataPersistent', 'on', ...
        'depth', num2str(bank_depth), 'initVector', ['zeros( 1, ',num2str(bank_depth),')'], ...
        'write_mode_A', 'Read Before Write', 'write_mode_B', 'Read Before Write', ...
        'en_a', 'off', 'en_b', 'off', 'optimize', optimize, ...
        'distributed_mem', mem_type, 'latency', num2str(bram_latency), ...
        'Position', [x-bram_w/2 y x+bram_w/2 y+bram_d]);
    
      % overwrite initVector with reference to UserData parameter
      set_param([blk,'/',bram_name], 'initVector', 'getfield(get_param(gcb, ''UserData''), ''initVector'')');
    
      % bram connections to replication and debus blocks
      rep_index = mod(bram_index-1, replication) + 1; %replicated index to use
      add_line(blk, ['debus_addra', num2str(bank_index), '/', num2str(rep_index)], [bram_name, '/1']);
      add_line(blk, ['debus_dina', num2str(bank_index), '/', num2str(bram_index)], [bram_name, '/2']);
      add_line(blk, writes_a{rep_index}, [bram_name, '/3']);
      add_line(blk, ['debus_addrb', num2str(bank_index), '/', num2str(rep_index)], [bram_name, '/4']);

      if write_b,
        add_line(blk, ['debus_dinb', num2str(bank_index), '/', num2str(bram_index)], [bram_name, '/5']);
        add_line(blk, writes_b{rep_index}, [bram_name, '/6']);
      end
    end %for 
  end %for bank_index
  xpos = ram_x;
   
  % Form one read token per port, at the phase seen by the RAM.
  if strcmp(async_a, 'on'),
    port_valid(blk, 'a', ena_banks{end}, range_a{end}, ...
      ena_latency, bram_latency, xpos, ypos+40);
  end
  if strcmp(async_b, 'on'),
    port_valid(blk, 'b', enb_banks{end}, range_b{end}, ...
      enb_latency, bram_latency, xpos, ypos+70);
  end

  xpos = xpos + xinc + bram_w/2;
    
  %%%%%%%%%%%%%%%%%%%%%%%%%%
  % recombine bram outputs %
  %%%%%%%%%%%%%%%%%%%%%%%%%%
    
  xpos      = xpos + bus_create_w/2;

  ypos_tmp  = ypos + del_d + yinc; %misc 
  ypos_tmp  = ypos_tmp + slice_d/2; %b msbs

  % The bank is already delayed by its port's address register.
  % Carry it through the same read latency as the bank data.
  if banks > 1,
    reuse_block(blk, 'dbmsbs', 'xbsIndex_r4/Delay', ...
      'latency', num2str(bram_latency), 'reg_retiming', 'on', ...
      'Position', [xpos-del_w/2 ypos_tmp-del_d/2 xpos+del_w/2 ypos_tmp+del_d/2]);
    add_line(blk, select_b{1}, 'dbmsbs/1');
  end %if
  ypos_tmp  = ypos_tmp + yinc + slice_d/2; %b msbs
  ypos_tmp  = ypos_tmp + yinc + bus_expand_d*replication; %b lsbs
  ypos_tmp  = ypos_tmp + slice_d/2; %a msbs

  % delay msbs
  if banks > 1,
    reuse_block(blk, 'damsbs', 'xbsIndex_r4/Delay', ...
      'latency', num2str(bram_latency), 'reg_retiming', 'on', ...
      'Position', [xpos-del_w/2 ypos_tmp-del_d/2 xpos+del_w/2 ypos_tmp+del_d/2]);
    add_line(blk, select_a{1}, 'damsbs/1');
  end %if
  ypos_tmp  = ypos_tmp + yinc + slice_d/2; %a msbs

  create_x = xpos;
  for bank_index = 0:banks-1,
    [dx, dy] = layout_offset(bank_index, bank_rows_per_column, bank_width, bank_height);
    xpos = create_x + dx + tile_span;
    ypos_tmp = bank_top + dy;
 
    ypos_tmp = ypos_tmp + bus_create_d*ctiv/2; 
    reuse_block(blk, ['A_bussify',num2str(bank_index)], 'casper_library_flow_control/bus_create', ...
      'inputNum', num2str(ctiv), ...
      'Position', [xpos-bus_create_w/2 ypos_tmp-bus_create_d*ctiv/2 xpos+bus_create_w/2 ypos_tmp+bus_create_d*ctiv/2]);
    ypos_tmp = ypos_tmp + yinc + bus_create_d*ctiv/2; 
    
    ypos_tmp = ypos_tmp + bus_create_d*ctiv/2; 
    reuse_block(blk, ['B_bussify',num2str(bank_index)], 'casper_library_flow_control/bus_create', ...
      'inputNum', num2str(ctiv), ...
      'Position', [xpos-bus_create_w/2 ypos_tmp-bus_create_d*ctiv/2 xpos+bus_create_w/2 ypos_tmp+bus_create_d*ctiv/2]);
    ypos_tmp = ypos_tmp + yinc + bus_create_d*ctiv/2; 
    
    for index = 1:ctiv,
      add_line(blk, ['bram',num2str(bank_index),'_',num2str(index-1),'/1'], ['A_bussify',num2str(bank_index),'/',num2str(index)]); 
      add_line(blk, ['bram',num2str(bank_index),'_',num2str(index-1),'/2'], ['B_bussify',num2str(bank_index),'/',num2str(index)]); 
    end %for
   
  end %for bank_index    
  xpos = create_x + xinc + bus_create_w/2;

  %%%%%%%
  % mux %
  %%%%%%%
  
  data_a = 'A_bussify0/1'; data_b = 'B_bussify0/1';
  if banks > 1,
    data_a = bank_read_mux(blk, 'A', banks, bank_bits, total_bits, 'damsbs/1', xpos, ypos);
    data_b = bank_read_mux(blk, 'B', banks, bank_bits, total_bits*ratio, 'dbmsbs/1', xpos+500, ypos);
    xpos = xpos + 500 + 100*ceil(bank_bits/4);
  end
  if permute_a,
    data_a = transpose_wide_data(blk, 'unpack_a', data_a, ...
      repmat(outputWidth*ratio, lane_count, 1), 3200, ypos);
    xpos = 4500;
  elseif permute_b,
    data_b = transpose_wide_data(blk, 'unpack_b', data_b, ...
      repmat(outputWidth, ratio, 1), 3200, ypos);
    xpos = 4500;
  end

  %%%%%%%%%%%%%%%%
  % output ports %
  %%%%%%%%%%%%%%%%

  xpos      = xpos + port_w/2;
  ypos_tmp = ypos + yinc + del_w + yinc + slice_w; 
 
  reuse_block(blk, 'A', 'built-in/outport', ...
    'Port', '1', 'Position', [xpos-port_w/2 ypos_tmp-port_d/2 xpos+port_w/2 ypos_tmp+port_d/2]);
  ypos_tmp = ypos_tmp + yinc;
  add_line(blk, data_a, 'A/1');

  reuse_block(blk, 'B', 'built-in/outport', ...
    'Port', '2', 'Position', [xpos-port_w/2 ypos_tmp-port_d/2 xpos+port_w/2 ypos_tmp+port_d/2]);
  ypos_tmp = ypos_tmp + yinc;
  add_line(blk, data_b, 'B/1');
  
  port_index = 3;
  if strcmp(async_a, 'on'),
    ypos_tmp  = ypos_tmp + port_d/2;
    reuse_block(blk, 'dvalida', 'built-in/outport', ...
      'Port', num2str(port_index), 'Position', [xpos-port_w/2 ypos_tmp-port_d/2 xpos+port_w/2 ypos_tmp+port_d/2]);
    ypos_tmp = ypos_tmp + yinc + port_d/2;  
    port_index = port_index + 1;
    add_line(blk, 'dena/1', 'dvalida/1');
  end
  
  if strcmp(async_b, 'on'),
    ypos_tmp  = ypos_tmp + port_d/2;
    reuse_block(blk, 'dvalidb', 'built-in/outport', ...
      'Port', num2str(port_index), 'Position', [xpos-port_w/2 ypos_tmp-port_d/2 xpos+port_w/2 ypos_tmp+port_d/2]);
    ypos_tmp = ypos_tmp + yinc + port_d/2;  
    port_index = port_index + 1;
    add_line(blk, 'denb/1', 'dvalidb/1');
  end

  if strcmp(misc, 'on'),
    ypos_tmp_old = ypos_tmp; %store the current ypos_tmp to smoothly return to where we were
    ypos_tmp  = ypos + port_d/2;
    reuse_block(blk, 'misco', 'built-in/outport', ...
      'Port', num2str(port_index), ... 
      'Position', [xpos-port_w/2 ypos_tmp-port_d/2 xpos+port_w/2 ypos_tmp+port_d/2]);
    ypos_tmp  = ypos_tmp_old + yinc + port_d;

    add_line(blk, 'dmisc1/1', 'misco/1');
  end

  % When finished drawing blocks and lines, remove all unused blocks.
  clean_blocks(blk);

  save_state(blk, state_args{:});  % Save and back-populate mask parameter values

  clog('exiting bus_dual_port_ram_init', {'trace', log_group});

end %function bus_dual_port_ram_init

function [dx, dy] = layout_offset(index, rows, column_pitch, row_pitch)
  dx = column_pitch*floor(index/rows);
  dy = row_pitch*mod(index, rows);
end

function [order, previous] = saved_b_data_order(blk, varargin)
  % Mask redraws do not supply this option. Persist the choice with the
  % drawing state so a second redraw (or a save/reload) uses the same ABI.
  previous = get_param(blk, 'UserData');
  if ~isstruct(previous), previous = struct(); end
  if ~isfield(previous, 'parameters') || ~isstruct(previous.parameters), previous.parameters = struct(); end
  params = previous.parameters;
  order = 'word';
  if isfield(params, 'b_data_order'),
    order = params.b_data_order;
  elseif (~isfield(params, 'drawing_version') || params.drawing_version < 3) && ...
      isfield(params, 'n_bits') && ~isempty(params.n_bits) && double(params.n_bits(1)) ~= 0 && ...
      isfield(params, 'b_to_a_ratio_bits') && isscalar(params.b_to_a_ratio_bits) && double(params.b_to_a_ratio_bits) ~= 0,
    % update_casper_block transfers the saved parameters to a fresh template.
    % Active asymmetric RAMs predating the word packer wired the tiles directly.
    order = 'tile';
  else
    blocks = get_param(blk, 'Blocks');
    % Old drawings connected the two unequal-width tile buses directly.
    % Fresh/equal-width instances and already transposed drawings use words.
    if all(ismember({'bram0_1', 'debus_dina0', 'debus_dinb0'}, blocks)) && ...
        ~any(ismember({'pack_a', 'pack_b'}, blocks)) && ...
        ~strcmp(get_param([blk, '/debus_dina0'], 'outputWidth'), get_param([blk, '/debus_dinb0'], 'outputWidth')),
      order = 'tile';
    end
  end
  % Keep the last drawing's order available if this redraw fails after
  % removing the blocks that identify a legacy layout.
  previous.parameters.b_data_order = order;
  previous.state = [];
  order = get_var('b_data_order', 'defaults', {'b_data_order', order}, varargin{:});
  if ~any(strcmp(order, {'word', 'tile'})),
    error('b_data_order must be word or tile.');
  end
end

function packed = pack_a_init(words, widths, lanes)
  % A is the wide port. Consume a logical A word from MSB to LSB, one
  % B word per lane, and append each tile's share to its physical A word.
  packed = zeros(size(words), 'uint64');
  source = 1;
  remaining = widths(source);
  for lane = 1:lanes,
    for tile = 1:numel(widths),
      needed = widths(tile)/lanes;
      while needed > 0,
        take = min(needed, remaining);
        remaining = remaining-take;
        part = bitand(bitshift(words(:, source), -remaining), uint64(2^take-1));
        packed(:, tile) = bitor(bitshift(packed(:, tile), take), part);
        needed = needed-take;
        if remaining == 0 && source < numel(widths),
          source = source+1;
          remaining = widths(source);
        end
      end
    end
  end
end

function output = transpose_wide_data(blk, name, input, widths, xpos, ypos)
  % Each column describes an input group in MSB-first order. Transpose the
  % groups while preserving their bits and the row order within each tile.
  % Pack takes whole narrow words to tile-major order. Unpack does the inverse.
  [rows, columns] = size(widths);
  split = [name, '_split'];
  split_b_group(blk, split, input, sum(widths, 1), [xpos ypos xpos+50 ypos+22]);

  parts = cell(1, columns);
  for column = 1:columns,
    parts{column} = [name, '_part_', num2str(column)];
    source = [split, '/', num2str(column)];
    [dx, dy] = layout_offset(column-1, 120, 100, 34);
    x = xpos+100+dx;
    y = ypos+dy;
    split_b_group(blk, parts{column}, source, widths(:, column)', [x y x+50 y+22]);
  end

  output = [name, '/1'];
  reuse_block(blk, name, 'casper_library_flow_control/bus_create', ...
    'inputNum', num2str(rows), 'Position', [xpos+1200 ypos xpos+1250 ypos+22]);
  for row = 1:rows,
    join = [name, '_join_', num2str(row)];
    [dx, dy] = layout_offset(row-1, 120, 100, 34);
    x = xpos+650+dx;
    y = ypos+dy;
    reuse_block(blk, join, 'casper_library_flow_control/bus_create', ...
      'inputNum', num2str(columns), 'Position', [x y x+50 y+22]);
    for column = 1:columns,
      add_line(blk, [parts{column}, '/', num2str(row)], [join, '/', num2str(column)]);
    end
    add_line(blk, [join, '/1'], [name, '/', num2str(row)]);
  end
end

function split_b_group(blk, name, input, widths, position)
  reuse_block(blk, name, 'casper_library_flow_control/bus_expand', ...
    'mode', 'divisions of arbitrary size', 'outputWidth', mat2str(widths), ...
    'outputBinaryPt', '0', 'outputArithmeticType', '0', ...
    'outputToWorkspace', 'off', 'Position', position);
  add_line(blk, input, [name, '/1']);
end

function sources = fanout_sources(blk, name, input, count, xpos, ypos)
  % A zero-cycle relay tree limits direct line branches in the diagram.
  branch_limit = 16;
  if count <= branch_limit,
    sources = repmat({input}, 1, count);
    return;
  end

  groups = ceil(count/branch_limit);
  parents = fanout_sources(blk, [name, '_parent'], input, groups, xpos-40, ypos);
  sources = cell(1, count);
  for group = 1:groups,
    relay = ['fanout_', name, '_', num2str(group)];
    [dx, dy] = layout_offset(group-1, 256, 36, 20);
    x = xpos + dx;
    y = ypos + dy;
    reuse_block(blk, relay, 'xbsIndex_r4/Delay', 'latency', '0', 'reg_retiming', 'on', ...
      'Position', [x-12 y x+12 y+14]);
    add_line(blk, parents{group}, [relay, '/1']);
    first = (group-1)*branch_limit+1;
    last = min(group*branch_limit, count);
    sources(first:last) = repmat({[relay, '/1']}, 1, last-first+1);
  end
end

function writes = bank_write_controls(blk, port, bank, bank_bits, selectors, ranges, async, xpos, ypos, tile_rows, tile_pitch, stride)
  tag = [port, num2str(bank)];
  groups = numel(ranges);
  writes = cell(1, groups);
  for group = 1:groups,
    suffix = ['_', tag, '_', num2str(group)];
    [dx, dy] = layout_offset(group-1, tile_rows, tile_pitch, stride);
    x = xpos + dx;
    y = ypos + dy;
    inputs = {['debus_we', tag, '/', num2str(group)], ranges{group}};
    if ~isempty(selectors),
      inputs{end+1} = compare_address(blk, ['select', suffix], ...
        selectors{group}, bank, bank_bits, 'a=b', x-135, y);
    end
    if strcmp(async, 'on'), inputs{end+1} = ['debus_en', tag, '/', num2str(group)]; end
    % WE, EN and the address controls have passed their own input registers.
    % One qualified write strobe feeds only this group's tiles.
    writes{group} = and_controls(blk, ['write_en', suffix], inputs, x-65, y);
  end
end

function output = bank_read_mux(blk, port, banks, bank_bits, width, selector, xpos, ypos)
  data = cell(1, banks);
  for bank = 1:banks,
    data{bank} = [port, '_bussify', num2str(bank-1), '/1'];
  end

  % Reduce consecutive banks using low selector bits first. Pad only the
  % incomplete group at each stage so an unused bank code reads zero.
  for offset = 0:4:bank_bits-1,
    bits = min(4, bank_bits-offset);
    inputs = 2^bits;
    groups = ceil(numel(data)/inputs);
    padded = inputs*groups-numel(data);
    tag = [port, '_', num2str(offset)];
    select = ['mux_bits_', tag];
    reuse_block(blk, select, 'xbsIndex_r4/Slice', ...
      'nbits', num2str(bits), 'mode', 'Lower Bit Location + Width', ...
      'bit0', num2str(offset), 'base0', 'LSB of Input', ...
      'Position', [xpos-38 ypos-30 xpos-12 ypos-14]);
    add_line(blk, selector, [select, '/1']);
    selects = fanout_sources(blk, ['mux_', tag], [select, '/1'], groups, xpos-20, ypos);
    if padded > 0,
      zero = ['mux_zero_', tag];
      reuse_block(blk, zero, 'xbsIndex_r4/Constant', ...
        'const', '0', 'arith_type', 'Unsigned', 'n_bits', num2str(width), 'bin_pt', '0', ...
        'Position', [xpos-38 ypos-10 xpos-12 ypos+6]);
      data = [data, repmat({[zero, '/1']}, 1, padded)];
    end

    next = cell(1, groups);
    for group = 1:groups,
      mux = ['mux_', tag, '_', num2str(group)];
      [dx, dy] = layout_offset(group-1, 256, 55, 30);
      x = xpos + dx;
      y = ypos + dy;
      reuse_block(blk, mux, 'xbsIndex_r4/Mux', 'inputs', num2str(inputs), 'latency', '0', ...
        'Position', [x y x+40 y+22]);
      add_line(blk, selects{group}, [mux, '/1']);
      for index = 1:inputs,
        add_line(blk, data{(group-1)*inputs+index}, [mux, '/', num2str(index+1)]);
      end
      next{group} = [mux, '/1'];
    end
    data = next;
    xpos = xpos + 100;
  end
  output = data{1};
end

function output = unsigned_address(blk, port, xpos, ypos)
  name = ['unsigned_addr_', port];
  reuse_block(blk, name, 'xbsIndex_r4/Reinterpret', ...
    'force_arith_type', 'on', 'arith_type', 'Unsigned', 'force_bin_pt', 'on', 'bin_pt', '0', ...
    'Position', [xpos-15 ypos-10 xpos+15 ypos+10]);
  output = [name, '/1'];
  add_line(blk, ['addr', port, '/1'], output);
end

function addr_source = local_address(blk, port, input, row_bits, phys_bits, xpos, ypos)
  slice = [port, 'lsbs_slice'];
  addr_source = [slice, '/1'];
  if row_bits == 0,
    reuse_block(blk, ['unused_addr', port], 'built-in/Terminator', ...
      'Position', [xpos-60 ypos-7 xpos-46 ypos+7]);
    add_line(blk, input, ['unused_addr', port, '/1']);
    reuse_block(blk, ['addr_zero_', port], 'xbsIndex_r4/Constant', ...
      'const', '0', 'arith_type', 'Unsigned', 'n_bits', num2str(phys_bits), 'bin_pt', '0', ...
      'Position', [xpos-15 ypos-10 xpos+15 ypos+10]);
    addr_source = ['addr_zero_', port, '/1'];
  else
    reuse_block(blk, slice, 'xbsIndex_r4/Slice', ...
      'nbits', num2str(row_bits), 'mode', 'Lower Bit Location + Width', ...
      'bit0', '0', 'base0', 'LSB of Input', ...
      'Position', [xpos-15 ypos-10 xpos+15 ypos+10]);
    add_line(blk, input, addr_source);
    if phys_bits > row_bits,
      extend = ['addr_extend_', port];
      reuse_block(blk, extend, 'xbsIndex_r4/Convert', ...
        'arith_type', 'Unsigned', 'n_bits', num2str(phys_bits), 'bin_pt', '0', 'latency', '0', ...
        'Position', [xpos+25 ypos-10 xpos+55 ypos+10]);
      add_line(blk, addr_source, [extend, '/1']);
      addr_source = [extend, '/1'];
    end
  end
end

function output = address_in_range(blk, port, input, depth, latency, xpos, ypos)
  width = max(1, ceil(log2(depth)));
  invalid = compare_address(blk, ['invalid_addr_', port], input, ...
    depth-1, width, 'a>b', xpos, ypos);
  % The address registers start at row zero. A zero-initialized invalid
  % flag admits that row even if EN and WE bypass their input registers.
  delayed = ['invalid_addr_d', port];
  reuse_block(blk, delayed, 'xbsIndex_r4/Delay', ...
    'latency', num2str(latency), 'reg_retiming', 'on', ...
    'Position', [xpos+25 ypos-10 xpos+55 ypos+10]);
  add_line(blk, invalid, [delayed, '/1']);
  legal = ['legal_addr_', port];
  reuse_block(blk, legal, 'xbsIndex_r4/Inverter', 'latency', '0', ...
    'Position', [xpos+65 ypos-10 xpos+95 ypos+10]);
  add_line(blk, [delayed, '/1'], [legal, '/1']);
  output = [legal, '/1'];
end

function assert_sync_address(blk, port, legal, xpos, ypos)
  gateway = ['sim_legal_', port];
  check = ['assert_addr_in_range_', port];
  reuse_block(blk, gateway, 'xbsIndex_r4/Gateway Out', 'hdl_port', 'off', ...
    'Position', [xpos ypos-10 xpos+30 ypos+10]);
  reuse_block(blk, check, 'simulink/Model Verification/Assertion', 'StopWhenAssertionFail', 'on', ...
    'Position', [xpos+45 ypos-10 xpos+75 ypos+10]);
  add_line(blk, legal, [gateway, '/1']);
  add_line(blk, [gateway, '/1'], [check, '/1']);
end

function output = compare_address(blk, name, input, value, width, mode, xpos, ypos)
  constant = [name, '_value'];
  reuse_block(blk, constant, 'xbsIndex_r4/Constant', ...
    'const', num2str(value), 'arith_type', 'Unsigned', 'n_bits', num2str(width), 'bin_pt', '0', ...
    'Position', [xpos-45 ypos-8 xpos-25 ypos+8]);
  reuse_block(blk, name, 'xbsIndex_r4/Relational', ...
    'mode', mode, 'latency', '0', 'en', 'off', ...
    'Position', [xpos-15 ypos-10 xpos+15 ypos+10]);
  add_line(blk, input, [name, '/1']);
  add_line(blk, [constant, '/1'], [name, '/2']);
  output = [name, '/1'];
end

function output = and_controls(blk, name, inputs, xpos, ypos)
  reuse_block(blk, name, 'xbsIndex_r4/Logical', ...
    'logical_function', 'AND', 'inputs', num2str(numel(inputs)), 'latency', '0', 'en', 'off', ...
    'Position', [xpos-15 ypos-10 xpos+15 ypos+10]);
  for index = 1:numel(inputs),
    add_line(blk, inputs{index}, [name, '/', num2str(index)]);
  end
  output = [name, '/1'];
end

function port_valid(blk, port, enable, in_range, enable_latency, ram_latency, xpos, ypos)
  registered_en = ['read_en_', port];
  reuse_block(blk, registered_en, 'xbsIndex_r4/Delay', ...
    'latency', num2str(enable_latency), 'reg_retiming', 'on', ...
    'Position', [xpos-135 ypos-10 xpos-105 ypos+10]);
  add_line(blk, enable, [registered_en, '/1']);
  accepted = and_controls(blk, ['accepted_', port], ...
    {[registered_en, '/1'], in_range}, xpos-80, ypos);
  delayed = ['den', port];
  reuse_block(blk, delayed, 'xbsIndex_r4/Delay', ...
    'latency', num2str(ram_latency), 'reg_retiming', 'on', ...
    'Position', [xpos-15 ypos-10 xpos+15 ypos+10]);
  add_line(blk, accepted, [delayed, '/1']);
end
