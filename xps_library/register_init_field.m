function value = register_init_field(init_val, low_bit, width, is_signed, bin_pt)
% Match Jasper's evaluated numeric or hexadecimal string init_val. Convert
% one stored field back to the exact real value required by the RWV block.
if ischar(init_val) || isstring(init_val)
    init_val = hex2dec(init_val);
end
validateattributes(init_val, {'numeric', 'logical'}, ...
    {'scalar', 'real', 'integer', 'nonnegative', '<=', double(intmax('uint32'))});
bits = mod(floor(double(init_val) / 2^low_bit), 2^width);
if is_signed && bits >= 2^(width - 1)
    bits = bits - 2^width;
end
value = pow2(bits, -bin_pt);
end
