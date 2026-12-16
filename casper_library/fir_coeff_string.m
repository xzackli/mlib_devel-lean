function expr = fir_coeff_string(coeff)
% Serialize an evaluated coefficient mask, including integer vectors.
if isa(coeff, 'int64') || isa(coeff, 'uint64')
    % A decimal literal is parsed as double before an integer cast. Both
    % halves fit exactly in double, and the shift and sum run in the original class.
    kind = class(coeff);
    high = double(bitshift(coeff, -32));
    low = double(bitand(coeff, cast(4294967295, kind)));
    expr = sprintf('bitshift(%s(%s),32)+%s(%s)', kind, mat2str(high, 17), ...
        kind, mat2str(low, 17));
else
    % Logical, single and smaller integer inputs all convert losslessly.
    expr = mat2str(double(coeff), 17);
end
end
