function hilbert_float_add(parent, name, position, n_inputs, exp_width, frac_width, subtract, latency)
% Generate packed binary floating-point (a +/- b)/2 with one rounding.
% Work on the encoded significands so subnormals survive and a full-scale
% sum can be halved before it is rounded or checked against the exponent range.
width = exp_width + frac_width;
blk = [parent, '/', name];
if getSimulinkBlockHandle(blk) == -1
  add_block('built-in/SubSystem', blk, 'Position', position);
else
  set_param(blk, 'Position', position);
  delete_lines(blk);
end

reuse_block(blk, 'a', 'built-in/Inport', 'Port', '1', 'Position', [15 50 45 65]);
reuse_block(blk, 'b', 'built-in/Inport', 'Port', '2', 'Position', [15 90 45 105]);
for operand = {'a', 'b'}
  split = [operand{1}, '_split'];
  reuse_block(blk, split, 'casper_library_flow_control/bus_expand', ...
      'mode', 'divisions of equal size', 'outputNum', num2str(n_inputs), ...
      'outputWidth', num2str(width), 'outputBinaryPt', '0', 'outputArithmeticType', '0', ...
      'Position', [75 40+40*strcmp(operand{1}, 'b') 115 65+40*strcmp(operand{1}, 'b')]);
  add_line(blk, [operand{1}, '/1'], [split, '/1']);
end
reuse_block(blk, 'pack', 'casper_library_flow_control/bus_create', ...
    'inputNum', num2str(n_inputs), 'Position', [1200 45 1240 70+20*n_inputs]);
reuse_block(blk, 'result', 'built-in/Outport', 'Port', '1', 'Position', [1280 50 1310 65]);
add_line(blk, 'pack/1', 'result/1');

for lane = 1:n_inputs
  node = 0;
  output = half_add(['a_split/', num2str(lane)], ['b_split/', num2str(lane)]);
  add_line(blk, output, ['pack/', num2str(lane)], 'autorouting', 'on');
