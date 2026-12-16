function sync_gen_init(blk, varargin)
%disp('Running mask script for block: sync_gen')
defaults = {};

pfb_fir_taps = get_var('pfb_fir_taps', 'defaults', defaults, varargin{:});
if islogical(pfb_fir_taps)
    pfb_fir_taps = double(pfb_fir_taps);
end
validateattributes(pfb_fir_taps, {'numeric'}, {'real', 'finite', 'scalar', 'integer', 'positive'}, ...
    mfilename, 'pfb_fir_taps');

sim_acc_len = get_var('sim_acc_len', 'defaults', defaults, varargin{:});
fft_size = get_var('fft_size', 'defaults', defaults, varargin{:});
fft_simult_inputs = get_var('fft_simult_inputs', 'defaults', defaults, varargin{:});
reorder_vec = get_var('reorder_vec', 'defaults', defaults, varargin{:});
scale = get_var('scale','defaults',defaults,varargin{:});

% delete_lines(blk);

% Conversion to uint64 must preserve each evaluated order exactly.
validateattributes(reorder_vec, {'numeric', 'logical'}, {'real', 'finite', 'integer', 'positive'}, ...
    mfilename, 'reorder_vec');
if isfloat(reorder_vec) && any(reorder_vec(:) >= 2^64)
    error('casper:ReorderLCMOverflow', 'Sync Generator: an FFT reorder order exceeds uint64 range.');
end
% LCM(a,b) takes the maximum exponent of two and the LCM of the odd parts.
odd_lcm = uint64(1);
lcm_twos = 0;
for i = 1:numel(reorder_vec)
    order = uint64(reorder_vec(i));
    twos = 0;
    while bitand(order, uint64(1)) == 0
        order = bitshift(order, -1);
        twos = twos + 1;
    end
    lcm_twos = max(lcm_twos, twos);
    % Euclid's algorithm keeps every GCD remainder in uint64 as well.
    divisor = odd_lcm;
    remainder = order;
    while remainder ~= 0
        next_remainder = rem(divisor, remainder);
        divisor = remainder;
        remainder = next_remainder;
    end
    % Divide out the GCD and check the product before uint64 multiplication can saturate.
    factor = idivide(order, divisor);
    if odd_lcm > idivide(intmax('uint64'), factor)
        error('casper:ReorderLCMOverflow', 'Sync Generator: the odd part of the reorder LCM exceeds uint64 range.');
    end
    odd_lcm = odd_lcm * factor;
end

lcm_reorder = pow2(double(odd_lcm), lcm_twos);
sim_sync_period = double(scale) * double(sim_acc_len) * double(pfb_fir_taps) * ...
    double(fft_size) * lcm_reorder / double(fft_simult_inputs);
% fprintf( 'Simulation sync period set to %d\n', sim_sync_period );
% gen_sync_period = gen_acc_len * pfb_fir_taps * fft_size * lcm_reorder / fft_simult_inputs;
% fprintf('Gen params: acc len: %d, taps: %d, fft_size: %d, lcm: %d, fft_simult: %d\n', gen_acc_len, pfb_fir_taps, fft_size, lcm_reorder, fft_simult_inputs);
% fprintf( 'Generation sync period set to %d\n', gen_sync_period );

period_clocks = NaN;
if isscalar(sim_sync_period) && isreal(sim_sync_period) && isfinite(sim_sync_period) && sim_sync_period > 0
    if isa(scale, 'single') && isscalar(scale) && isreal(scale)
        factors = {sim_acc_len, pfb_fir_taps, fft_size, odd_lcm};
        period_clocks = single_scale_clocks(abs(scale), factors, lcm_twos, fft_simult_inputs);
    elseif abs(sim_sync_period - round(sim_sync_period)) <= 4 * eps(1) * sim_sync_period
        period_clocks = round(sim_sync_period);
    end
end
if ~(period_clocks >= 2 && period_clocks <= double(intmax('uint32')) + 2)
    error('casper:InvalidSyncPeriod', ...
        'Sync Generator: the computed period must be an integer from 2 to 4294967297 clocks.');
