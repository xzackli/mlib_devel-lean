function [matches, resize, mismatch] = delay_bram_graph(blk, DelayLen, bram_latency, use_dsp48, async, check_only, write_depth, rollback_pending)
% An intact graph can change its address width and trailing registers in place.
% An optional depth writer lets tests inject failures during resize or rollback.
  if nargin < 7, write_depth = []; end
  if nargin < 8
    rollback_pending = [];
    if check_only
      data = get_param(blk, 'UserData');
      if isstruct(data) && isscalar(data) && isfield(data, 'rollback_pending')
        rollback_pending = data.rollback_pending;
      end
    end
  end
  matches = true;
  resize = [];
  mismatch = '';
  data_source = 'ram/1';
  stages = 0;
  if DelayLen > 0 && strcmp(async, 'on'), stages = bram_latency - 1; end
  if check_only
    retained = stages;
    stages = output_stages(blk);
    check_removed_stages(retained);
    ports = get_param(blk, 'PortHandles');
    matches = numel(ports.Inport) == 1 + strcmp(async, 'on') && numel(ports.Outport) == 1;
    if ~matches, mismatch = 'subsystem port count'; end
  end

  if strcmp(use_dsp48, 'on')
    use_rpm = 'on';
    use_hdl = 'off';
    implementation = 'DSP48';
  else
    use_rpm = 'off';
    use_hdl = 'on';
    implementation = 'Fabric';
  end

  % The two-output form returns an exact binary exponent and fraction.
  % An exact power of two needs one fewer address bit than its exponent.
  [fraction, exponent] = log2(DelayLen);
  bitwidth = max(exponent - (fraction == 0.5), 2);
  drawn_width = bitwidth;
  % Bind to the live mask so a depth/latency edit also updates a retained
  % Counter. Both operands are exact integers in [1, flintmax], as in
  % delay_bram_address_count. The two differences are exact doubles too.
  terminal = 'double(DelayLen) - double(bram_latency) - 1';
  legacy_terminal = false;
  legacy_latency = false;

  ram_latency = 'bram_latency';
  saved_ram_latency = ram_latency;
  if strcmp(async, 'on'), ram_latency = '1';
  else, ram_latency = ['double(' ram_latency ')']; end
  if check_only && isstruct(rollback_pending) && isscalar(rollback_pending)
    journal = [];
    if isfield(rollback_pending, 'rollback_capacity')
      journal = rollback_pending;
    elseif DelayLen == 0 && isfield(rollback_pending, 'rollback_width') && isfield(rollback_pending, 'rollback_terminal')
      journal = rollback_pending;
      width_num = str2double(rollback_pending.rollback_width);
      ram_h = getSimulinkBlockHandle([blk '/ram']);
      if ram_h ~= -1
        live_depth = get_param(ram_h, 'depth');
        try
          depth_val = slResolve(live_depth, ram_h);
        catch
          depth_val = NaN;
        end
        if isequal(depth_val, 2^width_num)
          journal.rollback_capacity = live_depth;
        else
          journal.rollback_capacity = sprintf('2^%d', width_num);
        end
        live_lat = get_param(ram_h, 'latency');
        if same_latency_value(live_lat, ram_latency) || strcmp(live_lat, saved_ram_latency)
          journal.rollback_latency = live_lat;
        else
          journal.rollback_latency = ram_latency;
        end
      else
        journal.rollback_capacity = sprintf('2^%d', width_num);
        journal.rollback_latency = ram_latency;
      end
    end
    if ~isempty(journal)
      repair_guard = begin_delay_redraw(get_param(blk, 'Handle'));
      repair = restore_geometry(journal, []);
      if ~isempty(repair)
        failure = MException('casper:bramGeometryRecovery', 'Cannot restore BRAM geometry at %s.', blk);
        for k = 1:numel(repair), failure = addCause(failure, repair{k}); end
        throw(failure);
      end
      if DelayLen == 0 || geometry_matches(journal)
        set_rollback([]);
        rollback_pending = [];
      end
      clear repair_guard
    end
  end
  if check_only && DelayLen == 0
    matches = false;
    mismatch = 'zero-depth teardown';
    return
  end

  resetless = false;
  keep_constant = false;
  replace_constant = false;
  if ~check_only
    counter = [blk '/counter'];
    resetless = getSimulinkBlockHandle(counter) ~= -1 && ...
      ~bram_counter_has_reset(counter) && force_reuse_enabled();
    if resetless
      % A custom mask may consume text without evaluating expressions.
      address_count = delay_bram_address_count(DelayLen, bram_latency);
      terminal = sprintf('%d', address_count-1);
    end
    if strcmp(async, 'off')
      constant = getSimulinkBlockHandle([blk '/constant']);
      if constant ~= -1 && ~xilinx_constant_identity_ok(constant)
        keep_constant = force_reuse_enabled() && bram_write_enable_substitute_ok(constant);
        replace_constant = ~keep_constant;
      end
    end
  end
  counter_parameters = { ...
    'cnt_type', 'Count Limited', 'operation', 'Up', ...
    'cnt_to', terminal, ...
    'start_count', '0', 'cnt_by_val', '1', ...
    'en', async, 'use_behavioral_HDL', use_hdl, ...
    'n_bits', num2str(bitwidth), ...
    'bin_pt', '0', ...
    'use_rpm', use_rpm, 'implementation', implementation, ...
    'Position', [95 64 130 96]};
  if ~check_only
    if resetless
      configure_resetless_counter(blk, counter, counter_parameters, async);
    end
    delete_lines(blk);
  end

  place('din', 'built-in/inport', 'Port', '1', ...
      'Position', [40 113 70 127]);
  if strcmp(async, 'on')
    place('en', 'built-in/inport', 'Port', '2', ...
        'Position', [40 73 70 87]);
  elseif ~keep_constant
    if replace_constant, delete_block(constant); end
    place('constant', 'xbsIndex_r4/Constant', ...
        'gui_display_data_type', 'Boolean', 'arith_type', 'Boolean', ...
        'n_bits', '1', 'bin_pt', '0', ...
        'const', '1', 'explicit_period', 'on', 'period', '1', ...
        'Position', [95 148 130 172]);
  end
  if ~resetless
    counter_parameters = [counter_parameters, {'rst', 'off', 'load_pin', 'off'}];
    place('counter', 'xbsIndex_r4/Counter', counter_parameters{:});
    if check_only && matches
      matches = bram_counter_ports_ok([blk '/counter'], async);
      if ~matches, mismatch = 'counter port count'; end
    elseif ~check_only && ~bram_counter_ports_ok(counter, async)
      % Recreate a stale stock counter only after the old wires are free.
      delete_block(counter);
      place('counter', 'xbsIndex_r4/Counter', counter_parameters{:});
    end
  end
  place('ram', 'xbsIndex_r4/Single Port RAM', ...
    'depth', sprintf('2^%d', bitwidth), 'initVector', '0', ...
    'distributed_mem', 'Block RAM', 'write_mode', 'Read Before Write', ...
    'en', async, 'optimize', 'Area', 'latency', ram_latency, ...
    'Position', [150 62 215 178]);
  wire('counter/1', 'ram/1');
  wire('din/1', 'ram/2');

  output_position = [240 113 270 127];
  if strcmp(async, 'on')
    wire('en/1', 'counter/1');
    wire('en/1', 'ram/3');
    wire('en/1', 'ram/4');
    % Vivado 2019.1 SPRAM enable workaround: only the first clock is in RAM.
    for d_num = 1:stages
      stage(d_num);
    end
    data_source = [stage_name(stages) '/1'];
    output_position = dout_position(stages);
  else
    wire('constant/1', 'ram/3');
  end
  place('dout', 'built-in/outport', 'Port', '1', 'Position', output_position);
  wire(data_source, 'dout/1');
  if check_only && ~matches, check_removed_stages(0); end
  if ~check_only || ~matches, return, end
  change_stages = strcmp(async, 'on') && stages ~= bram_latency - 1;
  if change_stages
    matches = false;
    mismatch = 'number of enabled output stages';
    for next = stages+1:bram_latency-1
      if getSimulinkBlockHandle([blk '/' stage_name(next)]) ~= -1
        check_removed_stages(0);
        return
      end
    end
    resize = @resize_chain;
  end
  if drawn_width ~= bitwidth || legacy_terminal
    matches = false;
    mismatch = 'counter width or legacy terminal expression';
    resize = @reconfigure;
  elseif legacy_latency
    matches = false;
    mismatch = 'legacy RAM latency expression';
    resize = @reconfigure;
  end

    function stage(index)
      name = stage_name(index);
      x = 255 + 50*(index-1);
      place(name, 'xbsIndex_r4/Delay', 'Position', [x 113 x+30 137], ...
          'latency', '1', 'en', 'on', 'reg_retiming', 'on');
      wire([stage_name(index-1) '/1'], [name '/1']);
      wire('en/1', [name '/2']);
    end

    function reconfigure()
      if change_stages, check_removed_stages(bram_latency-1); end
      counter = [blk '/counter'];
      ram = [blk '/ram'];
      old_capacity = get_param(ram, 'depth');
      previous = struct('rollback_width', get_param(counter, 'n_bits'), ...
          'rollback_terminal', get_param(counter, 'cnt_to'), ...
          'rollback_capacity', old_capacity, 'rollback_latency', get_param(ram, 'latency'));
      if isstruct(rollback_pending) && isfield(rollback_pending, 'rollback_capacity')
        previous = rollback_pending;
      end
      reconfigure_guard = begin_delay_redraw(get_param(blk, 'Handle'));
      set_rollback(previous);
      try
        if legacy_latency
          disable_library_link(ram);
          set_param(ram, 'latency', ram_latency);
        end
        if drawn_width ~= bitwidth || legacy_terminal
          disable_library_link(counter);
          set_param(counter, 'n_bits', num2str(bitwidth), 'cnt_to', terminal);
        end
        if drawn_width ~= bitwidth
          disable_library_link(ram);
          if isempty(write_depth)
            set_param(ram, 'depth', sprintf('2^%d', bitwidth));
          else
            write_depth(ram, sprintf('2^%d', bitwidth));
          end
        end
        if ~isequal(slResolve(get_param(ram, 'depth'), ram), 2^bitwidth) || ...
            str2double(get_param(counter, 'n_bits')) ~= bitwidth || ...
            ~strcmp(get_param(counter, 'cnt_to'), terminal) || ...
            ~same_latency_value(get_param(ram, 'latency'), ram_latency)
          error('casper:bramGeometryRecovery', 'BRAM geometry did not reach its target at %s.', blk);
        end
        if change_stages, resize_chain(); end
        set_rollback([]);
      catch failure
        % Keep the original geometry until both devices and their bindings
        % agree again. A setter can throw before or after applying its write.
        recovery = restore_geometry(previous, write_depth);
        for k = 1:numel(recovery), failure = addCause(failure, recovery{k}); end
        try
          if geometry_matches(previous), set_rollback([]); end
        catch verification
          failure = addCause(failure, verification);
        end
        rethrow(failure);
      end
    end

    function failures = restore_geometry(previous, writer)
      counter = [blk '/counter'];
      ram = [blk '/ram'];
      old_capacity = previous.rollback_capacity;
      failures = {};
      try
        if ~strcmp(get_param(ram, 'depth'), old_capacity)
          disable_library_link(ram);
          if DelayLen > 0
            set_param(ram, 'latency', ram_latency);
          elseif ~isa(slResolve(get_param(ram, 'latency'), ram), 'double')
            set_param(ram, 'latency', 'double(bram_latency)');
          end
          if isempty(writer)
            set_param(ram, 'depth', old_capacity);
          else
            writer(ram, old_capacity);
          end
        end
        if ~strcmp(get_param(ram, 'latency'), previous.rollback_latency) && ...
            isa(slResolve(previous.rollback_latency, ram), 'double')
          disable_library_link(ram);
          set_param(ram, 'latency', previous.rollback_latency);
        end
      catch recovery
        failures{end+1} = recovery;
      end
      try
        old_width = previous.rollback_width;
        old_limit = 2^str2double(old_width) - 1;
        old_terminal = previous.rollback_terminal;
        if ~representable_terminal(slResolve(old_terminal, counter), old_limit)
          old_terminal = terminal;
          if ~representable_terminal(slResolve(old_terminal, counter), old_limit)
            old_terminal = '1';
          end
        end
        if ~strcmp(get_param(counter, 'n_bits'), old_width) || ...
            ~strcmp(get_param(counter, 'cnt_to'), old_terminal)
          disable_library_link(counter);
          set_param(counter, 'cnt_to', '1');
          set_param(counter, 'n_bits', old_width, 'cnt_to', old_terminal);
        end
      catch recovery
        failures{end+1} = recovery;
      end
      if ~isempty(failures), return, end
      try
        if ~strcmp(get_param(ram, 'depth'), previous.rollback_capacity) || ...
            ~strcmp(get_param(counter, 'n_bits'), previous.rollback_width) || ...
            (DelayLen == 0 && ~restored_latency(ram, previous.rollback_latency))
          error('casper:bramGeometryRecovery', 'Restored physical BRAM settings disagree at %s.', blk);
        end
      catch verification
        failures{end+1} = verification;
      end
    end

    function match = geometry_matches(previous)
      ram = [blk '/ram'];
      counter = [blk '/counter'];
      match = false;
      if ~strcmp(get_param(ram, 'depth'), previous.rollback_capacity) || ...
          ~strcmp(get_param(counter, 'n_bits'), previous.rollback_width)
        return
      end
      old_limit = 2^str2double(previous.rollback_width) - 1;
      actual_terminal = get_param(counter, 'cnt_to');
      % Recovery can retain the migrated bindings when the live mask has
      % integer operands. Both devices must still agree at the old width.
      terminal_matches = strcmp(actual_terminal, previous.rollback_terminal) || ...
          (strcmp(previous.rollback_terminal, 'DelayLen - bram_latency - 1') && ...
          strcmp(actual_terminal, terminal) && ...
          ~representable_terminal(slResolve(previous.rollback_terminal, counter), old_limit));
      match = restored_latency(ram, previous.rollback_latency) && terminal_matches && ...
          ~strcmp(actual_terminal, '1') && ...
          representable_terminal(slResolve(actual_terminal, counter), old_limit);
    end

    function match = restored_latency(ram, previous)
      actual = get_param(ram, 'latency');
      match = same_latency_value(actual, previous) || ...
          (strcmp(previous, saved_ram_latency) && same_latency_value(actual, 'double(bram_latency)') && ...
          ~isa(slResolve(previous, ram), 'double'));
    end

    function set_rollback(previous)
      data = get_param(blk, 'UserData');
      if ~isstruct(data) || ~isscalar(data), data = struct; end
      data.state = [];
      if ~isempty(previous)
        data.rollback_pending = previous;
      elseif isfield(data, 'rollback_pending')
        data = rmfield(data, 'rollback_pending');
      end
      set_param(blk, 'UserData', data, 'UserDataPersistent', 'on');
    end

    function check_removed_stages(retained)
      % Inspect every existing stage past the requested cutoff, including
      % stages whose chain could not be recognized for in-place resize.
      names = get_param(blk, 'Blocks');
      for child = names(:).'
        name = child{1};
        token = regexp(name, '^d([1-9][0-9]*)$', 'tokens', 'once');
        if isempty(token), continue, end
        index = str2double(token{1});
        if index <= retained, continue, end
        sink = 'dout';
        if index ~= stages, sink = stage_name(index+1); end
        chain_input = [];
        next = getSimulinkBlockHandle([blk '/' sink]);
        if next ~= -1
          next_ports = get_param(next, 'PortHandles');
          if ~isempty(next_ports.Inport), chain_input = next_ports.Inport(1); end
        end
        ports = get_param([blk '/' name], 'PortHandles');
        for port = 1:numel(ports.Outport)
          destinations = line_destinations(get_param(ports.Outport(port), 'Line'));
          if ~isempty(destinations) && (port ~= 1 || ~isequal(destinations, chain_input))
            error('casper:bramTappedStage', 'Cannot remove %s/%s while it drives an additional sink.', blk, name);
          end
        end
      end
    end

    function resize_chain()
      target = bram_latency - 1;
      check_removed_stages(target);
      % Only the last retained producer changes consumers. Keep its signal
      % settings even when the splice is directly on the RAM output.
      ports = get_param([blk '/' stage_name(min(stages, target))], 'PortHandles');
      restore = saved_output_signal(ports.Outport(1));
      dout = [blk '/dout'];
      position = get_param(dout, 'Position');
      last_new = stages;
      check_only = false;
      delete_line(blk, [stage_name(stages) '/1'], 'dout/1');
      try
        if target > stages, set_param(dout, 'Position', dout_position(target)); end
        for index = stages+1:target
          last_new = index;
          stage(index);
        end
        add_line(blk, [stage_name(target) '/1'], 'dout/1');
      catch failure
        % No old stage has been removed. Undo a partial append and put its
        % original consumer back before the caller restores the mask value.
        for index = last_new:-1:stages+1
          path = [blk '/' stage_name(index)];
          if getSimulinkBlockHandle(path) ~= -1
            delete_block_lines(path);
            delete_block(path);
          end
        end
        set_param(dout, 'Position', position);
        add_line(blk, [stage_name(stages) '/1'], 'dout/1');
        restore(ports.Outport(1));
        rethrow(failure);
      end
      for index = stages:-1:target+1
        name = stage_name(index);
        delete_line(blk, [stage_name(index-1) '/1'], [name '/1']);
        delete_line(blk, 'en/1', [name '/2']);
        delete_block([blk '/' name]);
      end
      if target < stages
        set_param(dout, 'Position', dout_position(target));
      end
      restore(ports.Outport(1));
    end

    function place(name, source, varargin)
      if ~check_only
        reuse_block(blk, name, source, varargin{:});
        return
      end
      if ~matches, return, end
      child = getSimulinkBlockHandle([blk '/' name]);
      matches = child ~= -1 && strcmp(get_param(child, 'Commented'), 'off');
      if ~matches
        mismatch = [name ' missing or commented'];
        return
      end
      if strncmp(source, 'built-in/', 9)
        matches = strcmpi(get_param(child, 'BlockType'), source(10:end));
      else
        links = {get_param(child, 'ReferenceBlock'), get_param(child, 'AncestorBlock')};
        matches = xilinx_primitive_matches(child, erase(source, 'xbsIndex_r4/'), links);
      end
      if ~matches, mismatch = [name ' source']; end
      for n = 1:2:numel(varargin)
        field = varargin{n};
        if ~matches, return, end
        if ~strcmp(field, 'Position')
          try
            actual = get_param(child, field);
            matches = isequal(actual, varargin{n+1});
            expected = varargin{n+1};
            if ~matches && isscalar(actual) && (islogical(actual) || isnumeric(actual)) && ...
                ismember(expected, {'on', 'off'})
              matches = double(actual) == double(strcmp(expected, 'on'));
            end
            if ~matches && ischar(actual) && ischar(expected)
              matches = strcmp(strtrim(actual), expected);
              if ismember(expected, {'on', 'off'})
                matches = matches || strcmpi(actual, expected) || ...
                    strcmp(strtrim(actual), num2str(strcmp(expected, 'on')));
              elseif strcmp(field, 'latency')
                matches = same_latency_value(actual, expected);
              elseif ismember(field, {'Port', 'const', 'period', 'start_count', 'cnt_by_val', 'bin_pt', 'initVector'})
                matches = matches || str2double(actual) == str2double(expected);
              elseif ismember(field, {'cnt_type', 'operation', 'implementation', 'distributed_mem', 'optimize'})
                matches = strcmpi(strtrim(actual), expected);
              end
            end
            if strcmp(field, 'write_mode')
              actual = strtrim(actual);
              matches = strcmpi(actual, varargin{n+1});
            elseif strcmp(field, 'gui_display_data_type')
              % Shipped Constants use Fixed-point with Boolean arithmetic.
              matches = matches || strcmp(actual, 'Fixed-point');
            elseif strcmp(field, 'n_bits') && strcmp(name, 'counter')
              drawn_width = str2double(actual);
              matches = isreal(drawn_width) && drawn_width >= 2 && drawn_width <= log2(flintmax) && ...
                  drawn_width == fix(drawn_width);
            elseif strcmp(field, 'depth')
              % A resizable RAM and counter must agree at the drawn width.
              actual = strrep(actual, ' ', '');
              matches = strcmp(actual, sprintf('2^%d', drawn_width)) || str2double(actual) == 2^drawn_width;
            elseif ~matches && strcmp(field, 'cnt_to') && strcmp(actual, 'DelayLen - bram_latency - 1')
              % Migrate the known base expression before an integer mask edit can saturate it.
              legacy_terminal = true;
              matches = true;
            elseif ~matches && strcmp(field, 'cnt_to') && strcmp(actual, '1') && ...
                isstruct(rollback_pending) && isscalar(rollback_pending) && ...
                isfield(rollback_pending, 'rollback_width') && ...
                strcmp(get_param(child, 'n_bits'), rollback_pending.rollback_width)
              legacy_terminal = true;
              matches = true;
            elseif ~matches && strcmp(name, 'ram') && strcmp(field, 'latency') && ...
                strcmp(async, 'off') && strcmp(actual, saved_ram_latency)
              legacy_latency = true;
              matches = true;
            end
          catch
            % An older or damaged mask may not expose this setting.
            matches = false;
          end
          if ~matches, mismatch = [name '/' field]; end
        end
      end
    end

    function wire(from, to)
      if ~check_only
        add_line(blk, from, to);
        return
      end
      if ~matches, return, end
      src = strsplit(from, '/');
      dst = strsplit(to, '/');
      src_handle = get_param([blk '/' src{1}], 'Handle');
      dst_handle = get_param([blk '/' dst{1}], 'Handle');
      src_port = str2double(src{2});
      index = str2double(dst{2});
      outputs = get_param(src_handle, 'PortHandles');
      inputs = get_param(dst_handle, 'PortHandles');
      matches = numel(outputs.Outport) >= src_port && numel(inputs.Inport) >= index;
      if ~matches
        mismatch = [from ' -> ' to];
        return
      end
      line = get_param(inputs.Inport(index), 'Line');
      driver = -1;
      while line ~= -1 && driver == -1
        driver = get_param(line, 'SrcPortHandle');
        line = get_param(line, 'LineParent');
      end
      matches = driver == outputs.Outport(src_port);
      if ~matches && (driver == -1 || ...
          (same_child(get_param(driver, 'Parent'), blk, src{1}) && get_param(driver, 'PortNumber') == src_port))
        pc = get_param(dst_handle, 'PortConnectivity');
        if numel(pc) >= index && ~isempty(pc(index).SrcBlock) && pc(index).SrcBlock ~= -1
          % PortConnectivity uses zero-based source port indices.
          live_port = pc(index).SrcPort;
          if ~same_child(pc(index).SrcBlock, blk, src{1}) || ...
              (~isempty(live_port) && live_port ~= -1 && live_port ~= src_port - 1)
            mismatch = [from ' -> ' to];
            return
          end
        end
        % A reloading VMC S-function forwarding from xbsIndex_r4 to hdlBasic
        % can temporarily expose a replacement handle before reattaching lines;
        % fall back to the saved subsystem Lines graph by exact block name and port.
        matches = has_named_line(blk, get_param(blk, 'Lines'), src{1}, src{2}, dst{1}, dst{2});
      end
      if ~matches, mismatch = [from ' -> ' to]; end
    end
