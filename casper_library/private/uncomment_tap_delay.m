function uncomment_tap_delay(delay, use_bram_delay, legacy_bram)
% reuse_block omits commented blocks, so restore managed blocks before redraw.
if nargin < 3, legacy_bram = false; end
delay_handle = getSimulinkBlockHandle(delay);
if delay_handle == -1, return, end
if ~strcmp(get_param(delay_handle, 'Commented'), 'off')
    set_param(delay_handle, 'Commented', 'off');
end
if ~any(strcmp(get_param(delay_handle, 'LinkStatus'), {'inactive', 'none'})), return, end

if use_bram_delay
    modern_names = {'din', 'dout', 'counter', 'ram', 'constant'};
    legacy_names = {'In1', 'Out1', 'Counter', 'Single Port RAM', 'Constant2'};
    if legacy_bram
        if all(cellfun(@(n) getSimulinkBlockHandle([delay '/' n]) ~= -1, legacy_names))
            managed = legacy_names;
        elseif all(cellfun(@(n) getSimulinkBlockHandle([delay '/' n]) ~= -1, modern_names))
            managed = modern_names;
        else
            return;
        end
    else
        % Finish a pending stock mask redraw before asking Simulink to
        % inspect child parameters. A nested redraw cannot replace the
        % primitive that is currently being evaluated.
        if has_stock_mask_initialization(delay_handle, 'casper_library_delays/delay_bram')
            get_param(delay_handle, 'MaskWSVariables');
        end
        managed = modern_names;
    end
else
    managed = {'din', 'dout', 'dly'};
end
% Only enable disabled children that belong to this delay layout.
disabled = find_system(delay_handle, 'SearchDepth', 1, 'LookUnderMasks', 'all', ...
    'FollowLinks', 'off', 'IncludeCommented', 'on', 'RegExp', 'on', ...
    'Type', 'block', 'Commented', '^(on|through)$');
for k = 1:numel(disabled)
    child = disabled(k);
    if child ~= delay_handle && ismember(get_param(child, 'Name'), managed)
        set_param(child, 'Commented', 'off');
    end
end
end
