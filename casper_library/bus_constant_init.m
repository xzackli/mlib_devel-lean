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

function bus_constant_init(blk, varargin)
  log_group = 'bus_constant_init_debug';

  clog('entering bus_constant_init', {log_group, 'trace'});
  defaults = { ...
    'drawing_revision', 3, ...
    'values', [1 1 1], ...
    'n_bits', [8 8 1], ...
    'bin_pts', [7 0 0], ...
    'types', [1 0 2]};
  
  check_mask_type(blk, 'bus_constant');


  xpos = 50; xinc = 80;
  ypos = 50; yinc = 50;

  port_w = 30; port_d = 14;
  con_w = 100; con_d = 25;
  bus_create_w = 80;

  values        = get_var('values', 'defaults', defaults, varargin{:});
  n_bits        = get_var('n_bits', 'defaults', defaults, varargin{:});
  bin_pts       = get_var('bin_pts', 'defaults', defaults, varargin{:});
  types         = get_var('types', 'defaults', defaults, varargin{:});


  % Use the same exact literals for the drawing and its cache key.
  literals = arrayfun(@constant_literal, values, 'UniformOutput', false);
  state_args = {'defaults', defaults, 'constant_literals', literals, varargin{:}};

  %default state, do nothing 
  if isempty(values),
    if same_state(blk, state_args{:}), return, end %if
    % Clear only the success marker before changing the graph.
    user_data = get_param(blk, 'UserData');
    if isstruct(user_data) && isfield(user_data, 'state')
      user_data.state = [];
      set_param(blk, 'UserData', user_data);
    end
    munge_block(blk, varargin{:});
    delete_lines(blk);
    clean_blocks(blk);
    save_state(blk, state_args{:});  % Save and back-populate mask parameter values
    clog('exiting bus_constant_init', {log_group, 'trace'});
    return;
  end %if

  if ~all(cellfun(@isvector, {values, n_bits, bin_pts, types}))
    error('Lane descriptors must be nonempty vectors');
  end
  literals = reshape(literals, 1, []);
  n_bits = reshape(n_bits, 1, []);
  bin_pts = reshape(bin_pts, 1, []);
  types = reshape(types, 1, []);

  invalid = find(~ismember(types, 0:2), 1);
  if ~isempty(invalid)
    error('Invalid types at lane %d: %g', invalid, types(invalid));
  end

  lenv = length(values); lenb = length(n_bits); lenp = length(bin_pts); lent = length(types);
  in = [lenv, lenb, lenp, lent];  

  comps = unique(in);
  %if have more than 2 unique components or have two but one isn't 1
  if ((length(comps) > 2) | (length(comps) == 2 && comps(1) ~= 1)),
    error('conflicting component sizes');
  end %if
  
  comp_in = max(in);

  %replicate items if needed for a input
  literals  = repmat(literals, 1, comp_in/lenv);
  n_bits    = repmat(n_bits, 1, comp_in/lenb);
  bin_pts   = repmat(bin_pts, 1, comp_in/lenp);
  types     = repmat(types, 1, comp_in/lent);
  
  if same_state(blk, state_args{:}), return, end %if
  % Clear only the success marker before changing the graph.
  user_data = get_param(blk, 'UserData');
  if isstruct(user_data) && isfield(user_data, 'state')
    user_data.state = [];
    set_param(blk, 'UserData', user_data);
  end
  munge_block(blk, varargin{:});
  delete_lines(blk);

  len = length(n_bits);

  ypos_tmp = ypos + yinc/2;
  xpos = xpos + con_w/2;
  
  %constant layer
  for index = 1:len,
    if types(index) == 0, arith_type = 'Unsigned';
    elseif types(index) == 1, arith_type = 'Signed (2''s comp)';
    elseif types(index) == 2, arith_type = 'Boolean';
    end

    reuse_block(blk, ['constant', num2str(index-1)], 'xbsIndex_r4/Constant', ...
      'const', literals{index}, 'arith_type', arith_type, ...
      'n_bits', num2str(n_bits(index)), 'bin_pt', num2str(bin_pts(index)), ...
      'explicit_period', 'on', 'period', '1', ... 
      'Position', [xpos-con_w/2 ypos_tmp-con_d/2 xpos+con_w/2 ypos_tmp+con_d/2]);
    
    ypos_tmp = ypos_tmp + yinc;
  end %for 

  xpos = xpos + xinc + con_w/2;
 
  %create bus
  ypos_tmp = ypos + yinc*len/2;
  xpos = xpos + bus_create_w/2;

  reuse_block(blk, 'bus_create', 'casper_library_flow_control/bus_create', ...
    'inputNum', num2str(len), ...
    'Position', [xpos-bus_create_w/2 ypos_tmp-yinc*len/2 xpos+bus_create_w/2 ypos_tmp+yinc*len/2]);
  
  for index = 0:len-1,
    add_line(blk, ['constant',num2str(index),'/1'], ['bus_create/',num2str(index+1)]);
  end %for
  
  xpos = xpos + xinc + bus_create_w/2;

  %output port/s
  xpos = xpos + port_w/2;
  ypos_tmp = ypos + yinc*len/2;
  reuse_block(blk, 'dout', 'built-in/outport', ...
    'Port', '1', 'Position', [xpos-port_w/2 ypos_tmp-port_d/2 xpos+port_w/2 ypos_tmp+port_d/2]);
  add_line(blk, ['bus_create/1'], ['dout/1']);
  ypos_tmp = ypos_tmp + yinc + port_d/2;  

  % When finished drawing blocks and lines, remove all unused blocks.
  clean_blocks(blk);

  save_state(blk, state_args{:});  % Save and back-populate mask parameter values

  clog('exiting bus_constant_init', {log_group, 'trace'});

end %function bus_constant_init

function literal = constant_literal(value)
  if isa(value, 'double')
    literal = mat2str(value, 17);
  elseif isa(value, 'single')
    literal = mat2str(double(value), 17);
  elseif isa(value, 'uint64') || isa(value, 'int64')
    % Each decimal limb is exact in the legacy MATLAB parser.
    bits = typecast(value, 'uint64');
    high = uint32(bitshift(bits, -32));
    low = uint32(bitand(bits, uint64(4294967295)));
    literal = sprintf('bitor(bitshift(uint64(%u),32),uint64(%u))', high, low);
    if isa(value, 'int64')
      literal = ['typecast(', literal, ',''int64'')'];
    end
  else
    literal = mat2str(value);
  end
end
