% Initialize and configure the delay wideband programmable block .
% By Jason + Mekhala, mods by Andrew
%
% delay_wideband_prog_init(blk, varargin)
%
% blk = The block to configure.
% varargin = {'varname', 'value', ...} pairs
% 
% Declare any default values for arguments you might like.

function delay_wideband_prog_init(blk, varargin)

log_group = 'delay_wideband_prog_init_debug';

clog('entering delay_wideband_prog_init', {log_group, 'trace'}); 
defaults = { ...
  'max_delay', 1024, ...
  'n_inputs_bits', 2, ...
  'bram_latency', 2, ...
  'bram_type', 'Dual Port', ...
  'async', 'off', ...
  'block_version', 4};
 
check_mask_type(blk, 'delay_wideband_prog');

% sets the variable needed
max_delay         = get_var('max_delay', 'defaults', defaults, varargin{:});
n_inputs_bits     = get_var('n_inputs_bits', 'defaults', defaults, varargin{:});
bram_latency      = get_var('bram_latency', 'defaults', defaults, varargin{:});
bram_type         = get_var('bram_type', 'defaults', defaults,varargin{:});
async             = get_var('async', 'defaults', defaults,varargin{:});

single_port = strcmp(bram_type, 'Single Port');
asynchronous = strcmp(async, 'on');
if asynchronous && single_port
  error('Delays must be implemented in dual port memories when in asynchronous mode in the delay_wideband_prog block');
end

if islogical(max_delay), max_delay = double(max_delay); end
validateattributes(max_delay, {'numeric'}, {'scalar', 'real', 'finite', 'integer', 'nonnegative', '<=', flintmax}, mfilename, 'max_delay');
exact_bram_timing = 0;
if max_delay > 0
  if islogical(n_inputs_bits), n_inputs_bits = double(n_inputs_bits); end
  validateattributes(n_inputs_bits, {'numeric'}, {'scalar', 'real', 'finite', 'integer', 'nonnegative', '<=', 52}, mfilename, 'n_inputs_bits');
  if islogical(bram_latency), bram_latency = double(bram_latency); end
  validateattributes(bram_latency, {'numeric'}, {'scalar', 'real', 'finite', 'integer', 'positive', '<', flintmax}, mfilename, 'bram_latency');
  n_inputs_bits = double(n_inputs_bits);
  bram_latency = double(bram_latency);
  n_inputs = 2^n_inputs_bits;
  % Division by the power-of-two lane count is exact in the validated range.
  bank_depth = ceil(double(max_delay)/n_inputs);
  [fraction, exponent] = log2(bank_depth);
  ram_bits = exponent - (fraction == 0.5);
  bank_capacity = 2^ram_bits;
  if single_port
    if bram_latency >= bank_capacity - 1
      error(['delay_wideband_prog: rounded Single Port capacity must be at least ' ...
        'BRAM latency + 2 per lane (got %.0f entries per lane for latency %.0f).'], bank_capacity, bram_latency);
    end
    delay_offset = (bram_latency + 1)*n_inputs;
    delay_cap = bank_capacity*n_inputs - delay_offset - 1;
  else
    if ram_bits < 1
      error('delay_wideband_prog: Dual Port Max Delay must exceed one frame (%.0f samples).', n_inputs);
    end
    delay_cap = (bank_capacity - 2)*n_inputs;
  end
  % Include the exact bank geometry and latency in the redraw key.
  exact_bram_timing = [bank_depth bram_latency n_inputs_bits];
end

[cached, state_args] = same_bram_delay_state(blk, exact_bram_timing, 'defaults', defaults, varargin{:});
if cached, return, end
set_param(blk, 'UserData', []);
munge_block(blk, varargin{:});
delete_lines(blk);

if (max_delay == 0),
  clean_blocks(blk);
  save_state(blk, state_args{:});
  clog('exiting delay_wideband_prog_init', {log_group, 'trace'});
  return;
end

% The single-port offset contributes L+1 bank clocks at zero command.
% The barrel, when present, delays the already aligned data and sync together.
% Dual-port banks preserve stock 2^ram_bits depth (no BRAM doubling) and clip
% commands to (2^ram_bits - 2)*N so every lane address stays <= 2^ram_bits - 2
% (no carry wraparound and strict Port A/B address separation).
sync_latency = bram_latency + 1;
latency = sync_latency + single_port;

