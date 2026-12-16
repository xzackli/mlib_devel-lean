function vector = packed_rom_init_vector(components, n_bits, bin_pt)
% Pack each row (real, imaginary) into one unsigned ROM word.
words = doubles2unsigned(components, n_bits, bin_pt, 2*n_bits).';
if 2*n_bits <= 53
    vector = mat2str(double(words), 17);
else
    % Each literal is an exact double. Join the halves only after casting.
    high = double(bitshift(words, -32));
    low = double(bitand(words, uint64(4294967295)));
    vector = sprintf('bitor(bitshift(uint64(%s), 32), uint64(%s))', ...
        mat2str(high, 17), mat2str(low, 17));
end
end
