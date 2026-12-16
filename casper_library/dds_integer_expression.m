function expression = dds_integer_expression(value)
% Preserve wide integer values when passing them through child mask text.
  if isinteger(value) && uint64(value) > uint64(flintmax)
    high = bitshift(uint64(value), -32);
    low = bitand(uint64(value), uint64(intmax('uint32')));
    expression = sprintf('bitor(bitshift(uint64(%u),32),uint64(%u))', high, low);
  else
    expression = sprintf('%.17g', double(value));
  end
end