reuse_block(blk, 'sync', 'built-in/Inport', 'Port', '1', 'Position', [15 218 45 232]);

reuse_block(blk, 'sync_delay', 'xbsIndex_r4/Delay', 'reg_retiming', 'on', ...
  'Position', [705 211 745 239], 'latency', sprintf('%.0f', sync_latency));

reuse_block(blk, 'sync_out', 'built-in/Outport', 'Port', '1', 'Position', [975 158 1005 172]);
add_line(blk, 'sync/1', 'sync_delay/1');

% register delay value
reuse_block(blk, 'delay', 'built-in/Inport', 'Port', '2', 'Position', [15 273 45 287]) ;
reuse_block(blk, 'ld_delay', 'built-in/Inport', 'Port', '3', 'Position', [15 303 45 317]) ;

reuse_block(blk, 'delay_reg', 'xbsIndex_r4/Register', 'Position',[105 266 160 324], 'en', 'on');

add_line(blk, 'delay/1', 'delay_reg/1', 'autorouting', 'on');

add_line(blk, 'ld_delay/1', 'delay_reg/2', 'autorouting', 'on');

%cut address for BRAM from delay
reuse_block(blk, 'bram_rd_addrs', 'xbsIndex_r4/Slice', ...
  'Position', [420 282 450 308], ...
  'mode', 'Lower Bit Location + Width', ...
  'nbits', num2str(ram_bits), ...
  'bit0', num2str(n_inputs_bits), ...
  'base0', 'LSB of Input');
 
if single_port

  % When using single-port BRAMs, a delay offset must be added due to limitations in the delay_bram_prog

  reuse_block(blk, 'delay_offset', 'xbsIndex_r4/Constant', ...
    'Position', [230 333 255 357], ...
    'const', sprintf('%.0f', delay_offset), ...
    'gui_display_data_type', 'Fixed-point', 'arith_type', 'Unsigned', ...
    'n_bits', num2str(ram_bits + n_inputs_bits), ...
    'bin_pt', '0', ...
    'explicit_period', 'on', ...
    'period', '1');
          
  reuse_block(blk, 'delay_adder', 'xbsIndex_r4/AddSub', ...
    'en', 'off', 'Position', [310 266 345 319], ...
    'latency', '1', 'mode', 'Addition');
  add_line(blk, 'delay_offset/1', 'delay_adder/2', 'autorouting', 'on');
  add_line(blk, 'delay_adder/1', 'bram_rd_addrs/1', 'autorouting', 'on');

  % This offset must be removed from the max possible delay value (and we force the value to clip at
  % this lower value) to prevent wrapping when this offset is added
  
  reuse_block(blk, 'max_delay', 'xbsIndex_r4/Constant',...
    'Position', [115 230 145 250],...
    'const', sprintf('%.0f', delay_cap),...
    'gui_display_data_type', 'Fixed-point', 'arith_type', 'Unsigned',...
    'n_bits', num2str(ram_bits + n_inputs_bits),...
    'bin_pt', '0',...
    'explicit_period', 'on',...
    'period', '1');

  reuse_block(blk, 'max_delay_chk', 'xbsIndex_r4/Relational', ...
    'latency', '0', 'Position', [185 234 225 276], 'mode', 'a<=b');
  add_line(blk, 'delay_reg/1', 'max_delay_chk/1', 'autorouting', 'on');
  add_line(blk, 'max_delay/1', 'max_delay_chk/2', 'autorouting', 'on');
   
  reuse_block (blk,'mux_delay','xbsIndex_r4/Mux', 'Position', [250 245 275 315], 'inputs', '2', 'latency', '0');
  add_line(blk, 'mux_delay/1', 'delay_adder/1', 'autorouting', 'on');
  add_line(blk, 'max_delay_chk/1', 'mux_delay/1', 'autorouting', 'on');
  add_line(blk, 'max_delay/1', 'mux_delay/2', 'autorouting', 'on');

  add_line(blk, 'delay_reg/1', 'mux_delay/3', 'autorouting', 'on');
