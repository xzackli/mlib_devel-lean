%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%
%                                                                             %
%   Center for Astronomy Signal Processing and Electronics Research           %
%   http://seti.ssl.berkeley.edu/casper/                                      %
%   Copyright (C) 2013 David MacMahon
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

% This function updates oldblk using the most recent library version.
% Mask parameters are copied over whenever possible.
function update_casper_block(oldblk)
  % The bulk updater supplies the selected legacy pipelines of a single parent.
  if ~iscell(oldblk), oldblk = {oldblk}; end
  blocks = cellfun(@(b) getfullname(get_param(b, 'Handle')), oldblk, 'UniformOutput', false);
  parents = cellfun(@(b) get_param(b, 'Parent'), blocks, 'UniformOutput', false);
  if numel(unique(parents)) ~= 1
    error('casper:delayParent', 'A joint upgrade requires children of the same subsystem.');
  end
  parent = parents{1};
  % Capture settings and resolve expressions on the live originals.
  draw = cellfun(@update_or_plan_delay, blocks, 'UniformOutput', false);
  selected = ~cellfun(@isempty, draw);
  if ~any(selected), return, end
  if strcmp(get_param(parent, 'Type'), 'block') && strcmp(get_param(parent, 'Mask'), 'on') && ...
      ~isempty(get_param(parent, 'MaskInitialization'))
    update_masked_parent(blocks(selected), draw(selected));
  else
    for k = find(selected(:).')
      replace = draw{k};
      replace(blocks{k});
    end
  end
end

function draw = update_or_plan_delay(oldblk)
  draw = [];
  dump_exception([]);

  oldblk_mask_names = get_param(oldblk, 'MaskNames');
  if any(strcmp(oldblk, {'casper_library_delays/finedelay_fstop_prog', ...
      'casper_library_delays/finedelay_fstop_prog_cordic', ...
      'casper_library/Delays/finedelay_fstop_prog', ...
      'casper_library/Delays/finedelay_fstop_prog_cordic'}))
    return;
  end

  % Check link status
  link_status = get_param(oldblk, 'StaticLinkStatus');
  fringe_source = fringe_library_source(oldblk);

  if ~isempty(fringe_source)
    srcblk = fringe_source;

  elseif strcmp(link_status, 'inactive')
    srcblk = get_param(oldblk, 'AncestorBlock');
    srcblk = inactive_casper_source(oldblk, srcblk);

  elseif strcmp(link_status, 'resolved')
    srcblk = get_param(oldblk, 'ReferenceBlock');
    srcblk = inactive_casper_source(oldblk, [], srcblk);

  elseif strcmp(link_status, 'unresolved') && isfield(get_param(oldblk, 'ObjectParameters'), 'SourceBlock')
    srcblk = get_param(oldblk, 'SourceBlock');
    srcblk = inactive_casper_source(oldblk, [], [], srcblk);

  elseif ~strcmp(link_status, 'none')
    srcblk = inactive_casper_source(oldblk);

  elseif is_unlinked_legacy_pipeline(oldblk)
    srcblk = 'casper_library_delays/pipeline';

  % Else, not supported
  else
    fprintf('%s is not a linked library block\n', oldblk);
    return;
  end

  % Map srcblk through casper_library_forwarding_table in case it's a really
  % old name.
  srcblk = casper_library_forwarding_table(srcblk);
  if isempty(srcblk), return, end
  if ismember(srcblk, {'casper_library_delays/finedelay_fstop_prog', ...
      'casper_library_delays/finedelay_fstop_prog_cordic'}) && ...
      strcmp(link_status, 'inactive') && isempty(fringe_source)
    return
  end
  [~, saved_names, saved_values, readable] = unresolved_casper_mask(oldblk);
  available_names = [oldblk_mask_names(:); saved_names(:)];
  if strcmp(srcblk, 'casper_library_delays/delay_bram')
    recover_bram_before_update(oldblk);
    required = {'DelayLen', 'bram_latency', 'use_dsp48', 'async'};
    if (~readable && ~all(ismember(required, oldblk_mask_names))) || ...
        (strcmp(link_status, 'unresolved') && ~ismember('DelayLen', available_names))
      error('casper:unreadableInstanceData', 'Cannot read saved mask parameters for %s.', oldblk);
    end
  end
  if strcmp(srcblk, 'casper_library_delays/pipeline') && ...
      ~any(ismember({'latency', 'csp_latency'}, available_names))
    error('casper:pipelineUpgradeIncomplete', 'No saved latency parameter was found for pipeline %s.', oldblk);
  end
  legacy_pipeline = strcmp(srcblk, 'casper_library_delays/pipeline') && ...
      ismember('latency', available_names) && ~ismember('csp_latency', available_names);
  % Special case handling
  switch srcblk
  % Special handling for deprecated "edge" blocks
  case {'casper_library_misc/edge', ...
        'casper_library_misc/negedge', ...
        'casper_library_misc/posedge'}
    % Get mask params for edge_detect block
    switch srcblk
    case 'casper_library_misc/edge'
      params = {'edge', 'Both', 'polarity', 'Active High'};
    case 'casper_library_misc/negedge'
      params = {'edge', 'Falling', 'polarity', 'Active High'};
    case 'casper_library_misc/posedge'
      params = {'edge', 'Rising', 'polarity', 'Active High'};
    end
    % Make sure casper_library_misc block diagram is loaded
    if ~bdIsLoaded('casper_library_misc')
      fprintf('loading library casper_library_misc\n');
      load_system('casper_library_misc');
    end
    % Get position and orientation of oldblk
    p = get_param(oldblk, 'position');
    o = get_param(oldblk, 'orientation');
    % Delete oldblk
    delete_block(oldblk);
    % Add edge detect block using oldblk's name
    add_block('casper_library_misc/edge_detect', oldblk, ...
        'orientation', o, ...
        'position', p, ...
        params{:});
    % Done!
    return
  case {'xps_library/XSG core config', ...
        'xps_library/XSG_core_config', ...
        'xps_library/xsg_core_config'}
    % Get hw_sys parameter to handle SNAP/SNAP2/VCU118 platforms
    hw_sys = get_param(oldblk, 'hw_sys');
    platform = split(hw_sys, ':');
    srcblk = ['xps_library/Platforms/' char(platform(1))];

  case 'xps_library/IO/gpio'
    % set the real io_group parameter, now named 'io_group_real'
    % this is a hack in order to deprecate the old io_group parameters that had
    % platform names in the parameter like ROACH:led, so that a user's model
    % will hold its parameter when updating to the new xps_library
    cursys = oldblk;
    % check to see if the io_group params have already been forwarded
    if (strcmp(get_param(cursys, 'io_group_params_forwarded'), 'off'))
      io_group_string = get_param(cursys, 'io_group');
      switch io_group_string
        case {'ROACH:led', 'ROACH2:led'}
            set_param(cursys, 'io_group_real', 'led');
        case {'ROACH:gpioa', 'ROACH:gpioa_oe_n', 'ROACH:gpiob', ...
              'ROACH:gpiob_oe_n', 'ROACH2:gpio'}
            set_param(cursys, 'io_group_real', 'gpio');
        case 'ROACH2:sync_in'
            set_param(cursys, 'io_group_real', 'sync_in');
        case 'ROACH2:sync_out'
            set_param(cursys, 'io_group_real', 'sync_out');
        case {'ROACH:zdok0', 'ROACH2:zdok0'}
            set_param(cursys, 'io_group_real', 'zdok0');
        case {'ROACH:zdok1', 'ROACH2:zdok1'}
            set_param(cursys, 'io_group_real', 'zdok1');
        case {'ROACH:aux0_clk' 'ROACH:aux1_clk' 'ROACH2:aux_clk'}
            set_param(cursys, 'io_group_real', 'aux_clk_diff');
        case 'custom:custom'
            set_param(cursys, 'io_group_real', 'custom');
        otherwise
            % strip off parameter and insert to custom io_group param
            set_param(cursys, 'io_group_real', 'custom');
            customValue = strsplit(io_group_string, ':');
            set_param(cursys, 'io_group_custom', char(customValue(2)));
      end
      % update hidden checkbox to indicate the io_group_params have now been forwarded
      set_param(cursys, 'io_group_params_forwarded', 'on');
    end
  end % special deprecated handling

  % Make sure srcblk's block diagram is loaded
  srcblk_bd = regexprep(srcblk, '/.*', '');
  if ~bdIsLoaded(srcblk_bd)
    fprintf('loading library %s\n', srcblk_bd);
    load_system(srcblk_bd);
  end
  
  % Validate the replacement mask before touching the original pipeline.
  newblk_mask_names = get_param(srcblk, 'MaskNames');
  if legacy_pipeline && ~ismember('csp_latency', newblk_mask_names)
    error('casper:pipelineUpgradeIncomplete', 'Replacement pipeline %s is missing csp_latency.', srcblk);
  end

  % Save warning backtrace state then disable backtrace
  bt_state = warning('query', 'backtrace');
  restore_backtrace = onCleanup(@() warning(bt_state));
  warning off backtrace;

  % Try to populate newblk's mask parameters from oldblk
  newblk_params = {};
  for k = 1:length(newblk_mask_names)
    % If oldblk has the same mask parameter name
    if find(strcmp(oldblk_mask_names, newblk_mask_names{k}))
      % Add to new block parameters
      newblk_params{end+1} = newblk_mask_names{k};
      newblk_params{end+1} = get_param(oldblk, newblk_mask_names{k});
    elseif ismember(newblk_mask_names{k}, saved_names)
      index = find(strcmp(saved_names, newblk_mask_names{k}), 1);
      newblk_params(end+1:end+2) = {newblk_mask_names{k}, saved_values{index}};
    elseif strcmp(newblk_mask_names{k}, 'csp_latency') && ismember('latency', available_names)
      %Handle renaming latency mask parameter to csp_latency. This was put
      %in to handle update from R2016 to R2018b
      newblk_params{end+1} = 'csp_latency';
      idx = find(strcmp(oldblk_mask_names, 'latency'), 1);
      if ~isempty(idx)
        values = get_param(oldblk, 'MaskValues');
        newblk_params{end+1} = values{idx};
      elseif ismember('latency', saved_names)
        newblk_params{end+1} = saved_values{find(strcmp(saved_names, 'latency'), 1)};
      else
        newblk_params{end+1} = get_param(oldblk, 'latency');
      end
    else
      type = get_param(oldblk, 'MaskType');
      if ~isempty(type)
        type = [type ' '];
      end
      link = sprintf('<a href="matlab:hilite_system(''%s'')">%s</a>', ...
          oldblk, oldblk);
      warning('old %sblock %s did not have mask parameter %s', ...
          type, link, newblk_mask_names{k});
    end
  end

  % Restore warning backtrace state
  clear restore_backtrace;

  % In addition to copying the mask parameters, we also copy the UserData
  % parameter, if it looks like it was set by save_state.  We clear the state
  % field to ensure that the block gets re-initialized by the mask init script.
  ud = get_param(oldblk, 'UserData');
  if isstruct(ud) && isfield(ud, 'state') && isfield(ud, 'parameters')
    ud.state = [];
    newblk_params{end+1} = 'UserData';
    newblk_params{end+1} = ud;
  end

  % Get position and orientation of oldblk.
  p = get_param(oldblk, 'position');
  o = get_param(oldblk, 'orientation');

  named_delay = any(strcmp(srcblk, {'casper_library_delays/delay_srl', ...
      'casper_library_delays/delay_wideband_prog'}));
  pipeline_param = '';
  if legacy_pipeline
    pipeline_param = 'latency';
  elseif strcmp(srcblk, 'casper_library_delays/pipeline') && ismember('csp_latency', available_names)
    pipeline_param = 'csp_latency';
  end
  fringe = any(strcmp(srcblk, {'casper_library_delays/finedelay_fstop_prog', ...
      'casper_library_delays/finedelay_fstop_prog_cordic'}));
  if fringe
    fields = {'n_input', 'fft_len', 'fft_cycle_bits'};
    type = get_param(srcblk, 'MaskType');
    if strcmp(type, 'finedelay_fstop_prog_cordic'), fields{end+1} = 'stages'; end
    if strcmp(link_status, 'unresolved') && ~readable && ~all(ismember(fields, oldblk_mask_names))
      error('casper:unreadableInstanceData', 'Cannot read saved mask parameters for %s.', oldblk);
    end
    geometry = cell(size(fields));
    for k = 1:numel(fields)
      block = srcblk;
      if ismember(fields{k}, oldblk_mask_names)
        block = oldblk;
      else
        saved = find(strcmp(saved_names, fields{k}), 1);
        if ~isempty(saved)
          geometry{k} = slResolve(saved_values{saved}, oldblk);
          continue
        end
      end
      geometry{k} = mask_workspace_value(block, fields{k});
    end
    validate_fringe_geometry(type, geometry{:});
  end
  if named_delay || ~isempty(pipeline_param) || fringe
    pipeline = [];
    if ~isempty(pipeline_param)
      check_pipeline_ports(oldblk);
      idx = find(strcmp(oldblk_mask_names, pipeline_param), 1);
      if strcmp(link_status, 'unresolved')
        if isempty(idx)
          expression = saved_values{find(strcmp(saved_names, pipeline_param), 1)};
        else
          values = get_param(oldblk, 'MaskValues');
          expression = values{idx};
        end
        pipeline = struct('parameter', pipeline_param, 'expression', expression, ...
            'latency', slResolve(expression, oldblk));
      elseif ~isempty(idx)
        values = get_param(oldblk, 'MaskValues');
        pipeline = struct('parameter', pipeline_param, 'expression', values{idx}, ...
            'latency', mask_workspace_value(oldblk, pipeline_param));
      else
        pipeline = struct('parameter', pipeline_param, 'expression', get_param(oldblk, pipeline_param), ...
            'latency', mask_workspace_value(oldblk, pipeline_param));
      end
    end
    [~, ~, ~, restore_signals] = subsystem_port_connections(oldblk, isempty(pipeline_param));
    commented = get_param(oldblk, 'Commented');
    draw = @(path) replace_delay_instance(path, srcblk, p, o, newblk_params, ...
        pipeline, commented, restore_signals, saved_names);
    return;
  end
  if strcmp(srcblk, 'casper_library_delays/delay_tree')
    % Check the driver in the saved tree while it is still wired.
    cols = delay_tree_columns(oldblk, mask_workspace_value(oldblk, 'fanout'), ...
        mask_workspace_value(oldblk, 'bfac'));
    if isempty(cols), return, end
  end

  % The new block must be added directly to the same parent subsystem since
  % some of its mask parameter values might use variable names that only exist
  % in the scope of the parent subsystem's mask.  Adding a block to the parent
  % subsystem can cause the parent subsystem's mask initialization code to run
  % which may call "clean_blocks" which would see the block we're adding as
  % unconnected and delete it!  To avoid this, we temporarily set the parent
  % subsystem's mask initialization parameter to an empty string, then restore
  % the original setting after adding the block.
  parent_mask_init = '';
  parent = get_param(oldblk, 'Parent');
  % If parent is a block (i.e. NOT a block diagram)
  if strcmp(get_param(parent, 'Type'), 'block')
    try
      parent_mask_init = get_param(parent, 'MaskInitialization');
      set_param(parent, 'MaskInitialization', '');
    end
  end

  % Delete old block
  delete_block(oldblk);

  % Add source block using new params.  Note that we position the new block at
  % (0,0) with size of (0,0) to minimize the possibility of it connecting to
  % stray unconnected lines before the mask init script runs (which may change
  % the number of ports).
  add_block(srcblk, oldblk, ...
      'position', [0,0,0,0], ...
      'orientation', o, ...
      newblk_params{:});

  % Move block into position.  Some blocks (e.g.  software register blocks) need
  % to be resized to get port spacing correct and sometimes the block needs a
  % little nudge one way or the other to connect to existing lines.  That's why
  % we set the position multiple times.
  set_param(oldblk, ...
      'position', p, ...
      'position', p + [-1,  0,  0,  0], ...
      'position', p, ...
      'position', p + [ 1,  0,  0,  0], ...
      'position', p, ...
      'position', p + [ 0, -1,  0,  0], ...
      'position', p, ...
      'position', p + [ 0,  1,  0,  0], ...
      'position', p, ...
      'position', p + [-1, -1,  2,  2], ...
      'position', p);

  % Restore parent's mask init setting

  if ~isempty(parent_mask_init)
    %if(strcmp(srcblk,'casper_library_bus/bus_addsub'))
    %    parent_mask_init = strrep(parent_mask_init,'''latency'',','''csp_latency'',');
    %    set_param(parent, 'MaskInitialization', parent_mask_init);
    %end
    if(~strcmp(srcblk,'casper_library_bus/bus_convert') && ~strcmp(srcblk,'casper_library_bus/bus_addsub'))
        set_param(parent, 'MaskInitialization', parent_mask_init);
    end
  end
end

function recover_bram_before_update(block)
data = get_param(block, 'UserData');
if ~isstruct(data) || ~isscalar(data) || ~isfield(data, 'rollback_pending'), return, end
try
  % Read the live mask values without running the initializer as a side effect.
  timing_guard = begin_delay_redraw(get_param(block, 'Handle'));
  [depth, latency] = validate_delay_bram(mask_workspace_value(block, 'DelayLen'), ...
      mask_workspace_value(block, 'bram_latency'));
  clear timing_guard
  [~, repair] = delay_bram_graph(block, depth, latency, ...
      get_param(block, 'use_dsp48'), get_param(block, 'async'), true);
  if depth > 0 && ~isempty(repair), repair(); end
catch cause
  failure = MException('casper:bramGeometryRecovery', 'Cannot recover BRAM geometry at %s.', block);
  throw(addCause(failure, cause));
end
data = get_param(block, 'UserData');
if isstruct(data) && isscalar(data) && isfield(data, 'rollback_pending')
  error('casper:bramGeometryRecovery', 'Cannot replace %s with pending BRAM geometry recovery.', block);
end
end

function update_masked_parent(blocks, draw)
% Exercise the redraw in a separate diagram, including copy callbacks.
parent = get_param(blocks{1}, 'Parent');
init = get_param(parent, 'MaskInitialization');
locals = mask_locals(parent);
library = is_library_block(parent);
context = new_system;
trial = context;
retain_stage = false;
release_stage = onCleanup(@cleanup_stage);
try
  if library
    % Preserve library-specific initializer behavior. Use the model to
    % hold unlinked replacement templates after validating the library.
    [~, name] = fileparts(tempname);
    trial = new_system(matlab.lang.makeValidName(name), 'Library');
    set_param(trial, 'Lock', 'off');
  end
  stage_and_install(blocks, draw, parent, init, trial, context, library, locals);
catch failure
  retain_stage = strcmp(failure.identifier, 'casper:delayRecovery');
  clear release_stage;
  rethrow(failure);
end
clear release_stage;

    function cleanup_stage()
      if retain_stage, return, end
      if trial ~= context, close_system(trial, 0); end
      close_system(context, 0);
    end
end

function stage_and_install(blocks, draw, parent, init, trial, context, library, locals)
scope = copy_parent_scope(trial, parent);
staged = [scope '/' strrep(get_param(parent, 'Name'), '/', '//')];
bindings = bind_workspace(trial, locals);
copy_options = {};
if library, copy_options = {'CopyOption', 'nolink'}; end
copy_live_block(parent, staged, copy_options{:}, 'MaskInitialization', bindings, 'Position', [0 0 0 0]);
aliases = trial_gateway_aliases(parent, staged);
if ~isequal(parent_topology(staged, aliases), parent_topology(parent, []))
  error('casper:parentSnapshot', 'Copying %s changed its children or wiring.', parent);
end
prepared = cell(size(blocks));
finish = cell(size(blocks));
for k = 1:numel(blocks)
  prepared{k} = [staged blocks{k}(length(parent)+1:end)];
  replace = draw{k};
  finish{k} = replace(prepared{k});
end

% Run the real callback on the exact combination of old and new masks.
% Invalidate only the copy's CASPER cache so a subsequent edit cannot be
% the first time the callback encounters an incompatible sibling.
expected = parent_topology(staged, aliases);
data = get_param(staged, 'UserData');
if isstruct(data) && isfield(data, 'state') && isfield(data, 'parameters')
  data.state = [];
  set_param(staged, 'UserData', data);
end
try
  set_param(staged, 'MaskInitialization', init);
  get_param(staged, 'MaskWSVariables');
catch failure
  problem = MException('casper:parentRedraw', 'Cannot initialize %s with the selected upgrades (%s).', ...
      parent, strjoin(blocks, ', '));
  throw(addCause(problem, failure));
end
for k = 1:numel(blocks)
  verify = finish{k};
  verify(prepared{k});
end
if ~isequal(parent_topology(staged, aliases), expected)
  error('casper:parentRedraw', 'Initialization changed the wiring, children or pipeline interfaces of %s.', parent);
end
set_param(staged, 'MaskInitialization', bindings);

% Keep rollback copies outside the live subsystem. Only install_child
% below edits the live graph, after the trial has succeeded.
if library
  % A block copied directly from a library becomes a link to its source
  % path. Export the enclosing subsystems without links so the children
  % retain their own original links when used as replacement templates.
  scope = copy_parent_scope(context, parent);
  bindings = bind_workspace(context, locals);
  original_copy = [scope '/Original'];
  ready_copy = [scope '/Prepared'];
  copy_live_block(parent, original_copy, 'CopyOption', 'nolink', 'MaskInitialization', bindings);
  add_block(staged, ready_copy, 'CopyOption', 'nolink', 'MaskInitialization', bindings);
  suffixes = cellfun(@(b) b(length(parent)+1:end), blocks, 'UniformOutput', false);
  backups = strcat(original_copy, suffixes);
  prepared = strcat(ready_copy, suffixes);
else
  backups = cell(size(blocks));
  for k = 1:numel(blocks)
    backups{k} = unused_sibling_path(prepared{k}, ' (original)');
    copy_live_block(blocks{k}, backups{k});
  end
end
installed = 0;
try
  for k = 1:numel(blocks)
    install_child(blocks{k}, prepared{k}, backups{k}, finish{k});
    installed = k;
  end
catch failure
  retain_stage = strcmp(failure.identifier, 'casper:delayRecovery');
  for k = installed:-1:1
    try
      install_child(blocks{k}, backups{k}, prepared{k}, []);
    catch recovery
      retain_stage = true;
      failure = addCause(failure, recovery);
    end
  end
  if retain_stage
    recovery = MException('casper:delayRecovery', 'Rollback copies were retained at %s.', strjoin(backups, ', '));
    throw(addCause(recovery, failure));
  end
  rethrow(failure);
end

end

function copy_live_block(source, destination, varargin)
% PreCopyFcn runs on the source before a staging diagram can isolate it.
check_source_callbacks(source);
add_block(source, destination, varargin{:});
end

function check_source_callbacks(block)
if ~isempty(strtrim(get_param(block, 'PreCopyFcn')))
  error('casper:sourcePreCopy', 'Cannot stage %s with a source PreCopyFcn.', block);
end
if strcmp(get_param(block, 'BlockType'), 'SubSystem')
  children = child_paths(block);
  for k = 1:numel(children)
    check_source_callbacks(children{k});
  end
end
end

function paths = child_paths(parent)
% Read instantiated children, including those under masks and links.
% A find_system search that follows links can refresh a stale live instance.
names = get_param(parent, 'Blocks');
paths = strcat([parent '/'], strrep(names(:), '/', '//'));
end

function locals = mask_locals(block)
variables = get_param(block, 'MaskWSVariables');
locals = variables(~ismember({variables.Name}, get_param(block, 'MaskNames')));
end

function bindings = bind_workspace(model, variables)
% Each mask reads its own initializer locals from the disposable diagram.
bindings = '';
if isempty(variables), return, end
if strcmp(get_param(model, 'Type'), 'block_diagram')
  model = workspace_storage_block(model);
end
storage = get_param(model, 'UserData');
if isempty(storage), storage = struct; end
scope = sprintf('scope%d', numel(fieldnames(storage)) + 1);
values = struct;
for k = 1:numel(variables)
  field = variables(k).Name;
  values.(field) = variables(k).Value;
  bindings = [bindings sprintf('%s = getfield(get_param(%.17g, ''UserData''), ''%s'', ''%s'');\n', ...
      field, model, scope, field)];
end
storage.(scope) = isolated_values(values);
set_param(model, 'UserData', storage);
end

function block = workspace_storage_block(diagram, reserved_name)
root = getfullname(diagram);
name = '__casper_stage_scope__';
tag = ['casper:stageScope:' root];
if nargin > 1
  % Reserve a name outside the copied parent's top-level path.
  if strcmp(name, reserved_name), name = [name '_']; end
  block = add_block('built-in/Subsystem', [root '/' name], 'Tag', tag);
else
  path = [root '/' name];
  block = getSimulinkBlockHandle(path);
  if block == -1 || ~strcmp(get_param(block, 'Tag'), tag)
    block = get_param([path '_'], 'Handle');
  end
end
end

function scope = copy_parent_scope(model, parent)
root = bdroot(parent);
set_param(model, 'DataDictionary', get_param(root, 'DataDictionary'));
workspace = get_param(root, 'ModelWorkspace');
dest = get_param(model, 'ModelWorkspace');
vars = whos(workspace);
values = struct;
for k = 1:numel(vars)
  values.(vars(k).name) = getVariable(workspace, vars(k).name);
end
values = isolated_values(values);
for k = 1:numel(vars)
  assignin(dest, vars(k).name, values.(vars(k).name));
end
% Keep the original parent chain for callbacks that walk it with get_param.
ancestors = {};
outer = get_param(parent, 'Parent');
while ~strcmp(outer, root)
  ancestors{end+1} = outer;
  outer = get_param(outer, 'Parent');
end
scope = getfullname(model);
if isempty(ancestors), top = parent; else, top = ancestors{end}; end
workspace_storage_block(model, get_param(top, 'Name'));
for k = numel(ancestors):-1:1
  ancestor = ancestors{k};
  scope = [scope '/' strrep(get_param(ancestor, 'Name'), '/', '//')];
  holder = add_block('built-in/Subsystem', scope, 'UserData', isolated_values(get_param(ancestor, 'UserData')));
  if strcmp(get_param(ancestor, 'Mask'), 'off'), continue, end
  % Dialog lookups need the raw expressions. Inherited variables need the
  % evaluated parameters and initializer locals in this isolated workspace.
  code = bind_workspace(model, mask_locals(ancestor));
  set_param(holder, 'Mask', 'on', 'MaskType', get_param(ancestor, 'MaskType'), ...
      'MaskPrompts', get_param(ancestor, 'MaskPrompts'), ...
      'MaskStyles', get_param(ancestor, 'MaskStyles'), ...
      'MaskVariables', get_param(ancestor, 'MaskVariables'), ...
      'MaskValues', get_param(ancestor, 'MaskValues'), ...
      'MaskEnables', get_param(ancestor, 'MaskEnables'), ...
      'MaskVisibilities', get_param(ancestor, 'MaskVisibilities'), ...
      'MaskTunableValueString', get_param(ancestor, 'MaskTunableValueString'), ...
      'MaskInitialization', code);
end
end

function values = isolated_values(values)
% A plain assignment shares handle-valued parameters with the live
% workspace. Round-trip the values together in memory before binding them.
values = getArrayFromByteStream(getByteStreamFromArray(values));
end

function install_child(path, source, backup, verify)
original = get_param(path, 'Handle');
named = ~strcmp(get_param(original, 'MaskType'), 'pipeline') && ...
    ~strcmp(inactive_casper_source(original), 'casper_library_delays/pipeline');
[disconnect, reconnect, check_ports] = subsystem_port_connections(path, named);
check_ports(source);
commented = get_param(original, 'Commented');
% Restoring an inactive pipeline's own library link makes no structural
% edit to its parent, even if other pipelines there still use latency.
refresh_link = ~isempty(verify) && ~named && ~is_library_block(path) && ...
    strcmp(get_param(original, 'StaticLinkStatus'), 'inactive') && ...
    strcmp(get_param(original, 'AncestorBlock'), 'casper_library_delays/pipeline') && ...
    isequal(get_param(source, 'MaskNames'), {'csp_latency'});
replaced = false;
try
  if refresh_link
    expression = get_param(source, 'csp_latency');
    set_param(original, 'LinkStatus', 'restore');
    set_param(path, 'csp_latency', expression);
    pipeline_init(path, 'latency', mask_workspace_value(path, 'csp_latency'));
  else
    % Native replacement transfers ordinal connections. Named delays can
    % reorder their ports, so transfer those branches explicitly instead.
    if named, disconnect(); end
    replace_child(path, source);
    replaced = true;
  end
  if ~strcmp(get_param(path, 'Commented'), commented), set_param(path, 'Commented', commented); end
  reconnect(path);
  if ~isempty(verify), verify(path); end
catch failure
  try
    current = getSimulinkBlockHandle(path);
    if refresh_link || replaced || current ~= original
      if current ~= -1
        [detach, ~] = subsystem_port_connections(path, false, true);
        detach();
        replace_child(path, backup);
      else
        add_block(backup, path);
      end
    end
    reconnect(path);
  catch recovery
    problem = MException('casper:delayRecovery', 'Failed to restore %s from %s.', path, backup);
    throw(addCause(addCause(problem, failure), recovery));
  end
  rethrow(failure);
end
end

function replace_child(path, source)
% Search only the supplied instance, even for duplicate or escaped names.
replaced = replace_block(get_param(path, 'Parent'), 'SearchDepth', 1, ...
    'LookUnderMasks', 'all', 'FollowLinks', 'off', 'IncludeCommented', 'on', ...
    'Handle', get_param(path, 'Handle'), source, 'noprompt');
if isempty(replaced)
  error('casper:delayReplacement', 'Could not replace %s.', path);
end
end

function finish = replace_delay_instance(oldblk, srcblk, position, orientation, params, pipeline, commented, restore_signals, saved_names)
old_handle = get_param(oldblk, 'Handle');
old_name = get_param(old_handle, 'Name');
is_pipeline = ~isempty(pipeline);
[disconnect, reconnect, check_ports] = subsystem_port_connections(oldblk, ~is_pipeline);
% Only dialog expressions need rebinding after a structural callback.
names = get_param(oldblk, 'MaskNames');
if ~isempty(names), mask = Simulink.Mask.get(oldblk); end
if ~isempty(saved_names), replacement_mask = Simulink.Mask.get(srcblk); end
expressions = {};
for k = 1:2:numel(params)
  name = params{k};
  saved_name = name;
  if is_pipeline && strcmp(name, 'csp_latency'), saved_name = pipeline.parameter; end
  if ismember(name, {'bram_latency', 'n_inputs_bits'}) && ismember('max_delay', names) && ...
      mask_workspace_value(oldblk, 'max_delay') == 0
    continue
  end
  if ismember(saved_name, names)
    parameter = mask.getParameter(saved_name);
  elseif ismember(saved_name, saved_names)
    parameter = replacement_mask.getParameter(name);
  else
    continue
  end
  if strcmp(parameter.Type, 'edit') && ...
      strcmp(parameter.Evaluate, 'on') && strcmp(parameter.Enabled, 'on')
    expressions(end+1:end+2) = params(k:k+1);
  end
end
staged = unused_sibling_path(oldblk, ' (upgrade)');
backup = unused_sibling_path(oldblk, ' (original)');
replacement = -1;
transfer_started = false;
try
  if is_library_block(oldblk)
    replacement = add_block(srcblk, staged, 'Position', [0 0 0 0], 'Orientation', orientation);
    if strcmp(get_param(replacement, 'StaticLinkStatus'), 'resolved')
      set_param(replacement, 'LinkStatus', 'inactive');
    end
    if ~isempty(params), set_param(replacement, params{:}); end
  else
    replacement = add_block(srcblk, staged, 'Position', [0 0 0 0], ...
        'Orientation', orientation, params{:});
  end
  type = get_param(srcblk, 'MaskType');
  if is_pipeline
    pipeline_init(staged, 'latency', pipeline.latency);
    check_pipeline_ports(staged);
  else
    % Materialize the target interface even when add_block leaves the
    % library's template drawing in place until the next model update.
    mask_names = get_param(staged, 'MaskNames');
    args = {};
    for k = 1:numel(mask_names)
      name = mask_names{k};
      if strcmp(type, 'delay_wideband_prog') && ismember(name, {'n_inputs_bits', 'bram_latency'}) && ...
          mask_workspace_value(staged, 'max_delay') == 0
        continue
      end
      args(end+1:end+2) = {name, mask_workspace_value(staged, name)};
    end
    feval([type '_init'], staged, args{:});
  end
  set_param(replacement, 'Commented', commented);
  check_ports(staged);
  transfer_started = true;
  disconnect();
  reconnect(staged);
  set_param(replacement, 'Position', position);
  set_param(old_handle, 'Name', [old_name backup(length(oldblk)+1:end)]);
  set_param(replacement, 'Name', old_name);

  port_counts = get_param(replacement, 'Ports');
  required_fields = get_param(srcblk, 'MaskNames');
  finish = @verify_child;
  verify_child(oldblk);
  delete_block(old_handle);
catch failure
  if replacement == -1, replacement = getSimulinkBlockHandle(staged); end
  if replacement ~= -1
    [detach, ~] = subsystem_port_connections(getfullname(replacement), false, true);
    detach();
    delete_block(replacement);
  end
  if transfer_started
    set_param(old_handle, 'Name', old_name);
    reconnect(oldblk);
  end
  rethrow(failure);
end

    function verify_child(path)
      child = getSimulinkBlockHandle(path);
      if child == -1 || ~strcmp(get_param(child, 'MaskType'), type)
        error('casper:delayReplacement', 'Expected a compatible %s at %s.', srcblk, path);
      end
      reference = casper_library_forwarding_table(get_param(child, 'ReferenceBlock'));
      ancestor = casper_library_forwarding_table(get_param(child, 'AncestorBlock'));
      linked = strcmp(srcblk, inactive_casper_source(child, ancestor, reference));
      % A stock CORDIC can shed its link during its copy callback.
      if (~linked && ~strcmp(srcblk, fringe_library_source(child, srcblk))) || ...
          ~isequal(get_param(child, 'Ports'), port_counts) || ...
          ~all(ismember(required_fields, get_param(child, 'MaskNames')))
        error('casper:delayReplacement', 'Expected a compatible %s at %s.', srcblk, path);
      end
      check_ports(path);
      for n = 1:2:numel(expressions)
        if ~strcmp(get_param(child, expressions{n}), expressions{n+1})
          if is_library_block(path) && strcmp(get_param(child, 'StaticLinkStatus'), 'resolved')
            set_param(child, 'LinkStatus', 'inactive');
          end
          set_param(child, expressions{n}, expressions{n+1});
        end
      end
      restore_signals(path);
      if ~strcmp(get_param(child, 'Commented'), commented)
        error('casper:delayCommentState', 'Comment state changed while upgrading %s.', path);
      end
      if is_pipeline && (~strcmp(get_param(child, 'csp_latency'), pipeline.expression) || ...
          ~isequal(mask_workspace_value(child, 'csp_latency'), pipeline.latency))
        error('casper:pipelineLatency', 'Latency changed while upgrading %s.', path);
      end
    end
end

function check_pipeline_ports(blk)
ports = get_param(blk, 'PortHandles');
if numel(ports.Inport) ~= 1 || numel(ports.Outport) ~= 1
  error('casper:pipelinePorts', 'Pipeline %s must have one data input and one output.', blk);
end
end

function aliases = trial_gateway_aliases(parent, staged)
% Ethernet masks qualify gateway names with clear_name(gcb). Only the
% trial spelling of an actual path-qualified live gateway is an alias.
aliases = containers.Map('KeyType', 'char', 'ValueType', 'char');
children = child_paths(parent);
for k = 1:numel(children)
  kind = get_param(children{k}, 'MaskType');
  if ~ismember(kind, {'Gateway In Block', 'Gateway Out Block'}), continue, end
  name = get_param(children{k}, 'Name');
  prefix = [clear_name(parent) '_'];
  if strncmp(name, prefix, length(prefix))
    trial_name = [clear_name(staged) '_' name(length(prefix)+1:end)];
    aliases([kind '/' trial_name]) = name;
  end
end
end

function graph = parent_topology(parent, aliases)
% A callback may recreate lines with new handles and identical endpoints.
% Compare blocks and connected branches by identity within the parent.
children = child_paths(parent);
blocks = cell(numel(children), 4);
for k = 1:numel(children)
  type = get_param(children{k}, 'BlockType');
  ordinal = '';
  if ismember(type, {'Inport', 'Outport'}), ordinal = get_param(children{k}, 'Port'); end
  fields = {};
  if strcmp(type, 'SubSystem') && strcmp(get_param(children{k}, 'MaskType'), 'pipeline')
    fields = get_param(children{k}, 'MaskNames');
  end
  blocks(k, :) = {topology_name(children{k}, aliases), type, ordinal, fields};
end
edges = cell(0, 3);
lines = get_param(parent, 'Lines');
for k = 1:numel(lines)
  line = lines(k).Handle;
  src = get_param(line, 'SrcPortHandle');
  if src == -1, continue, end
  destinations = get_param(line, 'DstPortHandle');
  for dst = destinations(:).'
    if dst ~= -1
      edges(end+1, :) = {port_id(src, aliases), port_id(dst, aliases), get_param(line, 'Name')};
    end
  end
end
graph = {sortrows(blocks, 1), sortrows(edges)};
end

function id = port_id(port, aliases)
block_name = topology_name(get_param(port, 'Parent'), aliases);
id = sprintf('%s/%s/%d', block_name, get_param(port, 'PortType'), get_param(port, 'PortNumber'));
end

function name = topology_name(block, aliases)
name = get_param(block, 'Name');
if isempty(aliases), return, end
key = [get_param(block, 'MaskType') '/' name];
if isKey(aliases, key), name = aliases(key); end
end

function path = unused_sibling_path(block, suffix)
path = [block suffix];
while getSimulinkBlockHandle(path) ~= -1
  path = [path '_'];
end
end