end
clean_blocks(blk);

  function output = half_add(a, b)
    fraction_bits = frac_width-1;  % The width includes the implicit bit.
    exp_max = 2^exp_width-1;
    a_mag = field(a, 0, width-1);
    b_mag = field(b, 0, width-1);
    a_sign = bit(a, width-1);
    b_sign = bit(b, width-1);
    if subtract
      b_sign = make('Inverter', {b_sign}, 'latency', '0');
    end
    swap = compare(a_mag, b_mag, 'a<b');
    large = select(swap, a_mag, b_mag);
    small = select(swap, b_mag, a_mag);
    sign_out = select(swap, a_sign, b_sign);
    opposite = gate('XOR', a_sign, b_sign);
    cancel = gate('AND', opposite, compare(a_mag, b_mag, 'a=b'));
    sign_out = gate('AND', sign_out, make('Inverter', {cancel}, 'latency', '0'));

    large_exp = field(large, fraction_bits, exp_width);
    small_exp = field(small, fraction_bits, exp_width);
    large_frac = field(large, 0, fraction_bits);
    small_frac = field(small, 0, fraction_bits);
    special = compare(large_exp, constant(exp_max, exp_width), 'a=b');
    both_infinite = gate('AND', special, compare(small_exp, constant(exp_max, exp_width), 'a=b'));
    is_nan = gate('OR', nonzero(large_frac, fraction_bits), gate('AND', both_infinite, opposite));

    normal_large = nonzero(large_exp, exp_width);
    normal_small = nonzero(small_exp, exp_width);
    large_mantissa = cat(normal_large, large_frac, constant(0, 3));
    small_mantissa = cat(normal_small, small_frac, constant(0, 3));
    exponent = select(normal_large, constant(1, exp_width), large_exp);
    small_exp = select(normal_small, constant(1, exp_width), small_exp);
    distance = arithmetic('Subtraction', exponent, small_exp, exp_width);
    mantissa_width = frac_width+3;
    small_mantissa = align_right(small_mantissa, mantissa_width, distance);

    % Place the requested registers at the arithmetic boundaries.
    align_latency = floor(latency/3);
    sum_latency = ceil(latency/3);
    large_mantissa = pipe(large_mantissa, align_latency);
    small_mantissa = pipe(small_mantissa, align_latency);
    different_signs = pipe(opposite, align_latency);
    total = select(different_signs, ...
        arithmetic('Addition', large_mantissa, small_mantissa, mantissa_width+1), ...
        arithmetic('Subtraction', large_mantissa, small_mantissa, mantissa_width+1));
    total = pipe(total, sum_latency);
    exponent = pipe(exponent, align_latency+sum_latency);
    sign_out = pipe(sign_out, align_latency+sum_latency);
    special = pipe(special, align_latency+sum_latency);
    is_nan = pipe(is_nan, align_latency+sum_latency);

    % Divide by two by decreasing the exponent. When it cannot decrease,
    % or when addition carried, shift the significand and retain sticky.
    one_exp = constant(1, exp_width);
    shift = gate('OR', bit(total, mantissa_width), compare(exponent, one_exp, 'a=b'));
    mantissa = select(shift, field(total, 0, mantissa_width), ...
        field(shift_right_jam(total, mantissa_width+1, 1), 0, mantissa_width));
    exponent = select(shift, arithmetic('Subtraction', exponent, one_exp, exp_width), exponent);

    % Normalize cancellation without decreasing below the subnormal exponent.
    max_shift = min(mantissa_width-1, exp_max-1);
    for power = floor(log2(max_shift)):-1:0
      step = 2^power;
      step_exp = constant(step, exp_width);
      upper = field(mantissa, mantissa_width-step, step);
      zero_upper = compare(upper, constant(0, step), 'a=b');
      shift = gate('AND', zero_upper, compare(exponent, step_exp, 'a>b'));
      mantissa = select(shift, mantissa, cat(field(mantissa, 0, mantissa_width-step), constant(0, step)));
      exponent = select(shift, exponent, arithmetic('Subtraction', exponent, step_exp, exp_width));
    end

    % Guard, round and sticky are kept until rounding to nearest even.
    lsb_or_tail = gate('OR', bit(mantissa, 3), nonzero(field(mantissa, 0, 2), 2));
    round_up = gate('AND', bit(mantissa, 2), lsb_or_tail);
    rounded = arithmetic('Addition', field(mantissa, 3, frac_width), field(round_up, 0, 1), frac_width+1);
    carry = bit(rounded, frac_width);
    normal = gate('OR', carry, bit(rounded, fraction_bits));
    exponent = select(carry, exponent, arithmetic('Addition', exponent, one_exp, exp_width));
    exponent = select(normal, constant(0, exp_width), exponent);
    fraction = field(rounded, 0, fraction_bits);

    % Handle infinity and quiet NaN independently of finite rounding.
    quiet_nan = field(is_nan, 0, 1);
    if fraction_bits > 1
      quiet_nan = cat(quiet_nan, constant(0, fraction_bits-1));
    end
    exponent = select(special, exponent, constant(exp_max, exp_width));
    fraction = select(special, fraction, quiet_nan);
    output = pipe(cat(sign_out, exponent, fraction), latency-align_latency-sum_latency);
  end

  function result = align_right(value, bits, amount)
    result = value;
    for power = 0:min(exp_width, ceil(log2(bits)))-1
      result = select(bit(amount, power), result, shift_right_jam(result, bits, 2^power));
    end
    if 2^exp_width > bits
      result = select(compare(amount, constant(bits-1, exp_width), 'a>b'), ...
          result, cat(constant(0, bits-1), nonzero(value, bits)));
    end
  end

  function result = shift_right_jam(value, bits, step)
    sticky = nonzero(field(value, 0, step+1), step+1);
    if step+1 == bits
      result = cat(constant(0, step), sticky);
    else
      result = cat(constant(0, step), field(value, step+1, bits-step-1), sticky);
    end
  end

  function result = make(block, sources, varargin)
    node = node+1;
    label = sprintf('%s_%d_%d', block, lane, node);
    x = 155+85*mod(node-1, 12);
    y = 30+650*(lane-1)+27*floor((node-1)/12);
    reuse_block(blk, label, ['xbsIndex_r4/', block], 'Position', [x y x+45 y+20], varargin{:});
    for port = 1:numel(sources)
      add_line(blk, sources{port}, [label, '/', num2str(port)], 'autorouting', 'on');
    end
    result = [label, '/1'];
  end

  function result = field(value, low, bits, as_boolean)
    boolean_output = 'off';
    if nargin == 4 && as_boolean, boolean_output = 'on'; end
    result = make('Slice', {value}, 'mode', 'Lower Bit Location + Width', ...
        'base0', 'LSB of Input', 'bit0', num2str(low), 'nbits', num2str(bits), 'boolean_output', boolean_output);
  end

  function result = bit(value, low)
    result = field(value, low, 1, true);
  end

  function result = cat(varargin)
    result = make('Concat', varargin, 'num_inputs', num2str(numel(varargin)));
  end

  function result = constant(value, bits)
    result = make('Constant', {}, 'const', sprintf('%d', value), 'n_bits', num2str(bits), ...
        'arith_type', 'Unsigned', 'bin_pt', '0', 'explicit_period', 'off');
  end

  function result = select(control, zero, one)
    result = make('Mux', {control, zero, one}, 'inputs', '2', 'latency', '0');
  end

  function result = compare(a, b, mode)
    result = make('Relational', {a, b}, 'mode', mode, 'latency', '0');
  end

  function result = nonzero(value, bits)
    result = compare(value, constant(0, bits), 'a>b');
  end

  function result = gate(operation, a, b)
    result = make('Logical', {a, b}, 'logical_function', operation, 'inputs', '2', 'latency', '0');
  end

  function result = arithmetic(mode, a, b, bits)
    result = make('AddSub', {a, b}, 'mode', mode, 'precision', 'User defined', ...
        'arith_type', 'Unsigned', 'n_bits', num2str(bits), 'bin_pt', '0', ...
        'quantization', 'Truncate', 'overflow', 'Wrap', 'latency', '0', 'en', 'off', ...
        'use_behavioral_HDL', 'on', 'hw_selection', 'Fabric');
  end

  function result = pipe(value, clocks)
    result = value;
    if clocks > 0
      result = make('Delay', {value}, 'latency', num2str(clocks), 'reg_retiming', 'on');
    end
  end
end