else
  % Clip dual-port commands to (2^ram_bits - 2)*N (0-latency mux, 0 extra BRAM)
  % so carry lanes never wrap (2^ram_bits - 1) + 1 -> 0 or collide with wr_addr.
  reuse_block(blk, 'max_delay', 'xbsIndex_r4/Constant',...
    'Position', [115 230 145 250],...
    'const', sprintf('%.0f', delay_cap),...
    'gui_display_data_type', 'Fixed-point', 'arith_type', 'Unsigned',...
    'n_bits', num2str(ram_bits + n_inputs_bits),...
    'bin_pt', '0',...
    'explicit_period', 'on',...
    'period', '1');

  reuse_block(blk, 'max_delay_chk', 'xbsIndex_r4/Relational', ...
    'latency', '0', 'Position', [185 234 225 276], 'mode', 'a<=b');
  add_line(blk, 'delay_reg/1', 'max_delay_chk/1', 'autorouting', 'on');
  add_line(blk, 'max_delay/1', 'max_delay_chk/2', 'autorouting', 'on');

  reuse_block(blk, 'mux_delay', 'xbsIndex_r4/Mux', 'Position', [250 245 275 315], 'inputs', '2', 'latency', '0');
  add_line(blk, 'max_delay_chk/1', 'mux_delay/1', 'autorouting', 'on');
  add_line(blk, 'max_delay/1', 'mux_delay/2', 'autorouting', 'on');
  add_line(blk, 'delay_reg/1', 'mux_delay/3', 'autorouting', 'on');
  add_line(blk, 'mux_delay/1', 'bram_rd_addrs/1', 'autorouting', 'on');
end

if n_inputs_bits > 0, 
  reuse_block(blk, 'barrel_switcher', 'casper_library_reorder/barrel_switcher', ...
    'async', async, 'n_inputs', num2str(n_inputs_bits), ...
    'Position', [825 127 910 127+(62*(2+n_inputs))]);
  add_line(blk, 'sync_delay/1', 'barrel_switcher/2');
  add_line(blk, 'barrel_switcher/1', 'sync_out/1');

  %slice out amount of rotation in barrel shifter from delay value
  reuse_block(blk, 'shift_sel', 'xbsIndex_r4/Slice', ...
    'mode', 'Lower Bit Location + Width', ...
    'nbits', num2str(n_inputs_bits), ...
    'bit0', '0', 'base0', 'LSB of Input', ...
    'Position', [190 153 220 177]);
  
  if single_port
    add_line(blk, 'delay_adder/1', 'shift_sel/1', 'autorouting', 'on');
  else
    add_line(blk, 'mux_delay/1', 'shift_sel/1');
  end

  %delay shift value to match delay latency through delay brams
  reuse_block(blk, 'delay_sel', 'xbsIndex_r4/Delay', 'latency', sprintf('%.0f', latency), ...
    'reg_retiming', 'on', 'en', async, 'Position', [705 152 745 178]);
  add_line(blk, 'shift_sel/1', 'delay_sel/1');
  add_line(blk, 'delay_sel/1', 'barrel_switcher/1');

else
  add_line(blk, 'sync_delay/1', 'sync_out/1');
end

if asynchronous
  y = 230 + n_inputs*70;
  reuse_block(blk, 'en_delay0', 'xbsIndex_r4/Delay', 'reg_retiming', 'on', ...
    'Position', [565 y+21 605 y+49], 'latency', '0');
  reuse_block(blk, 'en_delay1', 'xbsIndex_r4/Delay', ...
    'Position', [705 y+21 745 y+49], 'latency', sprintf('%.0f', sync_latency), ...
    'en', 'on', 'reg_retiming', 'on');
  % Shift valid and rotation on the same accepted clocks as the banks.
  % The barrel itself runs continuously, so suppress repeated stalled words.
  add_line(blk, 'en_delay0/1', 'en_delay1/1');
  add_line(blk, 'en_delay0/1', 'en_delay1/2');
  if n_inputs_bits > 0
    add_line(blk, 'en_delay0/1', 'delay_sel/2');
  end
  reuse_block(blk, 'valid', 'xbsIndex_r4/Logical', 'logical_function', 'AND', ...
    'inputs', '2', 'latency', '0', 'Position', [765 y+15 800 y+55]);
  add_line(blk, 'en_delay1/1', 'valid/1');
  add_line(blk, 'en_delay0/1', 'valid/2');
end

