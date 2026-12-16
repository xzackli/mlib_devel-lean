%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%
%                                                                             %
%   Center for Astronomy Signal Processing and Electronics Research           %
%   http://casper.berkeley.edu                                                %
%   Copyright (C) 2010 William Mallard                                        %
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

function caddsub_dsp48e_init (blk, varargin)
% Initialize and configure a cmult_dsp48e block.
%
% caddsub_dsp48e_init(blk, varargin)
%
% blk = The block to configure.
% varargin = {'varname', 'value', ...} pairs.
%
% Valid varnames:
% * n_bits_a
% * bin_pt_a
% * n_bits_b
% * bin_pt_b
% * mode

% Set default vararg values.
defaults = { ...
  'mode', 'Addition', ...
  'n_bits_a', 18, ...
  'bin_pt_a', 17, ...
  'n_bits_b', 8, ...
  'bin_pt_b', 7, ...
  'full_precision', 'on', ...
  'n_bits_c', 19, ...
  'bin_pt_c', 17, ...
  'quantization', 'Truncate', ...
  'overflow', 'Wrap', ...
  'cast_latency', 0, ...
  'draw_version', 2, ...
};

% Retrieve input fields.
mode = get_var('mode', 'defaults', defaults, varargin{:});
n_bits_a = get_var('n_bits_a', 'defaults', defaults, varargin{:});
bin_pt_a = get_var('bin_pt_a', 'defaults', defaults, varargin{:});
n_bits_b = get_var('n_bits_b', 'defaults', defaults, varargin{:});
bin_pt_b = get_var('bin_pt_b', 'defaults', defaults, varargin{:});
full_precision = get_var('full_precision', 'defaults', defaults, varargin{:});
quantization = get_var('quantization', 'defaults', defaults, varargin{:});
overflow = get_var('overflow', 'defaults', defaults, varargin{:});
cast_latency = get_var('cast_latency', 'defaults', defaults, varargin{:});

% Validate input fields.
n_bits_a = mask_integer(n_bits_a, 'n_bits_a');
n_bits_b = mask_integer(n_bits_b, 'n_bits_b');
bin_pt_a = mask_integer(bin_pt_a, 'bin_pt_a');
bin_pt_b = mask_integer(bin_pt_b, 'bin_pt_b');
cast_latency = mask_integer(cast_latency, 'cast_latency', 'nonnegative');

if (n_bits_a < 1),
  errordlg([blk, ': Input ''a'' bit width must be greater than 0.']);
  return
end

if (n_bits_b < 1),
  errordlg([blk, ': Input ''b'' bit width must be greater than 0.']);
  return
end

if (bin_pt_a < 0),
  errordlg([blk, ': Input ''a'' binary point must be nonnegative.']);
  return
end

if (bin_pt_b < 0),
  errordlg([blk, ': Input ''b'' binary point must be nonnegative.']);
  return
end

if (bin_pt_a > n_bits_a),
  errordlg([blk, ': Input ''a'' binary point cannot exceed bit width.']);
  return
end

if (bin_pt_b > n_bits_b),
  errordlg([blk, ': Input ''b'' binary point cannot exceed bit width.']);
  return
end

% Calculate bit widths and binary points.

max_non_frac = max(n_bits_a - bin_pt_a, n_bits_b - bin_pt_b);
max_bin_pt = max(bin_pt_a, bin_pt_b);

if strcmp(full_precision, 'on'),
  n_bits_out = max_non_frac + max_bin_pt + 1;
  bin_pt_out = max_bin_pt;
  bin_pt_tmp = 24 - (max_non_frac + 1);
else,
  n_bits_out = get_var('n_bits_c', 'defaults', defaults, varargin{:});
  bin_pt_out = get_var('bin_pt_c', 'defaults', defaults, varargin{:});
  n_bits_out = mask_integer(n_bits_out, 'n_bits_c', 'positive');
  bin_pt_out = mask_integer(bin_pt_out, 'bin_pt_c', 'nonnegative', '<=', n_bits_out);
  bin_pt_tmp = 24 - (max_non_frac + 2);
end

% Validate derived values.

if (n_bits_out > 24),
  errordlg([blk, ': Output bit width cannot exceed 24 bits real/imag. ', ...
    'Current settings require ', num2str(n_bits_out), ' bits.']);
  return
end

quantization = validatestring(quantization, ...
  {'Truncate', 'Round  (unbiased: +/- Inf)', 'Round  (unbiased: Even Values)'}, mfilename, 'quantization');
overflow = validatestring(overflow, {'Wrap', 'Saturate', 'Flag as error'}, mfilename, 'overflow');
if strcmp(mode, 'Addition'),
  alumode = '0';
elseif strcmp(mode, 'Subtraction'),
  alumode = '3';
else,
  errordlg([blk, ': Invalid add/sub mode.']);
  return
end

if same_state(blk, 'defaults', defaults, varargin{:}), return, end
check_mask_type(blk, 'caddsub_dsp48e');
munge_block(blk, varargin{:});

% Preserve the mask parameter snapshot, but force a retry if a child fails.
ud = get_param(blk, 'UserData');
if isstruct(ud) && isfield(ud, 'state')
  ud.state = [];
  set_param(blk, 'UserData', ud);
end

% Update sub-block parameters.
set_param([blk, '/realign_a_re'], ...
  'bin_pt', num2str(bin_pt_tmp));
set_param([blk, '/realign_a_im'], ...
  'bin_pt', num2str(bin_pt_tmp));
set_param([blk, '/realign_b_re'], ...
  'bin_pt', num2str(bin_pt_tmp));
set_param([blk, '/realign_b_im'], ...
  'bin_pt', num2str(bin_pt_tmp));

set_param([blk, '/alumode'], 'const', alumode);

set_param([blk, '/reinterp_c_re'], ...
  'bin_pt', num2str(bin_pt_tmp));
set_param([blk, '/reinterp_c_im'], ...
  'bin_pt', num2str(bin_pt_tmp));
set_param([blk, '/cast_c_re'], ...
  'n_bits', num2str(n_bits_out), ...
  'bin_pt', num2str(bin_pt_out), ...
  'quantization', quantization, ...
  'overflow', overflow, ...
  'latency', num2str(cast_latency));
set_param([blk, '/cast_c_im'], ...
  'n_bits', num2str(n_bits_out), ...
  'bin_pt', num2str(bin_pt_out), ...
  'quantization', quantization, ...
  'overflow', overflow, ...
  'latency', num2str(cast_latency));

% Set attribute format string (block annotation).
annotation_fmt = '%d_%d + %d_%d ==> %d_%d\nMode=%s\nLatency=%d';
annotation = sprintf(annotation_fmt, ...
  n_bits_a, bin_pt_a, ...
  n_bits_b, bin_pt_b, ...
  n_bits_out, bin_pt_out, ...
  mode, 2+cast_latency);
set_param(blk, 'AttributesFormatString', annotation);

% Save block state to stop repeated init script runs.
save_state(blk, 'defaults', defaults, varargin{:});

