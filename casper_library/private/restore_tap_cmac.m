function [position, stock] = restore_tap_cmac(blk, cmac, cmac_ref, cmac_params, compatible, stock)
position = [];
cmac_handle = getSimulinkBlockHandle(cmac);
if cmac_handle ~= -1 && ~strcmp(get_param(cmac_handle, 'Commented'), 'off')
    set_param(cmac_handle, 'Commented', 'off');
end
if cmac_handle == -1
    load_system(strtok(cmac_ref, '/'));
    add_block(cmac_ref, cmac, 'Position', [405 98 480 172]);
    stock = true;
elseif ~compatible
    if ~bdIsLoaded('casper_library_correlator')
        load_system('casper_library_correlator');
    end
    position = get_param(cmac_handle, 'Position');
    replace_block(blk, 'LookUnderMasks', 'all', 'SearchDepth', 1, ...
        'Name', 'dual_pol_cmac', cmac_ref, 'noprompt');
    stock = true;
end
status = get_param(cmac, 'StaticLinkStatus');
if ~any(strcmp(status, {'inactive', 'none'}))
    set_param(cmac, 'LinkStatus', 'inactive');
end
if stock
    restore_numeric_bindings(cmac, cmac_params(3:end), str2double(cmac_params(4:2:end)));
end
set_param(cmac, cmac_params{3:end});
end
