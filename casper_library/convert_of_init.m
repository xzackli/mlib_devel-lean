% Bit width conversion in 2's complement data with indication of
% over/underflow
%
% convert_of_init(blk, varargin)
% 
% blk = The block to initialise
% varargin = {'varname', 'value', ...} pairs
% 
% Valid varnames for this block are:
%
% bit_width_i = Total bit width of input data
% binary_point_i = Number of fractional bits in input data
% bit_width_o = Total bit width of output data
% binary_point_o = Number of fractional bits in output data
% quantization = Quantization strategy during conversion
% overflow = Overflow strategy during conversion
% latency = Latency during conversion process

%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%
%                                                                             %
%   Center for Astronomy Signal Processing and Electronics Research           %
%   http://seti.ssl.berkeley.edu/casper/                                      %
%   Copyright (C) 2008 Andrew Martens                                         %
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

function convert_of_init(blk,varargin)

defaults = { ...
  'drawing_revision', 2, ...
  'drawing_version', 2, ...
  'bit_width_i', 0, ...
  'binary_point_i', 2, ...
  'quantization', 'Truncate', ...
  'overflow', 'Wrap', ...
  'bit_width_o', 8, ...
  'binary_point_o', 7, ...
  'latency',2, ...
};
check_mask_type(blk, 'convert_of');

bit_width_i = get_var('bit_width_i', 'defaults', defaults, varargin{:});
binary_point_i = get_var('binary_point_i', 'defaults', defaults, varargin{:});
quantization = get_var('quantization', 'defaults', defaults, varargin{:});
overflow = get_var('overflow', 'defaults', defaults, varargin{:});
bit_width_o = get_var('bit_width_o', 'defaults', defaults, varargin{:});
binary_point_o = get_var('binary_point_o', 'defaults', defaults, varargin{:});
latency = get_var('latency', 'defaults', defaults, varargin{:});

% Reinterpret and Convert require a fixed-point width up to 4096 and
% a nonnegative binary point no greater than the corresponding width.
width_attr = {'scalar', 'real', 'finite', 'integer', 'nonnegative'};
validateattributes(bit_width_i, {'numeric'}, width_attr, mfilename, 'bit_width_i');
validateattributes(bit_width_o, {'numeric'}, width_attr, mfilename, 'bit_width_o');
empty_format = bit_width_i == 0 || bit_width_o == 0;
if ~empty_format
  if bit_width_i > 4096 || bit_width_o > 4096
    error('casper:convert_of:FormatWidth', 'Fixed-point widths must be at most 4096 bits.');
  end
  point_attr = {'scalar', 'real', 'finite', 'integer', 'nonnegative'};
  validateattributes(binary_point_i, {'numeric'}, [point_attr, {'<=', double(bit_width_i)}], mfilename, 'binary_point_i');
  validateattributes(binary_point_o, {'numeric'}, [point_attr, {'<=', double(bit_width_o)}], mfilename, 'binary_point_o');
end

state_args = {'defaults', defaults, 'draw_version', 3, varargin{:}};
if same_state(blk, state_args{:}), return, end
munge_block(blk, varargin{:});
delete_lines(blk);

if empty_format
  clean_blocks(blk);
  set_param(blk, 'AttributesFormatString', '');
  save_state(blk, state_args{:});
  return;
end

% The saved mask uses a lower-case spelling of Even Values and displays Error.
if strcmpi(quantization, 'Round  (unbiased: Even Values)')
  quantization = 'Round  (unbiased: Even Values)';
elseif strcmpi(quantization, 'Truncate')
  quantization = 'Truncate';
end
if strcmpi(overflow, 'Error') || strcmpi(overflow, 'Flag as error')
  overflow = 'Flag as error';
elseif strcmpi(overflow, 'Wrap')
  overflow = 'Wrap';
elseif strcmpi(overflow, 'Saturate')
  overflow = 'Saturate';
end

reuse_block(blk, 'din', 'built-in/inport', 'Port', '1', 'Position', [50 108 80 122]);
reuse_block(blk, 'dout', 'built-in/outport', 'Port', '1', 'Position', [530 108 560 122]);
reuse_block(blk, 'of', 'built-in/outport', 'Port', '2', 'Position', [530 188 560 202]);

signed_type = 'Signed  (2''s comp)';
constant_type = 'Signed (2''s comp)';
reuse_block(blk, 'convert', 'xbsIndex_r4/Convert', ...
  'arith_type', signed_type, 'n_bits', num2str(bit_width_o), 'bin_pt', num2str(binary_point_o), ...
  'quantization', quantization, 'overflow', overflow, ...
  'latency', num2str(latency), 'pipeline', 'on', ...
  'Position', [275 100 320 130]);
add_line(blk, 'din/1', 'convert/1');
add_line(blk, 'convert/1', 'dout/1');

% Signed-input detector. The high field must be a sign extension.
% bus_convert handles unsigned inputs before dispatching to this block.
shift = double(binary_point_o) - double(binary_point_i);
wb_lost = double(bit_width_i) - double(bit_width_o) + shift;
of_source = 'din/1';
of_latency = latency;

