function matches = cmac_parameters_match(block, n_bits, acc_len, add_latency, mult_latency, mult_type, stock)
switch mult_type
    case 2
        implementation = 'standard core';
    case 1
        implementation = 'embedded multiplier core';
    otherwise
        implementation = 'behavioral HDL';
end
% Custom masks may consume canonical dialog text instead of evaluated numbers.
matches = block_parameters_match(block, {'mult_latency', mult_latency, 'add_latency', add_latency, ...
    'acc_len', acc_len, 'n_bits_in', n_bits, 'bin_pt_in', n_bits - 1, ...
    'multiplier_implementation', implementation}, [], ~stock);
end
