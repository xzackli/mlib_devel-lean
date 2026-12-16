function [match, state_args] = fir_same_state(blk, coeff, active, varargin)
% Check the saved coefficient expression as well as the mask hash before reuse.
coeff_text = '';
if active
    coeff_text = fir_coeff_string(coeff);
end
state_args = [varargin, {'coeff_text', coeff_text}];
match = same_state(blk, state_args{:});
if match
    saved = get_param(blk, 'UserData');
    match = isfield(saved, 'parameters') && isfield(saved.parameters, 'coeff_text') && ...
        isequal(saved.parameters.coeff_text, coeff_text);
end
end
