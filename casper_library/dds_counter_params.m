function [counter_step, counter_width, phase_step, phase_mask] = ...
    dds_counter_params(count, freq, divisor, caller, count_error, count_message)
% The caller has validated scalar integer settings and a positive count.
  [count_fraction, count_exp] = log2(double(count));
  [div_fraction, div_exp] = log2(double(divisor));
  if count_fraction ~= 0.5 || rounded_to_power_of_two(count)
    error([caller, ':', count_error], '%s', count_message);
  end
  if div_fraction ~= 0.5 || rounded_to_power_of_two(divisor) || double(divisor) < double(count)
    error([caller, ':InvalidDivisor'], ...
      'The frequency divisor must be a power of two at least as large as the number of parallel lanes.');
  end

  counter_width = div_exp - 1;
  phase_mask = [];
  if counter_width <= 64
    % Reduce before multiplying. Shifting by log2(count) gives the exact
    % low bits of count*freq, even for uint64 inputs near intmax.
    phase_mask = bitshift(intmax('uint64'), counter_width - 64);
    if ~isinteger(freq) && freq >= 2^64
      freq = mod(double(freq), double(divisor));
    end
    phase_step = bitand(uint64(freq), phase_mask);
    counter_step = bitand(bitshift(phase_step, count_exp - 1), phase_mask);
  else
    % Wider divisors can still describe constant DDS lanes. Test divisibility
    % on the original frequency before converting an integer to double.
    step_width = div_exp - count_exp;
    if isinteger(freq) && step_width <= 64
      step_mask = bitshift(intmax('uint64'), step_width - 64);
      counter_step = double(bitand(uint64(freq), step_mask)) * double(count);
      phase_step = double(freq);
    else
      phase_step = mod(double(freq), double(divisor));
      counter_step = mod(phase_step, pow2(step_width)) * double(count);
    end
  end
end

function rounded = rounded_to_power_of_two(value)
% A nearby integer can round to a power of two on conversion to double.
  rounded = false;
  if isinteger(value)
    value = uint64(value);
    rounded = bitand(value, value - uint64(1)) ~= 0;
  end
end