if shift < 0 && ~strcmp(quantization, 'Truncate')
  % Keep a carry bit for rounding. Two bits cover rounding to -1, 0 or 1
  % when the shift discards even the original sign bit.
  rounded_width = max(2, double(bit_width_i) + shift + 1);
  wb_lost = rounded_width - double(bit_width_o);
  if wb_lost > 0
    reuse_block(blk, 'signed_input', 'xbsIndex_r4/Reinterpret', ...
      'force_arith_type', 'on', 'arith_type', signed_type, ...
      'force_bin_pt', 'on', 'bin_pt', num2str(binary_point_i), ...
      'Position', [105 185 150 205]);
    reuse_block(blk, 'rounded', 'xbsIndex_r4/Convert', ...
      'arith_type', signed_type, 'n_bits', num2str(rounded_width), 'bin_pt', num2str(binary_point_o), ...
      'quantization', quantization, 'overflow', 'Wrap', ...
      'latency', num2str(latency), 'pipeline', 'on', ...
      'Position', [175 185 220 205]);
    add_line(blk, 'din/1', 'signed_input/1');
    add_line(blk, 'signed_input/1', 'rounded/1');
    of_source = 'rounded/1';
    of_latency = 0;
  end
end

if wb_lost <= 0
  reuse_block(blk, 'never', 'xbsIndex_r4/Constant', ...
    'gui_display_data_type', 'Boolean', 'arith_type', 'Boolean', ...
    'const', '0', 'explicit_period', 'on', 'period', '1', ...
    'Position', [415 182 470 208]);
  add_line(blk, 'never/1', 'of/1');
else
  reuse_block(blk, 'zero', 'xbsIndex_r4/Constant', ...
    'gui_display_data_type', 'Fixed-point', 'arith_type', constant_type, ...
    'const', '0', 'n_bits', '2', 'bin_pt', '0', 'Position', [305 223 345 243]);

  if shift >= bit_width_o
    % All destination bits are implicit zeros. Only a zero input can fit.
    reuse_block(blk, 'raw_input', 'xbsIndex_r4/Reinterpret', ...
      'force_arith_type', 'on', 'arith_type', signed_type, ...
      'force_bin_pt', 'on', 'bin_pt', '0', 'Position', [245 185 280 205]);
    reuse_block(blk, 'nonzero', 'xbsIndex_r4/Relational', ...
      'mode', 'a!=b', 'latency', num2str(of_latency), 'Position', [415 182 470 208]);
    add_line(blk, 'din/1', 'raw_input/1');
    add_line(blk, 'raw_input/1', 'nonzero/1');
    add_line(blk, 'zero/1', 'nonzero/2');
    add_line(blk, 'nonzero/1', 'of/1');
  else
    % The high field includes the retained sign bit. Fitting the signed
    % destination is equivalent to this field lying between -1 and 0.
    reuse_block(blk, 'high_bits', 'xbsIndex_r4/Slice', ...
      'mode', 'Upper Bit Location + Width', 'bit1', '0', 'base1', 'MSB of Input', ...
      'nbits', num2str(wb_lost+1), 'Position', [245 185 280 205]);
    reuse_block(blk, 'signed_high', 'xbsIndex_r4/Reinterpret', ...
      'force_arith_type', 'on', 'arith_type', signed_type, ...
      'force_bin_pt', 'on', 'bin_pt', '0', 'Position', [305 185 345 205]);
    add_line(blk, of_source, 'high_bits/1');
    add_line(blk, 'high_bits/1', 'signed_high/1');

    reuse_block(blk, 'minus_one', 'xbsIndex_r4/Constant', ...
      'gui_display_data_type', 'Fixed-point', 'arith_type', constant_type, ...
      'const', '-1', 'n_bits', '2', 'bin_pt', '0', 'Position', [305 260 345 280]);
    reuse_block(blk, 'too_high', 'xbsIndex_r4/Relational', ...
      'mode', 'a>b', 'latency', '0', 'Position', [370 205 405 240]);
    reuse_block(blk, 'too_low', 'xbsIndex_r4/Relational', ...
      'mode', 'a<b', 'latency', '0', 'Position', [370 245 405 280]);
    add_line(blk, 'signed_high/1', 'too_high/1');
    add_line(blk, 'signed_high/1', 'too_low/1');
    add_line(blk, 'zero/1', 'too_high/2');
    add_line(blk, 'minus_one/1', 'too_low/2');

    reuse_block(blk, 'overflow', 'xbsIndex_r4/Logical', ...
      'precision', 'Full', 'inputs', '2', 'logical_function', 'OR', ...
      'latency', num2str(of_latency), 'Position', [445 215 485 260]);
    add_line(blk, 'too_high/1', 'overflow/1');
    add_line(blk, 'too_low/1', 'overflow/2');
    add_line(blk, 'overflow/1', 'of/1');
  end
end

clean_blocks(blk);

fmtstr = sprintf('[%d,%d]->[%d,%d]', bit_width_i, binary_point_i, bit_width_o, binary_point_o);
set_param(blk, 'AttributesFormatString', fmtstr);

save_state(blk, state_args{:});
