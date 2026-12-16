function words = fir_coeff_words(coeff, width, bp)
% Return high/low words for coefficients a double-valued Constant cannot hold.
% Called on the full mask before redraw and on individual factors at the tap.
words = [];
if width == 0 || ~(isa(coeff, 'int64') || isa(coeff, 'uint64'))
    return;
end
kind = class(coeff);
% At intmax the cast back saturates and would hide the lost low bit.
wide = coeff(coeff ~= cast(double(coeff), kind) | coeff == intmax(kind));
if isempty(wide)
    return;
end

% The tap's Convert rounds and saturates the reconstructed integer.
if islogical(width), width = double(width); end
validateattributes(width, {'numeric'}, {'scalar', 'real', 'integer', 'positive', '<=', 4096}, mfilename, 'coeff_bit_width');
validateattributes(bp, {'numeric', 'logical'}, {'scalar', 'real', 'finite', 'integer'}, mfilename, 'coeff_bin_pt');
wide = wide(:);
words = [double(bitshift(wide, -32)), double(bitand(wide, cast(4294967295, kind)))];
end
