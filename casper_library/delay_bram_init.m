function delay_bram_init(blk, varargin)

  clog('entering delay_bram_init', {'trace', 'delay_bram_init_debug'});

  % Increment block_version whenever implementation changes require that
  % existing blocks be redrawn.  Implementation changes may also warrant the
  % incrementing of block_version for clarity/consistency even though the
  % interface change itself may force existing blocks to be redrawn.
  defaults = { ...
    'DelayLen', 0, ...
    'bram_latency', 2, ...
    'use_dsp48', 'off', ...
    'async', 'off', ...
    'block_version', 4, ...
  };
  
  check_mask_type(blk, 'delay_bram');

  DelayLen       = get_var('DelayLen', 'defaults', defaults, varargin{:});
  async          = get_var('async', 'defaults', defaults, varargin{:});
  parent = get_param(blk, 'Parent');
  tap_child = false;
  if strcmp(async, 'off') && strcmp(get_param(blk, 'Name'), 'delay_bram')
    if strcmp(get_param(parent, 'Type'), 'block')
      tap_child = any(strcmp(get_param(parent, 'MaskType'), ...
        {'tap', 'pfb_tap_real', 'first_tap', 'first_tap_real'}));
    end
  end
  bram_latency   = get_var('bram_latency', 'defaults', defaults, varargin{:});
  use_dsp48      = get_var('use_dsp48', 'defaults', defaults, varargin{:});

  if islogical(DelayLen), DelayLen = double(DelayLen); end
  validateattributes(DelayLen, {'numeric'}, {'scalar', 'real', 'finite', 'integer', 'nonnegative'}, ...
      mfilename, 'DelayLen');
  DelayLen = double(DelayLen);
  if DelayLen ~= 0
    [address_count, bram_latency] = delay_bram_address_count(DelayLen, bram_latency);
    if address_count == 0
      error('delay_bram_init: BRAM requires at least one clock of latency and two ring addresses.');
    end
  end
  state = {'defaults', defaults, 'tap_child', tap_child, varargin{:}};
  if same_state(blk, state{:}), return, end
  munge_block(blk, varargin{:});
  delete_lines(blk);

  if DelayLen == 0,
    % The tap's parallel sync_delay already passes sync through at zero.
    if tap_child
      reuse_block(blk, 'din', 'built-in/inport', 'Port', '1', 'Position', [40 113 70 127]);
      reuse_block(blk, 'dout', 'built-in/outport', 'Port', '1', 'Position', [240 113 270 127]);
      add_line(blk, 'din/1', 'dout/1');
      restore_tap_lines(parent, blk);
    end
    clean_blocks(blk);
    save_state(blk, state{:});
    clog('exiting delay_bram_init',{'trace', 'delay_bram_init_debug'});
    return;
  end
  
  %input ports

  reuse_block(blk, 'din', 'built-in/inport', 'Port', '1', ...
      'Position', [40 113 70 127]);

  %we input to ram either from port or constant

  if strcmp(async, 'on'),
    reuse_block(blk, 'en', 'built-in/inport', 'Port', '2', ...
        'Position', [40 73 70 87]);
  else
    reuse_block(blk, 'constant', 'xbsIndex_r4/Constant', ...
        'gui_display_data_type', 'Boolean', 'arith_type', 'Boolean', ...
        'const', '1', 'explicit_period', 'on', 'period', '1', ...
        'Position', [95 148 130 172]);
  end
  
  if strcmp(use_dsp48,'on'), 
    use_rpm = 'on'; 
    use_hdl = 'off';
    implementation = 'DSP48';
  else 
    use_rpm = 'off';
    use_hdl = 'on';
    implementation = 'Fabric';
  end

  bitwidth = max(ceil(log2(DelayLen)), 2);
  reuse_block(blk, 'counter', 'xbsIndex_r4/Counter', ...
    'cnt_type', 'Count Limited', 'operation', 'Up', ...
    'cnt_to', sprintf('%d', address_count-1), ...
    'start_count', '0' , 'cnt_by_val', '1', ...
    'en', async, 'use_behavioral_HDL', use_hdl, ...
    'n_bits', num2str(bitwidth), ...
    'bin_pt', '0', ... 
    'use_rpm', use_rpm, 'implementation', implementation, ...
    'Position', [95 64 130 96]);

  if strcmp(async, 'off'),
    reuse_block(blk, 'ram', 'xbsIndex_r4/Single Port RAM', ...
      'depth', num2str(2^bitwidth), 'initVector', '0', ...
      'distributed_mem', 'Block RAM', ...
      'write_mode', 'Read before write', 'en', async, ...
      'optimize', 'Area', 'latency', num2str(bram_latency), ...
      'Position', [150 62 215 178]);
    add_line(blk, 'counter/1', 'ram/1');
    add_line(blk, 'din/1', 'ram/2');
  
    if strcmp(async,'on'),
      add_line(blk, 'en/1', 'counter/1');
      add_line(blk, 'en/1', 'ram/3');
      add_line(blk, 'en/1', 'ram/4');
    else
      add_line(blk, 'constant/1', 'ram/3');
    end
  
    reuse_block(blk, 'dout', 'built-in/outport', 'Port', '1', ...
        'Position', [240 113 270 127]);
    add_line(blk, 'ram/1', 'dout/1');
    if tap_child
      restore_tap_lines(parent, blk);
    end
  else
    % NOTE: The code above is the origional draw script. The code 
    % below is to implement a fix for the Xilinx SPRAM issue when the 'en' 
    % is used (seems to be ignored and data lateches regardless). This implements
    % a Xilinx recommended work-around until the issue is fixed in a later
    % release. Current issue is with Vivado 2019.1.

    % ------------------------  Start of Fix -------------------------------

    bram_latency_ram_only = 1;
    reuse_block(blk, 'ram', 'xbsIndex_r4/Single Port RAM', ...
      'depth', num2str(2^bitwidth), 'initVector', '0', ...
      'distributed_mem', 'Block RAM', ...
      'write_mode', 'Read before write', 'en', async, ...
      'optimize', 'Area', 'latency', num2str(bram_latency_ram_only), ...
      'Position', [150 62 215 178]);
    add_line(blk, 'counter/1', 'ram/1');
    add_line(blk, 'din/1', 'ram/2');

    if strcmp(async,'on'),
      add_line(blk, 'en/1', 'counter/1');
      add_line(blk, 'en/1', 'ram/3');
      add_line(blk, 'en/1', 'ram/4');
    else
      add_line(blk, 'constant/1', 'ram/3');
    end

    data_source = 'ram/1';
    pos_shift = 0;
    for d_num = 1:bram_latency-1
      delay_num = ['d' num2str(d_num)];
      reuse_block(blk, delay_num, 'xbsIndex_r4/Delay', ...
        'Position', [(255 + pos_shift) 113 (285 + pos_shift) 137], ...
        'latency', '1', 'en', async, 'reg_retiming', 'on');
      add_line(blk, data_source, [delay_num '/1']);
      add_line(blk, 'en/1', [delay_num '/2']);
      data_source = [delay_num '/1'];
      pos_shift = pos_shift + 50;
    end
    reuse_block(blk, 'dout', 'built-in/outport', 'Port', '1', ...
      'Position', [(255 + pos_shift) 113 (285 + pos_shift) 127]);
    add_line(blk, data_source, 'dout/1');
    % --------------------------  End of Fix -------------------------------
  end

  clean_blocks(blk);

  save_state(blk, state{:});
  clog('exiting delay_bram_init', {'trace','delay_bram_init_debug'});

end %function

function restore_tap_lines(parent, delay)
  % Older zero-length draws removed the delay ports and their parent lines.
  delay_ports = get_param(delay, 'PortHandles');
  dout_ports = get_param([parent,'/dout'], 'PortHandles');
  restore_input(parent, 'din/1', 'delay_bram/1', delay_ports.Inport(1));
  restore_input(parent, 'delay_bram/1', 'dout/1', dout_ports.Inport(1));
end

function restore_input(parent, source, dest, dest_port)
  line = get_param(dest_port, 'Line');
  if line ~= -1
    if get_param(line, 'SrcPortHandle') ~= -1
      return;
    end
    % Remove only the source-less segment at this destination.
    delete_line(line);
  end
  add_line(parent, source, dest, 'autorouting', 'on');
end