end
% The counter starts at 0 and the comparator has one clock of latency.
threshold = sprintf('%.0f', period_clocks - 2);
period_const = [blk, '/sync_period_const'];

% Saved blocks with a signed Constant must be updated even when the mask inputs match.
if same_state(blk, 'defaults', defaults, varargin{:}) && ...
        strcmp(get_param(period_const, 'arith_type'), 'Unsigned') && ...
        strcmp(get_param(period_const, 'n_bits'), '32') && ...
        strcmp(get_param(period_const, 'bin_pt'), '0') && ...
        strcmp(get_param(period_const, 'const'), threshold)
    return
end
check_mask_type(blk, 'sync_gen');
munge_block(blk, varargin{:});
set_param(period_const, 'arith_type', 'Unsigned', 'n_bits', '32', 'bin_pt', '0', 'const', threshold);

% % Update parameters
% reuse_block( blk, 'sim_sync_period', 'xbsBasic_r4/Constant', 'Position', [385, 123, 510, 147], 'n_bits', num2str(32), 'bin_pt', num2str(0), 'const', num2str(sim_sync_period));
% % disp('first addline done')
% %reuse_block( blk, 'gen_sync_period_const', 'xps_library/Memory/software_register', 'Position', [385, 168, 510, 192]); %, 'io_dir', 'From Processor'
% 
% 
% if use_soft_reg == 0
%     %add_block( 'xbsBasic_r4/Constant', [blk, '/gen_sync_period'], 'COPYOPTION','DUPLICATE', 'Position', [385, 168, 510, 192], 'n_bits', num2str(32), 'bin_pt', num2str(0), 'const', num2str(gen_sync_period))
%     %delete_block( [blk, '/gen_sync_period']);
% %     disp('gen_sync_period block deleted')
% %     reuse_block( blk, 'gen_sync_period', 'xbsBasic_r4/Constant', ...
% %         'Position', [385, 168, 510, 192], 'n_bits', num2str(32), 'bin_pt', num2str(0), 'const', num2str(gen_sync_period));
% %     disp('Using constant not software reg')
%     reuse_block( blk, 'gen_sync_period_const', 'xbsBasic_r4/Constant', ...
%         'Position', [385, 168, 510, 192], 'n_bits', num2str(32), 'bin_pt', num2str(0), 'const', num2str(gen_sync_period));
% 
%     add_line(blk, 'gen_sync_period_const/1', 'sim_mux/2', 'AUTOROUTING', 'ON');
% elseif use_soft_reg == 1,
% %     disp('Using software reg, not constant')
% %     delete_block( [blk, '/gen_sync_period']);
% %     reuse_block( blk, 'gen_sync_period', 'xps_library/Memory/software_register', 'Position', [385, 168, 510, 192]); %, 'io_dir', 'From Processor'
%     reuse_block( blk, 'sim_input_dummy', 'built-in/Constant', 'Position', [330, 170, 360, 200]);
%     reuse_block( blk, 'gen_sync_period_soft', 'xps_library/Memory/software_register', 'Position', [385, 168, 510, 192], 'io_dir', 'From Processor'); 
%     add_line(blk, 'sim_input_dummy/1', 'gen_sync_period_soft/1', 'AUTOROUTING', 'ON');
% 
%     add_line(blk, 'gen_sync_period_soft/1', 'sim_mux/2', 'AUTOROUTING', 'ON');
% end
% 
% 
% % Static lines, always present
% add_line(blk, 'sim_sync_period/1', 'sim_mux/1', 'AUTOROUTING', 'ON');
% 
% add_line(blk, 'Constant/1', 'sync/1', 'AUTOROUTING', 'ON');
% add_line(blk, 'sync/1', 'posedge3/1', 'AUTOROUTING', 'ON');
% add_line(blk, 'posedge3/1', 'Slice2/1', 'AUTOROUTING', 'ON');
% add_line(blk, 'Slice2/1', 'Logical1/2', 'AUTOROUTING', 'ON');
% add_line(blk, 'Logical1/1', 'Counter3/1', 'AUTOROUTING', 'ON');
% add_line(blk, 'Counter3/1', 'Relational/2', 'AUTOROUTING', 'ON');
% add_line(blk, 'Relational/1', 'Logical/1', 'AUTOROUTING', 'ON');
% add_line(blk, 'Slice2/1', 'Logical/2', 'AUTOROUTING', 'ON');
% add_line(blk, 'Logical/1', 'posedge1/1', 'AUTOROUTING', 'ON');
% add_line(blk, 'posedge1/1', 'sync_out/1', 'AUTOROUTING', 'ON');
% add_line(blk, 'Relational/1', 'Logical1/1', 'AUTOROUTING', 'ON');
% add_line(blk, 'sim_mux/1', 'Relational/1', 'AUTOROUTING', 'ON');