end

function match = same_latency_value(actual, expected)
a = str2double(actual);
b = str2double(expected);
match = strcmp(strtrim(actual), strtrim(expected)) || (~isnan(a) && ~isnan(b) && a == b);
end

function destinations = line_destinations(line)
destinations = [];
if line == -1, return, end
ports = get_param(line, 'DstPortHandle');
destinations = ports(ports ~= -1);
for branch = reshape(get_param(line, 'LineChildren'), 1, [])
  destinations = [destinations(:); line_destinations(branch)];
end
destinations = unique(destinations(:));
end

function disable_library_link(block)
if is_library_block(block) && strcmp(get_param(block, 'StaticLinkStatus'), 'resolved')
  set_param(block, 'LinkStatus', 'inactive');
end
end

function match = representable_terminal(value, limit)
match = isa(value, 'double') && isscalar(value) && isreal(value) && ...
    isfinite(value) && value == fix(value) && value >= 1 && value <= limit;
end

function name = stage_name(index)
if index == 0, name = 'ram'; else, name = sprintf('d%d', index); end
end

function count = output_stages(blk)
% A direct RAM output has zero registers. The subsequent block and driver
% checks reject a missing or malformed output and gaps in a numbered chain.
count = 0;
out = getSimulinkBlockHandle([blk '/dout']);
if out == -1, return, end
ports = get_param(out, 'PortConnectivity');
driver = -1;
if ~isempty(ports) && isscalar(ports(1).SrcBlock)
  driver = ports(1).SrcBlock;
