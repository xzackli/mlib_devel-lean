% Initialize and configure the barrel switcher.
%
% barrel_switcher_init(blk, varargin)
%
% blk = The block to configure.
% varargin = {'varname', 'value', ...} pairs
% 
% Valid varnames for this block are:
% n_inputs = Number of inputs

%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%
%                                                                             %
%   Center for Astronomy Signal Processing and Electronics Research           %
%   http://seti.ssl.berkeley.edu/casper/                                      %
%   Copyright (C) 2007 Terry Filiba, Aaron Parsons                            %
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

function barrel_switcher_init(blk, varargin)

  clog('entering barrel_switcher_init', {'trace', 'barrel_switcher_init_debug'});

  % Declare any default values for arguments you might like.
  % reg_retiming is not an actual parameter of this block, but it is included
  % in defaults so that same_state will return false for blocks drawn prior to
  % adding reg_retiming='on' to some of the underlying Delay blocks.
  defaults = { ...
    'n_inputs', 1, ...
    'async', 'off', ...
    'reg_retiming', 'on', ...
    'draw_version', 3, ...
  };

  if same_state(blk, 'defaults', defaults, varargin{:}), return, end
  check_mask_type(blk, 'barrel_switcher')

  n_inputs = get_var('n_inputs', 'defaults', defaults, varargin{:});
  async = get_var('async', 'defaults', defaults, varargin{:});

  validateattributes(n_inputs, {'numeric', 'logical'}, {'scalar', 'real', 'finite', 'integer', 'nonnegative'}, ...
      'barrel_switcher_init', 'n_inputs');
  % Wrapped lane offsets must stay signed even for an unsigned mask value.
  n_inputs = double(n_inputs);
  munge_block(blk, varargin{:})
  delete_lines(blk);

  %default case for library storage
  if n_inputs == 0,
    clean_blocks(blk);
    save_state(blk, 'defaults', defaults, varargin{:});
    clog('exiting barrel_switcher_init', {'trace', 'barrel_switcher_init_debug'});
    return;
  end

  lanes = 2^n_inputs;
  reuse_block(blk, 'sel', 'built-in/inport', 'Position', [15 23 45 37], 'Port', '1');

  %
  % sync data path
  %

  reuse_block(blk, 'sync_in', 'built-in/inport',...
      'Position', [15 (lanes+1)*80+95 45 109+80*(lanes+1)], 'Port', '2');
  reuse_block(blk, 'sync_out', 'built-in/outport',...
      'Position', [135 (lanes+1)*80+95 165 109+80*(lanes+1)], 'Port', '1');
  reuse_block(blk, 'Delay_sync', 'xbsIndex_r4/Delay', ...
      'reg_retiming', 'on', 'latency', num2str(n_inputs), ...
      'Position', [75 (lanes+1)*80+95 105 109+80*(lanes+1)]);
  add_line(blk, 'sync_in/1', 'Delay_sync/1');
  add_line(blk, 'Delay_sync/1', 'sync_out/1');

  %
  % muxes
  %
  mux_name = @(lane, stage) sprintf('Mux%d_%d', lane, stage);

  for i=1:lanes,
      reuse_block(blk, ['In',num2str(i)], 'built-in/inport', 'Position', [15 i*80+95 45 109+80*i]);
      reuse_block(blk, ['Out',num2str(i)], 'built-in/outport', 'Position', [15+150*(n_inputs+1) 95+i*80 45+150*(n_inputs+1) 109+80*i]);
      for j=1:n_inputs,
          reuse_block(blk, mux_name(i, j), 'xbsIndex_r4/Mux', ...
              'latency', '1', 'Position', [15+150*j, 67+80*i, 40+150*j, 133+80*i]);
      end
  end
  for j=1:(n_inputs-1),
      reuse_block(blk, ['Delay', num2str(j)], 'xbsIndex_r4/Delay', ...
          'reg_retiming', 'on', 'Position', [15+150*j 15 45+150*j 45]);
  end
  if n_inputs > 1, add_line(blk, 'sel/1', 'Delay1/1');
  end
  for j=1:(n_inputs-2),
      delayname = ['Delay', num2str(j)];
      nextdelay = ['Delay', num2str(j+1)];
      add_line(blk, [delayname, '/1'], [nextdelay, '/1']);
  end
  % A Simulink line can have at most 1024 branches. Use parallel Slices
  % of the same delayed select bit so each Slice drives a bounded group.
  max_fanout = 1024;
  for j=1:n_inputs,
      select_src = 'sel/1';
      if j > 1
          select_src = sprintf('Delay%d/1', j-1);
      end
      x = 85 + 150*(j-1);
      for first_lane = 1:max_fanout:lanes
          group = 1 + floor((first_lane-1)/max_fanout);
          last_lane = min(first_lane+max_fanout-1, lanes);
          slicename = sprintf('Slice%d_%d', j, group);
          y = 91 + 80*(first_lane-1);
          reuse_block(blk, slicename, 'xbsIndex_r4/Slice', ...
              'Position', [x y x+45 y+28], 'bit1', ['-', num2str(j-1)]);
          add_line(blk, select_src, [slicename, '/1']);
          for i = first_lane:last_lane
              muxname = mux_name(i, j);
              add_line(blk, [slicename, '/1'], [muxname, '/1']);
          end
      end
  end
  for i=1:lanes,
      iport = ['In', num2str(i)];
      oport = ['Out', num2str(i)];
      firstmux = mux_name(i, 1);
      swmux = mux_name(1 + mod(i-1-lanes/2, lanes), 1);
      lastmux = mux_name(i, n_inputs);
      add_line(blk, [iport, '/1'], [firstmux, '/2']);
      add_line(blk, [iport, '/1'], [swmux, '/3']);
      add_line(blk, [lastmux, '/1'], [oport, '/1']);
  end
  for i=1:lanes,
      for j=1:(n_inputs-1)
          muxname = mux_name(i, j);
          nextmuxname = mux_name(i, j+1);
          add_line(blk, [muxname, '/1'], [nextmuxname, '/2']);
          shift = lanes / 2^(j+1);
          swmux = mux_name(1 + mod(i-1-shift, lanes), j+1);
          add_line(blk, [muxname, '/1'], [swmux, '/3']);
      end
  end

  %
  % data valid
  %

  if strcmp(async, 'on'),
    reuse_block(blk, 'en', 'built-in/inport',...
        'Position', [15 (lanes+2)*80+95 45 109+80*(lanes+2)], 'Port', num2str(lanes+3));
    reuse_block(blk, 'dvalid', 'built-in/outport',...
        'Position', [135 (lanes+2)*80+95 165 109+80*(lanes+2)], 'Port', num2str(lanes+2));
    reuse_block(blk, 'den', 'xbsIndex_r4/Delay', ...
        'reg_retiming', 'on', 'latency', num2str(n_inputs), ...
        'Position', [75 (lanes+2)*80+95 105 109+80*(lanes+2)]);
    add_line(blk, 'en/1', 'den/1');
    add_line(blk, 'den/1', 'dvalid/1');
  end

  clean_blocks(blk);

  save_state(blk, 'defaults', defaults, varargin{:});
  
  clog('exiting barrel_switcher_init', {'trace', 'barrel_switcher_init_debug'});

end %function

