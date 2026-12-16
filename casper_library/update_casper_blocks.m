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

% This function updates casper_library and xps_library blocks in sys using the
% most recent library versions.  Mask parameters are copied over whenever
% possible.  If sys is a block diagram and is not a library, its solver
% parameters are updated using xlConfigureSolver.
%
% varargin is for experts only!  It can be used to specify extra options to
% find_system.
function update_casper_blocks(sys, varargin)
  % Clear last dumped exception to ensure that all exceptions are shown.
  dump_exception([]);

  % For now, we require that sys is either an unlinked subsytem or a
  % block_diagram
  sys = getfullname(sys);
  if ismember(sys, {'casper_library_delays/finedelay_fstop_prog', ...
      'casper_library_delays/finedelay_fstop_prog_cordic', ...
      'casper_library/Delays/finedelay_fstop_prog', ...
      'casper_library/Delays/finedelay_fstop_prog_cordic'})
    return
  end
  root = sys;
  type = get_param(sys,'Type');
  if strcmpi(type, 'block')
    % Make sure it is subsystem that is not linked to a library
    block_type = get_param(sys,'BlockType');
    if ~strcmpi(block_type, 'SubSystem')
      error('Block %s is not a SubSystem', sys);
    end
    link_status = get_param(sys,'LinkStatus');
    if ~strcmpi(link_status, 'none')
      error('SubSystem block %s appears to be linked to a library', sys);
    end
  elseif strcmpi(type, 'block_diagram')
    % If it is not a library
    if strcmpi(get_param(sys, 'LibraryType'), 'None')
      fprintf('configuring solver for block diagram %s...\n', sys);
      xlConfigureSolver(sys);
    end
  else
    error('%s is not a block diagram or a block', sys);
  end
  
  % First, deal with the special cases of blocks whose names
  % have changed. These can cause broken library links which
  % will prevent the rest of this script finding these blocks.
  % modified list for library update 6/07/18
  special_blocks = {'xps_library/software_register', ...
                    'xps_library/software register', ...
                    'xps_library/Shared BRAM', ...
                    'xps_library/Shared_BRAM', ...
                    'xps_library/ten_Gbe_v2', ...
                    'xps_library/one_GbE', ...
                    'xps_library/forty_gbe', ...
                    'xps_library/hmc', ...
                    'xps_library/XAUI', ...
                    'xps_library/dram', ...
                    'xps_library/qdr', ...
                    'xps_library/ip', ...
                    'xps_library/dcp', ...
                    'xps_library/i2c', ...
                    'xps_library/gpio', ...
                    };
                
  for n = 1:length(special_blocks)
      blks = find_system(sys, 'LookUnderMasks', 'all', ...
        'SourceBlock', special_blocks{n});
      for m = 1:length(blks)
          if inside_unlinked_fringe(blks{m}, root), continue, end
          set_param(blks{m}, 'SourceBlock', ...
              casper_library_forwarding_table(special_blocks{n}));
      end
  end
  
  fprintf('searching for CASPER blocks to update in %s...', sys);

  ref_blks = find_system(sys, ...
      'RegExp', 'on', ...
      'LookUnderMasks', 'all', ...
      'FollowLinks', 'off', ...
      varargin{:}, ...
      'ReferenceBlock', '(casper|xps)_library');

  %fprintf('found %d blocks with ReferenceBlock\n', length(ref_blks));
  %for k = 1:length(ref_blks)
  %  fprintf('  %3d %s\n', k, ref_blks{k});
  %end
  
  anc_blks = find_system(sys, ...
      'RegExp', 'on', ...
      'LookUnderMasks', 'all', ...
      'FollowLinks', 'off', ...
      varargin{:}, ...
      'AncestorBlock', '(casper|xps)_library');

  %fprintf('found %d blocks with AncestorBlock\n', length(anc_blks));
  %for k = 1:length(anc_blks)
  %  fprintf('  %3d %s\n', k, anc_blks{k});
  %end

  % Include linked and copied legacy pipelines in either comment mode.
  % An explicit IncludeCommented option takes precedence over this default.
  options = varargin;
  if ~any(strcmpi(options(1:2:end), 'IncludeCommented'))
    options = [{'IncludeCommented', 'on'}, options];
  end
  source_options = options;
  if ~any(strcmpi(options(1:2:end), 'MaskType'))
    options = [options, {'MaskType', 'pipeline'}];
  end
  pipeline_blks = find_system(sys, 'RegExp', 'on', 'LookUnderMasks', 'all', 'FollowLinks', 'off', options{:});
  if ~any(strcmpi(source_options(1:2:end), 'SourceBlock'))
    source_options = [source_options, {'SourceBlock', '^casper_library(_delays|/Delays)/pipeline$'}];
  end
  source_pipelines = find_system(sys, 'RegExp', 'on', 'LookUnderMasks', 'all', 'FollowLinks', 'off', source_options{:});
  pipeline_blks = unique([pipeline_blks(:); source_pipelines(:)]);
  pipeline_blks = pipeline_blks(~cellfun(@(b) inside_unlinked_fringe(b, root), pipeline_blks));
  stage = cellfun(@legacy_pipeline, pipeline_blks);
  stage(~stage) = cellfun(@unresolved_modern_pipeline, pipeline_blks(~stage));
  pipeline_blks = pipeline_blks(stage);
  source_pipelines = source_pipelines(cellfun(@(b) ...
      strcmp(inactive_casper_source(b), 'casper_library_delays/pipeline'), source_pipelines));
  % A forwarded link can expose only SourceBlock. The shipped CORDIC
  % copy callbacks can leave only the mask identifying a fringe block.
  source_options = varargin;
  if ~any(strcmpi(source_options(1:2:end), 'SourceBlock'))
    source_options = [source_options, {'SourceBlock', '^casper_library(_delays|/Delays)/finedelay_fstop_prog(_cordic)?$'}];
  end
  source_fringe = find_system(sys, 'RegExp', 'on', 'LookUnderMasks', 'all', 'FollowLinks', 'off', source_options{:});
  mask_options = varargin;
  if ~any(strcmpi(mask_options(1:2:end), 'MaskType'))
    mask_options = [mask_options, {'MaskType', '^finedelay_fstop_prog(_cordic)?$'}];
  end
  mask_fringe = find_system(sys, 'RegExp', 'on', 'LookUnderMasks', 'all', 'FollowLinks', 'off', mask_options{:});
  fringe_blks = unique([source_fringe(:); mask_fringe(:)]);
  fringe_blks = fringe_blks(cellfun(@(b) ~isempty(fringe_library_source(b)), fringe_blks));
  blks = unique([ref_blks; anc_blks; pipeline_blks(:); source_pipelines(:); fringe_blks]);

  % Cull children covered by a selected owner. Disabled links can also
  % expose CASPER blocks inside an unselected user-library subsystem.
  keepers = true(size(blks));
  for k = 1:numel(blks)
    if inside_unlinked_fringe(blks{k}, root)
      keepers(k) = false;
      continue
    end
    parent = get_param(blks{k}, 'Parent');
    while ~isempty(parent) && ~strcmp(blks{k}, root)
      if any(strcmp(blks, parent))
        keepers(k) = false;
        break
      end
      if strcmp(parent, root), break, end
      parent = get_param(parent, 'Parent');
    end
  end
  blks = blks(keepers);

  fprintf('found %d\n', length(blks));

  % A structural initializer may configure every pipeline, even when another
  % kind of child is updated. Stage selected legacy and unresolved siblings first.
  pipelines = intersect(blks, pipeline_blks, 'stable');
  parents = cellfun(@(b) get_param(b, 'Parent'), pipelines, 'UniformOutput', false);
  for parent = unique(parents(:).', 'stable')
    group = pipelines(strcmp(parents, parent{1}));
    if strcmp(get_param(parent{1}, 'Type'), 'block') && strcmp(get_param(parent{1}, 'Mask'), 'on') && ...
        ~isempty(get_param(parent{1}, 'MaskInitialization'))
      fprintf('updating pipelines in %s...\n', parent{1});
      update_casper_block(group);
    else
      for k = 1:numel(group)
        fprintf('updating block %s...\n', group{k});
        update_casper_block(group{k});
      end
    end
  end
  remaining = setdiff(blks, pipelines, 'stable');
  for k = 1:numel(remaining)
    fprintf('updating block %s...\n', remaining{k});
    update_casper_block(remaining{k});
  end

  % Don't show done message for zero blocks
  if length(blks) > 0
    fprintf('done updating %d blocks in %s\n', length(blks), sys);
  end
end

function match = legacy_pipeline(blk)
match = strcmp(get_param(blk, 'Type'), 'block');
if ~match, return, end
[~, saved_names] = unresolved_casper_mask(blk);
mask_names = get_param(blk, 'MaskNames');
names = [mask_names(:); saved_names(:)];
status = get_param(blk, 'StaticLinkStatus');
match = ismember('latency', names) && ~ismember('csp_latency', names);
if ~match, return, end
switch status
    case 'inactive'
        source = inactive_casper_source(blk, get_param(blk, 'AncestorBlock'));
    case 'resolved'
        source = inactive_casper_source(blk, [], get_param(blk, 'ReferenceBlock'));
    case 'unresolved'
        if isfield(get_param(blk, 'ObjectParameters'), 'SourceBlock')
            source = inactive_casper_source(blk, [], [], get_param(blk, 'SourceBlock'));
        else
            source = inactive_casper_source(blk);
        end
    case 'none'
        match = is_unlinked_legacy_pipeline(blk);
        return
    otherwise
        source = inactive_casper_source(blk);
end
match = strcmp(casper_library_forwarding_table(source), 'casper_library_delays/pipeline');
end

function match = unresolved_modern_pipeline(blk)
match = strcmp(get_param(blk, 'Type'), 'block') && ...
    strcmp(get_param(blk, 'StaticLinkStatus'), 'unresolved') && ...
    strcmp(inactive_casper_source(blk), 'casper_library_delays/pipeline');
if ~match, return, end
[~, saved_names] = unresolved_casper_mask(blk);
mask_names = get_param(blk, 'MaskNames');
match = ismember('csp_latency', mask_names) || ismember('csp_latency', saved_names);
end

function match = inside_unlinked_fringe(blk, root)
% An unlinked fringe subsystem owns its contents, even when a search
% filter excludes the owner or its mask has been customized.
match = false;
if strcmp(blk, root), return, end
parent = get_param(blk, 'Parent');
while ~isempty(parent) && strcmp(get_param(parent, 'Type'), 'block')
    if ismember(get_param(parent, 'MaskType'), {'finedelay_fstop_prog', 'finedelay_fstop_prog_cordic'}) && ...
            ismember(get_param(parent, 'StaticLinkStatus'), {'none', 'inactive'})
        match = true;
        return
    end
    if strcmp(parent, root), return, end
    parent = get_param(parent, 'Parent');
end
end
