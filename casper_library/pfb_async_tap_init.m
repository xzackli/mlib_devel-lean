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

function pfb_async_tap_init(blk, varargin)
% Initialize and configure the taps of the asynchronous Polyphase Filter Bank.
%
% pfb_async_tap_init(blk, varargin)
%
% blk = The block to configure.
% varargin = {'varname', 'value', ...} pairs
% 
% Valid varnames for this block are:
% pfb_bits = The size of the PFB
% coeff_bits = Bitwidth of coefficients.
% total_taps = Total number of taps in the PFB
% data_in_bits = Input bitwidth
% mult_latency = Latency through each multiplier
% bram_latency = Latency through each BRAM.
% simul_bits = The number of parallel inputs
% fwidth = Scaling of the width of each PFB channel
% async = Enable the block to take a valid signal

% Declare any default values for arguments you might like.
defaults = {'block_version', 7};
check_mask_type(blk, 'tap_async');

total_taps = get_var('total_taps', 'defaults', defaults, varargin{:});
this_tap = get_var('this_tap', 'defaults', defaults, varargin{:});
use_hdl = get_var('use_hdl','defaults', defaults, varargin{:});
use_embedded = get_var('use_embedded','defaults', defaults, varargin{:});
%async = get_var('async','defaults', defaults, varargin{:});
debug_mode = get_var('debug_mode','defaults', defaults, varargin{:});

validateattributes(total_taps, {'numeric','logical'}, {'scalar', 'real', 'finite', 'integer', 'positive'});
total_taps = double(total_taps);
validateattributes(this_tap, {'numeric','logical'}, {'scalar', 'real', 'finite', 'integer', 'positive'}, ...
    mfilename, 'this_tap');
this_tap = double(this_tap);
if this_tap >= total_taps
    error('pfb_async_tap_init: this_tap must be less than total_taps');
end
% A direct redraw may omit geometry that the public mask normally passes.
for name = {'pfb_bits', 'simul_bits', 'bram_latency'}
    if ~any(strcmp(varargin(1:2:end), name{1}))
        varargin = [varargin, {name{1}, eval_param(blk, name{1})}];
    end
end
if same_state(blk, 'defaults', defaults, varargin{:}), return, end
munge_block(blk, varargin{:});

% Remove only the legacy sync-delay child, even in a tap named sync_delay.
old_sync = getSimulinkBlockHandle([blk,'/sync_delay']);
if old_sync ~= -1
    if ~strcmp(get_param(old_sync, 'Parent'), blk) || ...
            ~strcmp(get_param(old_sync, 'MaskType'), 'sync_delay')
        error('pfb_async_tap_init: unexpected block at %s/sync_delay', blk);
    end
    remove_child(blk, 'sync_delay');
end
% Remove superseded marker and valid-enabled read pipelines on redraw.
for name = {'sync_fill_one', 'sync_fill', 'sync_enable', 'accepted_sync_delay', 'accepted_sync', ...
            'held_data', 'held_coeff', 'read_filled', 'read_valid', 'product_valid', 'held_product', ...
            'sync_read_delay', 'shallow_sync'}
    remove_child(blk, name{1});
end

pfb_bits = double(get_var('pfb_bits', 'defaults', defaults, varargin{:}));
simul_bits = double(get_var('simul_bits', 'defaults', defaults, varargin{:}));
bram_latency = double(get_var('bram_latency', 'defaults', defaults, varargin{:}));
depth = 2^(pfb_bits - simul_bits);
remaining_taps = total_taps - this_tap;

set_param([blk,'/addr_ctr'], 'en', 'on', 'n_bits', num2str(pfb_bits-simul_bits));
set_param([blk,'/Single Port RAM'], 'depth', num2str(depth));
connect_input(blk, 'dvin', 'addr_ctr', 1);
for name = {'Single Port RAM', 'Delay1', 'Delay2'}
    set_param([blk,'/',name{1}], 'latency', num2str(bram_latency), 'en', 'off');
end

% At full rate the frame marker is delayed by one tap depth.
marker = 'sync';
if this_tap == 1
    % A sync during an input gap belongs to the next accepted sample.
    reuse_block(blk, 'sync_request', 'xbsIndex_r4/Logical', ...
        'logical_function', 'OR', 'inputs', '2', 'latency', '0', 'Position', [180 315 215 345]);
    reuse_block(blk, 'sync_pending', 'xbsIndex_r4/Delay', 'latency', '1', ...
        'rst', 'on', 'en', 'off', 'Position', [110 355 150 385]);
    connect_input(blk, 'sync', 'sync_request', 1);
    connect_input(blk, 'sync_pending', 'sync_request', 2);
    connect_input(blk, 'sync_request', 'sync_pending', 1);
    connect_input(blk, 'dvin', 'sync_pending', 2);
    marker = qualify(blk, 'input_sync', 'sync_request', 'dvin', [250 315 285 345]);
else
    for name = {'sync_request', 'sync_pending', 'input_sync'}
        remove_child(blk, name{1});
    end