% Remove stray wires and unused blocks
clean_blocks(blk);

% Display the simulation sync period under the block.
fmtstr = sprintf('sim_sync_period=%d ', period_clocks);
set_param(blk, 'AttributesFormatString', fmtstr);

% Save the state of the block
save_state(blk, 'defaults', defaults, varargin{:});
end

function clocks = single_scale_clocks(scale, factors, lcm_twos, inputs)
% Keep an integral evaluated period, even if nearby scales give other integers.
bits = typecast(scale, 'uint32');
center = double(scale);
[clocks, center_side] = nearest_clock(center, factors, lcm_twos, inputs);
if center_side == 0
    return
end

% Midpoints can have different distances from a power of two. At either
% midpoint, round-to-nearest selects the single with an even low bit.
previous = double(typecast(bits - uint32(1), 'single'));
lower = (previous + center) / 2;
upper = center + double(eps(scale)) / 2;
open_midpoints = bitand(bits, uint32(1)) ~= 0;
[first, lower_side] = nearest_clock(lower, factors, lcm_twos, inputs);
[last, upper_side] = nearest_clock(upper, factors, lcm_twos, inputs);
first = first + (lower_side > 0 || (lower_side == 0 && open_midpoints));
last = last - (upper_side < 0 || (upper_side == 0 && open_midpoints));
clocks = NaN;
if first == last
    clocks = first;
end
end

function [clock, side] = nearest_clock(scale, factors, lcm_twos, inputs)
% Return a nearby clock and the exact sign of period - clock. A midpoint
% can round onto an integer in double. Cap the estimate beyond the hardware
% range so clock times a binary digit is always exact.
[left, left_exp] = binary_product([{scale}, factors]);
[right, right_exp] = binary_product({inputs});
left_exp = left_exp + lcm_twos;
ratio = polyval(fliplr(left), 2) / polyval(fliplr(right), 2);
clock = min(round(pow2(ratio, left_exp - right_exp)), 2^33);
unit_exp = min(left_exp, right_exp);
lhs = (1:numel(left)) + (left_exp - unit_exp);
rhs = (1:numel(right)) + (right_exp - unit_exp);
delta = zeros(1, max(lhs(end), rhs(end)));
delta(lhs) = left;
delta(rhs) = delta(rhs) - clock * right;
% Evaluate the integer difference from high bit to low. Once a prefix is
% larger in magnitude than every coefficient, later bits cannot flip its sign.
bound = max(abs(delta));
prefix = 0;
for i = numel(delta):-1:1
    prefix = 2 * prefix + delta(i);
    if abs(prefix) > bound
        break
    end
end
side = sign(prefix);
end

function [digits, exponent] = binary_product(factors)
% Product of magnitudes as binary coefficients times 2^exponent. With at
% most five 64-bit factors, each convolution coefficient fits in a double.
digits = 1;
exponent = 0;
for i = 1:numel(factors)
    value = factors{i};
    if isinteger(value)
        if value < 0
            % The magnitude of intmin does not fit in the signed input type.
            significand = uint64(-(value + 1)) + uint64(1);
        else
            significand = uint64(value);
        end
    else
        [fraction, power] = log2(abs(double(value)));
        significand = uint64(fraction * 2^53);
        exponent = exponent + power - 53;
    end
    digits = conv(digits, double(bitget(significand, 1:64)));
end
end
