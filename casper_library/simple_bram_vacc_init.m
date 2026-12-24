%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%
%                                                                             %
%   Center for Astronomy Signal Processing and Electronics Research           %
%   http://casper.berkeley.edu                                                %
%   Copyright (C)2010 Billy Mallard                                           %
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

function simple_bram_vacc_init(blk, varargin)
% Initialize and configure a simple_bram_vacc block.
%
% simple_bram_vacc_init(blk, varargin)
%
% blk = The block to configure.
% varargin = {'varname', 'value', ...} pairs.
%
% Valid varnames for this block are:
% vec_len = 
% arith_type = 
% n_bits = 
% bin_pt = 

% Declare any default values for arguments you might like.
defaults = {};
check_mask_type(blk, 'simple_bram_vacc');

vec_len = get_var('vec_len', 'defaults', defaults, varargin{:});
arith_type = get_var('arith_type', 'defaults', defaults, varargin{:});
n_bits = get_var('n_bits', 'defaults', defaults, varargin{:});
bin_pt = get_var('bin_pt', 'defaults', defaults, varargin{:});

% Keep the original classes for the state snapshot and mask parameters.
mask_values = {'vec_len', vec_len, 'n_bits', n_bits, 'bin_pt', bin_pt};
if islogical(vec_len), vec_len = double(vec_len); end
validateattributes(vec_len, {'numeric'}, {'scalar', 'real', 'finite', 'integer', 'positive'}, mfilename, 'vec_len');
vec_len = double(vec_len);
if islogical(n_bits), n_bits = double(n_bits); end
validateattributes(n_bits, {'numeric'}, {'scalar', 'real', 'finite', 'integer', 'positive', '<=', 4096}, mfilename, 'n_bits');
n_bits = double(n_bits);
if islogical(bin_pt), bin_pt = double(bin_pt); end
validateattributes(bin_pt, {'numeric'}, {'scalar', 'real', 'finite', 'integer', 'nonnegative', '<=', n_bits}, mfilename, 'bin_pt');
bin_pt = double(bin_pt);

% All three graphs share a mask type. Identify their immediate child roles
% even for renamed instances or inactive links.
children = get_param(blk, 'Blocks');
if all(ismember({'delay_bram', 'addr', 'we'}, children))
    variant = 'addr_bram_vacc';
    ring_overhead = 4;
    managed = {'delay_bram', 'pulse_ext', 'Counter'};
    adder_input = 'Delay8';
    adder_destination = 'delay_bram';
    adder_destination_port = 1;
elseif all(ismember({'delay_bram', 'valid'}, children))
    variant = 'simple_bram_vacc';
    ring_overhead = 2;
    managed = {'delay_bram', 'pulse_ext'};
    adder_input = 'din';
    adder_destination = 'delay_bram';
    adder_destination_port = 1;
elseif all(ismember({'Dual Port RAM', 'valid_in', 'sync_out'}, children))
    variant = 'vacc_async';
    managed = {'Dual Port RAM', 'Constant1', 'spect_cnt2'};
    adder_input = 'Delay';
    adder_destination = 'Dual Port RAM';
    adder_destination_port = 2;
else
    error('casper:vaccGraph', 'Unrecognized BRAM vector accumulator graph in %s.', blk);
end
managed = [{'Constant', 'Adder'}, managed];
require_managed_children(blk, [managed, {adder_input, 'Mux'}], 'casper:vaccGraph');
edges = {adder_input, 'Adder', 1; 'Mux', 'Adder', 2; 'Adder', adder_destination, adder_destination_port};

if strcmp(variant, 'vacc_async')
    % The counter can revisit an address every 2^vec_len accepted clocks.
    % A natural wrap must clear the RAM read (3 clocks) and add (1 clock)
    % before re-reading that address, including avoiding a same-clock collision.
    depth = 2^vec_len;
    if ~isfinite(depth) || depth <= 4
        error('casper:vaccVectorDepth', 'vacc_async requires a finite RAM depth of at least 8 (vec_len is the base-2 exponent).');
    end
    if depth - 1 == depth
        error('casper:vaccVectorDepth', 'vacc_async terminal address 2^vec_len - 1 must be exactly representable.');
    end
