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


function adc_snap_init(blk, varargin)

try
  clog('adc_snap_init: pre same_state','trace');
  adc_resolution = str2double(get_param(blk, 'adc_resolution'));
  validateattributes(adc_resolution, {'numeric'}, {'scalar', 'real', 'finite', 'integer', 'positive'}, mfilename, 'adc_resolution');
  defaults = { ...
    'adc_resolution', adc_resolution, ...
    'block_name', blk, ...
  };
  state_args = {'defaults', defaults, 'drawing_version', 3, varargin{:}};
  if same_state(blk, state_args{:}), return, end
  clog('adc_snap_init: post same_state','trace');

  check_mask_type(blk, 'adc_snap');
  invalidate_state(blk);
  munge_block(blk, varargin{:});
  delete_lines(blk);

  gw_name = clear_name(blk);

  chips = {'a', 'b', 'c'};

  x =  0;
  y = 20;

  if adc_resolution <= 8
      outputwidth=8;
      binarypoint=7;
  else
      outputwidth=16;
      binarypoint=15;
  end
  gateway_binarypoint = binarypoint;
  if adc_resolution == 12
      % The live HDL port and snapshot BRAM share sign-extended 12-bit codes.
      gateway_binarypoint = 11;
  end

  for chip=1:3
    for channel=1:4
      port_num = num2str((chip-1)*4 + channel);
      inport_name  = sprintf('%s%d_sim', chips{chip}, channel);
      gateway_name = sprintf('%s_%s%d', gw_name, chips{chip}, channel);
      outport_name = sprintf('%s%d', chips{chip}, channel);

      inport_pos  = [x+ 20, y,   x+ 20+30, y+14];
      gateway_pos = [x+100, y-3, x+100+70, y+17];
      outport_pos = [x+210, y,   x+210+30, y+14];
      if adc_resolution == 12
        gateway_pos = gateway_pos + [55 0 55 0];
        outport_pos = outport_pos + [145 0 145 0];
      end

      reuse_block(blk, inport_name, 'built-in/inport', ...
        'Port', port_num, ...
        'Position', inport_pos);

      reuse_block(blk, gateway_name, 'xbsIndex_r4/Gateway In', ...
        'arith_type', 'Signed', ...
        'n_bits', num2str(outputwidth), ...
        'bin_pt', num2str(gateway_binarypoint), ...
        'Position', gateway_pos);

      reuse_block(blk, outport_name, 'built-in/outport', ...
        'Port', port_num, ...
        'Position', outport_pos);


      if adc_resolution == 12
        sim_double = [outport_name, '_sim_double'];
        clip = [outport_name, '_clip'];
        convert = [outport_name, '_convert'];
        % Represent both ADC rails exactly before the Gateway In quantizes.
        reuse_block(blk, sim_double, 'built-in/DataTypeConversion', ...
          'OutDataTypeStr', 'double', 'Position', [x+65, y-3, x+95, y+17]);
        reuse_block(blk, clip, 'built-in/Saturate', ...
          'LowerLimit', '-1', 'UpperLimit', '1-2^-11', 'OutDataTypeStr', 'double', ...
          'Position', [x+110, y-3, x+140, y+17]);
        reuse_block(blk, convert, 'xbsIndex_r4/Convert', ...
          'arith_type', 'Signed  (2''s comp)', ...
          'n_bits', num2str(outputwidth), 'bin_pt', num2str(binarypoint), ...
          'latency', '0', 'Position', [x+255, y-3, x+325, y+17]);
        add_line(blk, [inport_name, '/1'], [sim_double, '/1']);
        add_line(blk, [sim_double, '/1'], [clip, '/1']);
        add_line(blk, [clip, '/1'], [gateway_name, '/1']);
        add_line(blk, [gateway_name, '/1'], [convert, '/1']);
        h=add_line(blk, [convert, '/1'], [outport_name, '/1']);
      else
        add_line(blk, [inport_name, '/1'], [gateway_name, '/1']);
        h=add_line(blk, [gateway_name, '/1'], [outport_name, '/1']);
      end
      set_param(h, 'Name', outport_name);
      y = y + 50;
    end
  end
  clean_blocks(blk);

  save_state(blk, state_args{:});

  clog('adc_snap_init: exiting','trace');

catch ex
  dump_and_rethrow(ex);
end % try/catch
end % function