for n=0:n_inputs-1
    y = 260 + 60*n;
    in_name = sprintf('data_in%d', n);
    out_name = sprintf('data_out%d', n);
    reuse_block(blk, in_name, 'built-in/Inport', 'Port', num2str(n+4), 'Position', [570 y+8 600 y+22]);
    out_y = 230 + 70*n;
    reuse_block(blk, out_name, 'built-in/Outport', 'Port', num2str(n+2), ...
      'Position', [975 out_y+3 1005 out_y+17]);

    % delay brams
    if single_port
      delay_name = ['delay_sp', num2str(n)];
      reuse_block(blk, delay_name, 'casper_library_delays/delay_bram_prog', ...
        'Position', [705 y+5 745 y+45], ...
        'MaxDelay', num2str(ram_bits), ...
        'bram_latency', sprintf('%.0f', bram_latency));
    else
      delay_name = ['delay_dp', num2str(n)];
      reuse_block(blk, delay_name, 'casper_library_delays/delay_bram_prog_dp', ...
        'Position',[705 y+5 745 y+45], ...
        'ram_bits', num2str(ram_bits), 'async', async, ...
        'bram_latency', sprintf('%.0f', bram_latency));
    end
    add_line(blk, [in_name, '/1'], [delay_name, '/1']); 
    if n_inputs_bits > 0
      add_line(blk, [delay_name, '/1'], ['barrel_switcher/', num2str(n_inputs-n+2)]);
      add_line(blk, ['barrel_switcher/', num2str(n_inputs-n+1)], [out_name, '/1']);
    else
      add_line(blk, [delay_name, '/1'], [out_name, '/1']);
    end

    if asynchronous
      add_line(blk, 'en_delay0/1', [delay_name, '/3']);
    end
 
    if n > 0, 
      name = ['Constant', num2str(n)];
      reuse_block(blk, name, 'xbsIndex_r4/Constant',...
        'Position', [295 y+41 310 y+59],...
        'const', sprintf('%.0f', n_inputs-1-n),...
        'gui_display_data_type', 'Fixed-point', 'arith_type', 'Unsigned',...
        'n_bits', num2str(n_inputs_bits),...
        'bin_pt', '0',...
        'explicit_period', 'on',...
        'period', '1' );            
            
      name = ['Relational', num2str(n)];
      reuse_block(blk, name, 'xbsIndex_r4/Relational', ...
         'Position', [335 y+35 380 y+55], ...
         'latency', '0', 'mode', 'a>b');
      add_line(blk, 'shift_sel/1', ['Relational', num2str(n),'/1']);
      add_line(blk, ['Constant', num2str(n),'/1'], ['Relational', num2str(n), '/2']);
             
      name = ['Convert', num2str(n)];
      reuse_block(blk, name, 'xbsIndex_r4/Convert', ...
        'Position', [420 y+35 450 y+55], ...
        'arith_type', 'Unsigned', 'n_bits', '1', 'bin_pt', '0', 'latency', '0');
      add_line(blk, ['Relational', num2str(n), '/1'], ['Convert', num2str(n), '/1']);

      add_name = ['AddSub', num2str(n)];
      reuse_block(blk, add_name, 'xbsIndex_r4/AddSub', ...
        'en', 'off', 'Position', [515 y+17 550 y+53], ...
        'mode', 'Addition', 'arith_type', 'Unsigned', ...
        'precision', 'User Defined', 'n_bits', num2str(ram_bits), ...
        'bin_pt', '0', 'quantization', 'Truncate', ...
        'overflow', 'Wrap', 'latency', '0');
      add_line(blk, 'bram_rd_addrs/1', [add_name, '/1']);
      add_line(blk, ['Convert', num2str(n), '/1'], [add_name, '/2']);
      add_line(blk, [add_name, '/1'], [delay_name, '/2']);
    else,
      add_line(blk, 'bram_rd_addrs/1', [delay_name, '/2']);
    end %if

end

if asynchronous
  y = 230 + n_inputs*70;
  reuse_block(blk, 'en', 'built-in/Inport', 'Port', num2str(n_inputs+4), ...
    'Position', [15 y+28 45 y+42]);
  reuse_block(blk, 'dvalid', 'built-in/Outport', 'Port', num2str(n_inputs+2), ...
    'Position', [975 y+28 1005 y+42]);
  add_line(blk, 'en/1', 'en_delay0/1');
  if n_inputs_bits > 0
    add_line(blk, 'valid/1', ['barrel_switcher/', num2str(n_inputs+3)]);
    add_line(blk, ['barrel_switcher/', num2str(n_inputs+2)], 'dvalid/1');
  else
    add_line(blk, 'valid/1', 'dvalid/1');
  end
end

clean_blocks(blk);
 
save_state(blk, state_args{:});
clog('exiting delay_wideband_prog_init', {log_group, 'trace'}); 