end
if depth > bram_latency
    % Carry one marker bit per accepted sample up to the matching RAM read.
    reuse_block(blk, 'sync_history', 'xbsIndex_r4/Delay', ...
        'latency', num2str(depth-bram_latency), 'en', 'on', 'Position', [325 310 375 350]);
    connect_input(blk, marker, 'sync_history', 1);
    connect_input(blk, 'dvin', 'sync_history', 2);
    marker = qualify(blk, 'sync_read', 'sync_history', 'dvin', [415 315 450 345]);
else
    remove_child(blk, 'sync_history');
    remove_child(blk, 'sync_read');
end
if depth < bram_latency
    remove_child(blk, 'sync_ram_delay');
    shallow_sync(blk, marker, depth, bram_latency);
else
    reuse_block(blk, 'sync_ram_delay', 'xbsIndex_r4/Delay', 'latency', num2str(bram_latency), ...
        'Position', [490 315 525 345]);
    connect_input(blk, marker, 'sync_ram_delay', 1);
    connect_input(blk, 'sync_ram_delay', 'sync_out', 1);
end

% Once requested, a RAM read completes even when dvin stays low.
connect_input(blk, 'Single Port RAM', 'dout', 1);
connect_input(blk, 'Delay1', 'coeff_out', 1);
connect_input(blk, 'Delay2', 'dv_out', 1);
set_param([blk,'/tapout_delay'], 'latency', num2str(bram_latency*remaining_taps), 'en', 'off');
connect_input(blk, 'ri_to_c', 'tapout_delay', 1);

if this_tap > 1
    reuse_block(blk, 'taps_in', 'built-in/inport', 'Position', [35 247 65 263], 'Port', '5');
    reuse_block(blk, 'tapcat', 'xbsIndex_r4/Concat', ...
        'Position', [985 217 1005 268], 'num_inputs', '2');
    connect_input(blk, 'taps_in', 'tapcat', 2);
    connect_input(blk, 'tapout_delay', 'tapcat', 1);
    connect_input(blk, 'tapcat', 'taps_out', 1);
else
    connect_input(blk, 'tapout_delay', 'taps_out', 1);
    remove_child(blk, 'tapcat');
    remove_child(blk, 'taps_in');
end

if strcmp(debug_mode, 'on'),
    set_param([blk,'/split_data'],  'outputWidth', 'data_in_bits', 'outputBinaryPt', '0', 'outputArithmeticType', '0');
    set_param([blk,'/interpret_coeff'],  'arith_type', 'Unsigned', 'bin_pt', '0');
else
    set_param([blk,'/split_data'],  'outputWidth', 'data_in_bits', 'outputBinaryPt', 'double(data_in_bits) - 1', 'outputArithmeticType', '1');
    set_param([blk,'/interpret_coeff'],  'arith_type', 'Signed  (2''s comp)', 'bin_pt', 'double(coeff_bits) - 1');
end

set_param([blk,'/Mult'],'use_embedded', use_embedded);
set_param([blk,'/Mult'],'use_behavioral_HDL', use_hdl);
set_param([blk,'/Mult1'],'use_embedded', use_embedded);
set_param([blk,'/Mult1'],'use_behavioral_HDL', use_hdl)

clean_blocks(blk);

fmtstr = sprintf('tap(%d/%d)', this_tap, total_taps);
set_param(blk, 'AttributesFormatString', fmtstr);
save_state(blk, 'defaults', defaults, varargin{:});
end

function remove_child(blk, name)
path = [blk,'/',name];
child = getSimulinkBlockHandle(path);
if child ~= -1
    ports = get_param(child, 'PortHandles');
    for port = reshape(ports.Inport, 1, [])
        disconnect_input(blk, port);
    end
    for port = reshape(ports.Outport, 1, [])
        line = get_param(port, 'Line');
        if line ~= -1
            delete_line(line);
        end
    end
    delete_block(child);
end
end

function shallow_sync(blk, marker, depth, latency)
% At full rate, input marker i belongs to read i-(latency-depth). If
% that read already retired, use the earliest still available return.
% Break ties in input order, assigning at most one marker per return.
sys = [blk,'/shallow_sync'];
add_block('built-in/SubSystem', sys, 'Position', [425 310 505 365]);
add_block('built-in/Inport', [sys,'/mark'], 'Port', '1', 'Position', [25 215 55 235]);
add_block('built-in/Inport', [sys,'/valid'], 'Port', '2', 'Position', [25 35 55 55]);
add_block('built-in/Outport', [sys,'/out'], 'Port', '1', 'Position', [875 225 905 245]);
connect_input(blk, marker, 'shallow_sync', 1);
connect_input(blk, 'dvin', 'shallow_sync', 2);
connect_input(blk, 'shallow_sync', 'sync_out', 1);