end
if driver ~= -1
  if ~strcmp(get_param(driver, 'Parent'), blk), return, end
  name = get_param(ports(1).SrcBlock, 'Name');
else
  lines = get_param(blk, 'Lines');
  for k = 1:numel(lines)
    source = lines(k).SrcBlock;
    if ~isempty(source) && source ~= -1 && strcmp(get_param(source, 'Parent'), blk) && ...
        ~isempty(lines(k).SrcPort) && ...
        strcmp(strtrim(char(string(lines(k).SrcPort))), '1') && line_reaches_dst(blk, lines(k), 'dout', '1')
      if driver ~= -1 && driver ~= source, return, end
      driver = source;
    end
  end
  if driver == -1, return, end
  name = get_param(driver, 'Name');
end
last = regexp(name, '^d([1-9][0-9]*)$', 'tokens', 'once');
if ~isempty(last)
  count = min(str2double(last{1}), numel(get_param(blk, 'Blocks')));
end
end

function position = dout_position(stages)
x = 255 + 50*stages;
position = [x 113 x+30 127];
end

function found = has_named_line(blk, lines, src_name, src_port, dst_name, dst_port)
found = false;
for ii = 1:numel(lines)
  sb = lines(ii).SrcBlock;
  if isempty(sb) || sb == -1, continue, end
  if ~same_child(sb, blk, src_name), continue, end
  if isempty(lines(ii).SrcPort) || ~strcmp(strtrim(char(string(lines(ii).SrcPort))), src_port)
    continue;
  end
  if line_reaches_dst(blk, lines(ii), dst_name, dst_port)
    found = true;
    return;
  end
