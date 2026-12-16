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

  if DelayLen == 0,
    delete_lines(blk);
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
  counter_parameters = { ...
    'cnt_type', 'Count Limited', 'operation', 'Up', ...
    'cnt_to', sprintf('%d', address_count-1), ...
    'start_count', '0' , 'cnt_by_val', '1', ...
    'en', async, 'use_behavioral_HDL', use_hdl, ...
    'n_bits', num2str(bitwidth), ...
    'bin_pt', '0', ...
    'use_rpm', use_rpm, 'implementation', implementation, ...
    'Position', [95 64 130 96]};
  counter = [blk '/counter'];
  resetless = getSimulinkBlockHandle(counter) ~= -1 && ...
    ~bram_counter_has_reset(counter) && force_reuse_enabled();
  if resetless
    % Validate current interface against current enable mode before applying
    % requested parameters, then enforce the target interface before delete_lines.
    current_async = current_counter_async(counter, async);
    check_resetless_counter(counter, current_async);
    % A custom mask may change ports only after en is set. Preserve the
    % original expressions and expire the drawing before the first edit.
    previous = counter_parameters;
    for k = 1:2:numel(previous)
      previous{k+1} = get_param(counter, previous{k});
    end
    invalidate_state(blk);
    try
      reuse_block(blk, 'counter', 'xbsIndex_r4/Counter', counter_parameters{:});
      check_resetless_counter(counter, async);
    catch ex
      try
        set_param(counter, previous{:});
      catch rollback
        ex = addCause(ex, rollback);
      end
      rethrow(ex);
    end
  else
    counter_parameters = [counter_parameters, {'rst', 'off'}];
  end

  replace_constant = false;
  keep_constant = false;
  if strcmp(async, 'off')
    constant = getSimulinkBlockHandle([blk '/constant']);
    if constant ~= -1 && ~xilinx_constant_identity_ok(constant)
      keep_constant = force_reuse_enabled() && bram_write_enable_substitute_ok(constant);
      replace_constant = ~keep_constant;
    end
  end

  delete_lines(blk);
  reuse_block(blk, 'din', 'built-in/inport', 'Port', '1', ...
      'Position', [40 113 70 127]);

  if strcmp(async, 'on')
    reuse_block(blk, 'en', 'built-in/inport', 'Port', '2', ...
        'Position', [40 73 70 87]);
  elseif ~keep_constant
    if replace_constant, delete_block(constant); end
    reuse_block(blk, 'constant', 'xbsIndex_r4/Constant', ...
        'gui_display_data_type', 'Boolean', 'arith_type', 'Boolean', ...
        'n_bits', '1', 'bin_pt', '0', 'const', '1', ...
        'explicit_period', 'on', 'period', '1', ...
        'Position', [95 148 130 172]);
  end

  if ~resetless
    reuse_block(blk, 'counter', 'xbsIndex_r4/Counter', counter_parameters{:});
    if ~bram_counter_ports_ok(counter, async)
      % The deleted internal lines leave any obsolete load or control port free.
      delete_block(counter);
      reuse_block(blk, 'counter', 'xbsIndex_r4/Counter', counter_parameters{:});
    end
  end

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

function check_resetless_counter(counter, async)
if ~bram_counter_ports_ok(counter, async)
  error('casper:bramCounterPorts', ...
    '%s requires %d data inputs, one data output, and no control ports.', counter, strcmp(async, 'on'));
end
end

function mode = current_counter_async(counter, fallback)
mode = fallback;
dialog = get_param(counter, 'DialogParameters');
mask_names = get_param(counter, 'MaskNames');
if (isstruct(dialog) && isfield(dialog, 'en')) || any(strcmp('en', mask_names))
  val = strtrim(get_param(counter, 'en'));
  if any(strcmp(val, {'on', 'off'}))
    mode = val;
  end
end
end