% Before the first valid, empty slots carry startup sync through a cascade.
node(sys, 'started', 'Delay', {'valid','valid'}, [90 15 130 45], 'latency', '1', 'en', 'on');
node(sys, 'invalid', 'Inverter', {'valid'}, [90 65 130 95], 'latency', '0');
node(sys, 'bubble', 'Logical', {'started','invalid'}, [165 30 200 70], 'logical_function', 'AND', 'latency', '0');
node(sys, 'input_slot', 'Inverter', {'bubble'}, [240 105 275 135], 'latency', '0');
node(sys, 'return_bubble', 'Delay', {'bubble'}, [240 55 275 85], 'latency', num2str(latency));
node(sys, 'return_slot', 'Inverter', {'return_bubble'}, [310 55 345 85], 'latency', '0');

% Subtract the two cumulative bubble counts modulo a range larger than
% latency. Their difference is always in [0, latency], even across a wrap.
bits = num2str(ceil(log2(latency+1)));
counter = {'cnt_type', 'Free Running', 'operation', 'Up', 'cnt_by_val', '1', ...
           'arith_type', 'Unsigned', 'n_bits', bits, 'bin_pt', '0', 'en', 'on'};
node(sys, 'bubbles_in', 'Counter', {'bubble'}, [240 0 280 35], counter{:}, 'start_count', '0');
node(sys, 'bubbles_out', 'Counter', {'return_bubble'}, [315 5 355 40], counter{:}, 'start_count', '0');
node(sys, 'bubble_count', 'AddSub', {'bubbles_in','bubbles_out'}, [405 5 450 50], ...
    'mode', 'Subtraction', 'latency', '0', 'en', 'off', 'precision', 'User Defined', ...
    'arith_type', 'Unsigned', 'n_bits', bits, 'bin_pt', '0', 'overflow', 'Wrap', 'use_behavioral_HDL', 'on');

% Store the cumulative marker count through each slot. The first marker
% carries serial 1, while the enabled delay holds 0 until it arrives.
node(sys, 'next_serial', 'Counter', {'mark'}, [110 155 155 190], counter{:}, 'start_count', '1');
node(sys, 'received', 'Delay', {'next_serial','mark'}, [225 150 265 180], 'latency', '1', 'en', 'on');
node(sys, 'through_input', 'Mux', {'mark','received','next_serial'}, [325 200 370 250], ...
    'inputs', '2', 'latency', '0');

history = cell(1, depth+1);
history{1} = 'through_input';
for age = 1:depth
    history{age+1} = sprintf('count_%d', age);
    y = 215 + 50*age;
    node(sys, history{age+1}, 'Delay', {history{age},'input_slot'}, [230 y 270 y+30], ...
        'latency', '1', 'en', 'on');
end
% Each bubble still in flight reduces the full-rate lookback by one slot.
lookback = max(depth-(0:latency), 0);
node(sys, 'due', 'Mux', [{'bubble_count'}, history(1+lookback)], [485 180 535 275], ...
    'inputs', num2str(latency+1), 'latency', '0');

% By its own read return each marker is eligible and all older markers
% have had a return of their own. At most latency-depth+1 are due at
% once, so due and emitted can be compared modulo the same counter range.
node(sys, 'emitted', 'Counter', {}, [605 300 650 335], counter{:}, 'start_count', '0');
node(sys, 'outstanding', 'Relational', {'due','emitted'}, [605 205 650 250], ...
    'mode', 'a!=b', 'latency', '0');
node(sys, 'marked_return', 'Logical', {'outstanding','return_slot'}, [740 215 785 255], ...
    'logical_function', 'AND', 'latency', '0');
connect_input(sys, 'marked_return', 'emitted', 1);
connect_input(sys, 'marked_return', 'out', 1);
end

function node(sys, name, kind, inputs, position, varargin)
add_block(['xbsIndex_r4/',kind], [sys,'/',name], 'Position', position, varargin{:});
for port = 1:numel(inputs)
    connect_input(sys, inputs{port}, name, port);
end
end

function out = qualify(blk, name, source, valid, position)
reuse_block(blk, name, 'xbsIndex_r4/Logical', 'logical_function', 'AND', ...
    'inputs', '2', 'latency', '0', 'Position', position);
connect_input(blk, source, name, 1);
connect_input(blk, valid, name, 2);
out = name;
end

function connect_input(blk, source, dest, port)
% Change only this destination, preserving other branches on the source.
source_ports = get_param([blk,'/',source], 'PortHandles');
dest_ports = get_param([blk,'/',dest], 'PortHandles');
line = get_param(dest_ports.Inport(port), 'Line');
if line ~= -1
    if get_param(line, 'SrcPortHandle') == source_ports.Outport(1)
        return;
    end
    disconnect_input(blk, dest_ports.Inport(port));
end
add_line(blk, source_ports.Outport(1), dest_ports.Inport(port), 'autorouting', 'on');
end

function disconnect_input(blk, port)
line = get_param(port, 'Line');
if line ~= -1
    source = get_param(line, 'SrcPortHandle');
    if source == -1
        delete_line(line);
    else
        delete_line(blk, port_name(source), port_name(port));
    end
end
end

function name = port_name(port)
parent = get_param(port, 'Parent');
name = sprintf('%s/%d', get_param(parent, 'Name'), get_param(port, 'PortNumber'));
end
