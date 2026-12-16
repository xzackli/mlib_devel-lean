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
    'block_version', 5, ...
  };
  
  check_mask_type(blk, 'delay_bram');
  redraw = begin_delay_redraw(get_param(blk, 'Handle'));
  if isempty(redraw), return, end

  depth_value    = get_var('DelayLen', 'defaults', defaults, varargin{:});
  latency_value  = get_var('bram_latency', 'defaults', defaults, varargin{:});
  use_dsp48      = get_var('use_dsp48', 'defaults', defaults, varargin{:});
  async          = get_var('async', 'defaults', defaults, varargin{:});

  parent = get_param(blk, 'Parent');
  tap_child = false;
  if strcmp(async, 'off') && strcmp(get_param(blk, 'Name'), 'delay_bram')
    if strcmp(get_param(parent, 'Type'), 'block')
      tap_child = any(strcmp(get_param(parent, 'MaskType'), ...
        {'tap', 'pfb_tap_real', 'first_tap', 'first_tap_real'}));
    end
  end

  [DelayLen, bram_latency] = validate_delay_bram(depth_value, latency_value);
  % The legacy Counter expression depends on operand classes as well as values.
  exact_bram_timing = 0;
  if DelayLen > 0
    exact_bram_timing = {[DelayLen bram_latency], class(depth_value), class(latency_value)};
  end
  data = get_param(blk, 'UserData');
  rollback_pending = isstruct(data) && isscalar(data) && isfield(data, 'rollback_pending');
  state = {'defaults', defaults, 'tap_child', tap_child, varargin{:}};
  [cached, state_args] = same_bram_delay_state(blk, exact_bram_timing, state{:});
  if cached && ~rollback_pending, return, end
  if DelayLen > 0
    [matches, resize] = delay_bram_graph(blk, DelayLen, bram_latency, use_dsp48, async, true);
    if matches || ~isempty(resize)
      munge_block(blk, varargin{:});
      if ~matches, resize(); end
      if tap_child
        restore_tap_lines(parent, blk);
      end
      save_state(blk, state_args{:});
      return;
    end
  else
    delay_bram_graph(blk, DelayLen, bram_latency, use_dsp48, async, true);
  end
  data = get_param(blk, 'UserData');
  if isstruct(data) && isscalar(data) && isfield(data, 'rollback_pending')
    error('casper:bramGeometryRecovery', 'Cannot redraw %s with pending BRAM geometry recovery.', blk);
  end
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
    save_state(blk, state_args{:});
    clog('exiting delay_bram_init',{'trace', 'delay_bram_init_debug'});
    return;
  end

  delay_bram_graph(blk, DelayLen, bram_latency, use_dsp48, async, false);
  if tap_child
    restore_tap_lines(parent, blk);
  end
  clean_blocks(blk);

  save_state(blk, state_args{:});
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
