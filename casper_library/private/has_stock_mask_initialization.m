function matches = has_stock_mask_initialization(block, reference)
% A severed link leaves the stock mask initialization on the local copy.
load_system(strtok(reference, '/'));
initialization = get_param(block, 'MaskInitialization');
matches = ~isempty(initialization) && strcmp(initialization, get_param(reference, 'MaskInitialization'));
end
