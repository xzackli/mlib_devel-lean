function present = bram_counter_has_reset(counter)
present = isfield(get_param(counter, 'DialogParameters'), 'rst') || ...
    ismember('rst', get_param(counter, 'MaskNames'));
end
