% mixer_init(blk, varargin)
%
% blk = The block to initialize.
% varargin = {'varname', 'value', ...} pairs
%
% Valid varnames for this block are:
% freq_div = The (power of 2) denominator of the mixing frequency.
% freq = The numerator of the mixing frequency
% nstreams = The number of parallel streams provided
% n_bits = The bitwidth of samples out
% bram_latency = The latency of sine/cos lookup table
% mult_latency = The latency of mixer multiplier

%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%
%                                                                             %
%   Center for Astronomy Signal Processing and Electronics Research           %
%   http://seti.ssl.berkeley.edu/casper/                                      %
%   Copyright (C) 2006 David MacMahon, Aaron Parsons                          %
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

function mixer_init(blk, varargin)

% Declare any default values for arguments you might like.
defaults = {'n_bits', 8, 'bram_latency', 2, 'mult_latency', 3, 'init_version', 4};
check_mask_type(blk, 'mixer');
if same_state_exact(blk, 'defaults', defaults, varargin{:}), return, end
freq_div      = get_var('freq_div','defaults', defaults, varargin{:});
freq          = get_var('freq','defaults', defaults, varargin{:});
nstreams      = get_var('nstreams','defaults', defaults, varargin{:});
n_bits        = get_var('n_bits','defaults', defaults, varargin{:});
bram_latency  = get_var('bram_latency','defaults', defaults, varargin{:});
mult_latency  = get_var('mult_latency','defaults', defaults, varargin{:});

validateattributes(nstreams, {'numeric'}, {'scalar', 'real', 'finite', 'integer', 'nonnegative'}, ...
    mfilename, 'number of input streams');
if nstreams == 0,
  munge_block(blk, varargin{:});
  delete_lines(blk);
  clean_blocks(blk);
  set_param(blk,'AttributesFormatString','');
  save_state(blk, 'defaults', defaults, varargin{:});
  return;
end

validateattributes(n_bits, {'numeric'}, {'scalar', 'real', 'finite', 'integer', 'positive'}, ...
    mfilename, 'coefficient bit width');
validateattributes(freq, {'numeric'}, {'scalar', 'real', 'finite', 'integer', 'nonnegative'}, ...
    mfilename, 'frequency factor');
validateattributes(freq_div, {'numeric'}, {'scalar', 'real', 'finite', 'integer', 'positive'}, ...
    mfilename, 'frequency divisor');
validateattributes(bram_latency, {'numeric'}, {'scalar', 'real', 'finite', 'integer', 'nonnegative'}, ...
    mfilename, 'BRAM latency');
validateattributes(mult_latency, {'numeric'}, {'scalar', 'real', 'finite', 'integer', 'nonnegative'}, ...
    mfilename, 'multiplier latency');
counter_step = dds_counter_params(nstreams, freq, freq_div, mfilename, ...
    'InvalidStreamCount', 'The number of inputs must be a power of two.');
if counter_step ~= 0 && bram_latency == 0
    error('mixer_init:InvalidBramLatency', ...
        'An oscillating DDS requires at least one clock of block RAM latency.');
end
nstreams = double(nstreams);
bram_latency = double(bram_latency);
mult_latency = double(mult_latency);

% Match the phase/data alignment at the original two-clock DDS latency.
% Sync continues to lead the corresponding data by one clock.
data_delay = 0;
coefficient_delay = 0;
if counter_step ~= 0
    data_delay = max(0, bram_latency - 2);
    coefficient_delay = max(0, 2 - bram_latency);
end

munge_block(blk, varargin{:});
delete_lines(blk);

reuse_block(blk, 'sync', 'built-in/inport', ...
    'Position', [50 20 80 35], 'Port', '1');
sync_source = 'sync/1';
sync_latency = mult_latency + data_delay;
if sync_latency > 0
    reuse_block(blk, 'delay', 'xbsIndex_r4/Delay', ...
        'latency', num2str(sync_latency), 'Position', [190 20 220 50]);
    add_line(blk, sync_source, 'delay/1');
    sync_source = 'delay/1';
end
reuse_block(blk, 'sync_out', 'built-in/outport', ...
    'Position', [250 20 280 35], 'Port', '1');
add_line(blk, sync_source, 'sync_out/1');

reuse_block(blk, 'dds', 'casper_library_downconverter/dds', ...
    'Position', [20 100 80 100+30*nstreams], 'num_lo', dds_integer_expression(nstreams), ...
    'freq', dds_integer_expression(freq), 'freq_div', dds_integer_expression(freq_div), ...
    'n_bits', num2str(n_bits), 'csp_latency', num2str(bram_latency));

if counter_step ~= 0
    add_line(blk, 'sync/1', 'dds/1');
end

for i=1:nstreams,
    rcmult = ['rcmult',num2str(i)];
    din = ['din',num2str(i)];
    real = ['real',num2str(i)];
    imag = ['imag',num2str(i)];
    reuse_block(blk, din, 'built-in/inport', ...
        'Position', [130 i*80-10 160 5+80*i], 'Port', num2str(i+1));
    reuse_block(blk, real, 'built-in/outport', ...
        'Position', [330 i*80-10 360 5+80*i], 'Port', num2str(2*i));
    reuse_block(blk, imag, 'built-in/outport', ...
        'Position', [330 i*80+25 360 40+80*i], 'Port', num2str(2*i+1));
    reuse_block(blk, rcmult, 'casper_library_downconverter/rcmult', ...
        'Position', [230 i*80-10 280 50+80*i], 'mult_latency', num2str(mult_latency));
    if mult_latency == 0
        rcmult_init([blk,'/',rcmult], 'mult_latency', mult_latency);
    end
    data_source = [din,'/1'];
    if data_delay > 0
        din_delay = ['din_delay',num2str(i)];
        reuse_block(blk, din_delay, 'xbsIndex_r4/Delay', ...
            'latency', num2str(data_delay), 'Position', [180 i*80-10 210 i*80+5]);
        add_line(blk, data_source, [din_delay,'/1']);
        data_source = [din_delay,'/1'];
    end
    add_line(blk, data_source, [rcmult,'/1']);
    for component = 1:2
        port = (i-1)*2 + component;
        coefficient_source = ['dds/',num2str(port)];
        if coefficient_delay > 0
            delay_name = ['dds_coefficient_delay',num2str(port)];
            top = 80*i + 22*(component-1);
            reuse_block(blk, delay_name, 'xbsIndex_r4/Delay', ...
                'latency', num2str(coefficient_delay), 'Position', [100 top 120 top+15]);
            add_line(blk, coefficient_source, [delay_name,'/1']);
            coefficient_source = [delay_name,'/1'];
        end
        add_line(blk, coefficient_source, [rcmult,'/',num2str(component+1)]);
    end
    add_line(blk, [rcmult,'/1'], [real,'/1']);
    add_line(blk, [rcmult,'/2'], [imag,'/1']);
end

% When finished drawing blocks and lines, remove all unused blocks.
clean_blocks(blk);

% Set attribute format string (block annotation)
annotation=sprintf('lo at -%d/%d',freq, freq_div);
set_param(blk,'AttributesFormatString',annotation);

save_state(blk, 'defaults', defaults, varargin{:});