else
    % Each embedded delay uses 2 clocks of RAM latency and a count-limited
    % address counter. A one-address ring would require terminal count zero.
    min_vec_len = ring_overhead + 4;
    if vec_len < min_vec_len
        error('casper:vaccVectorLength', '%s requires a vector length of at least %d.', variant, min_vec_len);
    end
end

% The two Xilinx popups use different spellings for signed arithmetic.
constant_type = arith_type;
adder_type = arith_type;
if any(strcmp(arith_type, {'Signed', 'Signed (2''s comp)', 'Signed  (2''s comp)'}))
    constant_type = 'Signed (2''s comp)';
    adder_type = 'Signed  (2''s comp)';
end

extra_args = varargin;
extra_args(repelem(ismember(varargin(1:2:end), {'vec_len', 'n_bits', 'bin_pt', 'arith_type'}), 2)) = [];
% Preserve mask bindings when they evaluate to the requested arguments in any numeric class.
% Direct overrides use literals so the dialog values stay unchanged.
mask_workspace = get_param(blk, 'MaskWSVariables');
vec_len_matches = mask_workspace_matches(mask_workspace, 'vec_len', vec_len, true);
n_bits_matches = mask_workspace_matches(mask_workspace, 'n_bits', n_bits, true);
bin_pt_matches = mask_workspace_matches(mask_workspace, 'bin_pt', bin_pt, true);
% Invalidate version-3 drawings until all child expressions are updated.
state = {'block_version', 3, 'vacc_expr_version', 4, 'vacc_variant', variant, mask_values{:}, ...
    'arith_type', arith_type, 'vec_len_mask_bound', vec_len_matches, ...
    'n_bits_mask_bound', n_bits_matches, 'bin_pt_mask_bound', bin_pt_matches, extra_args{:}};
if same_state(blk, state{:}) && ...
        adder_wiring_intact(blk, edges) && ...
        block_parameters_match([blk '/Constant'], {'arith_type', constant_type, 'n_bits', n_bits, 'bin_pt', bin_pt}) && ...
        block_parameters_match([blk '/Adder'], {'arith_type', adder_type, 'n_bits', n_bits, 'bin_pt', bin_pt})
    if strcmp(variant, 'vacc_async')
        % An early new_acc can make port B read the address being written by A.
        if block_parameters_match([blk '/Dual Port RAM'], {'depth', depth, ...
                'write_mode_A', 'Read Before Write', 'write_mode_B', 'Read Before Write'}) && ...
                block_parameters_match([blk '/Constant1'], {'const', depth - 1, 'n_bits', vec_len}) && ...
                block_parameters_match([blk '/spect_cnt2'], {'n_bits', vec_len})
            return;
        end
    elseif block_parameters_match([blk '/delay_bram'], {'DelayLen', vec_len - ring_overhead}) && ...
            block_parameters_match([blk '/pulse_ext'], {'pulse_len', vec_len}) && ...
            (~strcmp(variant, 'addr_bram_vacc') || ...
            block_parameters_match([blk '/Counter'], ...
            {'cnt_type', 'Count Limited', 'cnt_to', vec_len - 1, 'n_bits', nextpow2(vec_len)}))
        return;
    end
end
munge_block(blk, varargin{:});

for k = 1:numel(managed)
    child = getSimulinkBlockHandle([blk '/' managed{k}]);
    if ~strcmp(get_param(child, 'Commented'), 'off')
        set_param(child, 'Commented', 'off');
    end
end