end
end

function match = same_child(block, parent, name)
match = strcmp(get_param(block, 'Parent'), parent) && strcmp(get_param(block, 'Name'), name);
end

function reached = line_reaches_dst(blk, seg, dst_name, dst_port)
reached = false;
dbs = seg.DstBlock;
dps = seg.DstPort;
if ischar(dps) && isrow(dps), dps = {dps}; end
if numel(dbs) == numel(dps) && (iscell(dps) || isstring(dps) || isnumeric(dps))
  for jj = 1:numel(dbs)
    if dbs(jj) ~= -1 && same_child(dbs(jj), blk, dst_name)
      if iscell(dps)
        dp_val = dps{jj};
      else
        dp_val = dps(jj);
      end
      if (ischar(dp_val) && isrow(dp_val) || isscalar(dp_val) && (isstring(dp_val) || isnumeric(dp_val))) && ...
          strcmp(strtrim(char(string(dp_val))), dst_port)
        reached = true;
        return;
      end
    end
  end
end
if isfield(seg, 'Branch') && ~isempty(seg.Branch)
  for jj = 1:numel(seg.Branch)
    if line_reaches_dst(blk, seg.Branch(jj), dst_name, dst_port)
      reached = true;
      return;
    end
  end
end
end

function configure_resetless_counter(blk, counter, counter_parameters, async)
% The enable edit can change a custom block's interface. Do it while the
% original graph is still connected and expire the cache before any write.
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
