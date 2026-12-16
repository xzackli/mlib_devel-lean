function check_tap_cmac_ports(cmac)
% Flush custom masks (including all-literal masks) before checking their current interface.
if strcmp(get_param(cmac, 'Mask'), 'on')
    get_param(cmac, 'MaskWSVariables');
    mask_init = get_param(cmac, 'MaskInitialization');
    if ~isempty(strtrim(mask_init)) && ...
            ~strcmp(get_param(cmac, 'StaticLinkStatus'), 'resolved') && ...
            ~has_stock_mask_initialization(cmac, 'casper_library_correlator/dual_pol_cmac')
        set_param(cmac, 'MaskInitialization', mask_init);
    end
end
ports = get_param(cmac, 'PortHandles');
if numel(ports.Inport) ~= 5 || numel(ports.Outport) ~= 2 || has_execution_control_ports(ports)
    error('casper:cmacPorts', '%s requires five data inputs, two data outputs, and no control ports.', cmac);
end
end