if strcmp(variant, 'vacc_async')
    if vec_len_matches
        set_param([blk, '/Dual Port RAM'], 'depth', '2^double(vec_len)', ...
            'write_mode_A', 'Read Before Write', 'write_mode_B', 'Read Before Write');
        set_param([blk, '/Constant1'], 'const', '2^double(vec_len) - 1', 'n_bits', 'double(vec_len)');
        set_param([blk, '/spect_cnt2'], 'n_bits', 'double(vec_len)');
    else
        vec_len_expr = sprintf('%.0f', vec_len);
        set_param([blk, '/Dual Port RAM'], 'depth', sprintf('%.0f', depth), ...
            'write_mode_A', 'Read Before Write', 'write_mode_B', 'Read Before Write');
        set_param([blk, '/Constant1'], 'const', sprintf('%.0f', depth - 1), 'n_bits', vec_len_expr);
        set_param([blk, '/spect_cnt2'], 'n_bits', vec_len_expr);
    end
elseif vec_len_matches
    restore_numeric_bindings([blk '/delay_bram'], ...
        {'DelayLen', sprintf('double(vec_len) - %d', ring_overhead)}, vec_len - ring_overhead);
    restore_numeric_bindings([blk '/pulse_ext'], {'pulse_len', 'double(vec_len)'}, vec_len);
    set_param([blk, '/delay_bram'], 'DelayLen', sprintf('double(vec_len) - %d', ring_overhead));
    set_param([blk, '/pulse_ext'], 'pulse_len', 'double(vec_len)');
    if strcmp(variant, 'addr_bram_vacc')
        set_param([blk, '/Counter'], 'cnt_type', 'Count Limited', ...
            'cnt_to', 'double(vec_len) - 1', 'n_bits', 'nextpow2(double(vec_len))');
    end
else
    delay_len_expr = sprintf('%.0f', vec_len - ring_overhead);
    vec_len_expr = sprintf('%.0f', vec_len);
    restore_numeric_bindings([blk '/delay_bram'], {'DelayLen', delay_len_expr}, vec_len - ring_overhead);
    restore_numeric_bindings([blk '/pulse_ext'], {'pulse_len', vec_len_expr}, vec_len);
    set_param([blk, '/delay_bram'], 'DelayLen', delay_len_expr);
    set_param([blk, '/pulse_ext'], 'pulse_len', vec_len_expr);
    if strcmp(variant, 'addr_bram_vacc')
        set_param([blk, '/Counter'], 'cnt_type', 'Count Limited', ...
            'cnt_to', sprintf('%.0f', vec_len - 1), 'n_bits', sprintf('%.0f', nextpow2(vec_len)));
    end
end

n_bits_expr = sprintf('%.0f', n_bits);
if n_bits_matches, n_bits_expr = 'double(n_bits)'; end
bin_pt_expr = sprintf('%.0f', bin_pt);
if bin_pt_matches, bin_pt_expr = 'double(bin_pt)'; end
set_param([blk, '/Constant'], 'arith_type', constant_type, 'n_bits', n_bits_expr, 'bin_pt', bin_pt_expr);
set_param([blk, '/Adder'], 'arith_type', adder_type, 'n_bits', n_bits_expr, 'bin_pt', bin_pt_expr);

for k = 1:size(edges, 1)
    source = [blk '/' edges{k,1}];
    destination = [blk '/' edges{k,2}];
    input = edges{k,3};
    try
        connect_missing(blk, source, 1, destination, input);
    catch exception
        problem = MException('casper:vaccGraph', 'Cannot connect %s to input %d of %s.', source, input, destination);
        throw(addCause(problem, exception));
    end
end
if ~adder_wiring_intact(blk, edges)
    error('casper:vaccGraph', '%s does not have the required Adder connections.', blk);
end
if ~strcmp(variant, 'vacc_async') && ...
        (~block_parameters_match([blk '/delay_bram'], {'DelayLen', vec_len - ring_overhead}) || ...
        ~block_parameters_match([blk '/pulse_ext'], {'pulse_len', vec_len}))
    error('casper:vaccNumericBinding', '%s does not have the requested ring and pulse lengths.', blk);
end
save_state(blk, state{:});
end

function intact = adder_wiring_intact(blk, edges)
intact = false;
for k = 1:size(edges, 1)
    if ~block_input_matches([blk '/' edges{k,1}], 1, [blk '/' edges{k,2}], edges{k,3})
        return;
    end
end
intact = true;
end
