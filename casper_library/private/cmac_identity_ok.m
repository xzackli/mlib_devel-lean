function [ok, stock] = cmac_identity_ok(cmac, cmac_ref)
ok = false;
stock = false;
h = getSimulinkBlockHandle(cmac);
if h == -1 || ~strcmp(get_param(h, 'Mask'), 'on')
    return;
end
status = get_param(h, 'StaticLinkStatus');
link = '';
if strcmp(status, 'resolved')
    link = get_param(h, 'ReferenceBlock');
elseif ismember(status, {'inactive', 'implicit'})
    link = get_param(h, 'AncestorBlock');
end
link = strtrim(regexprep(link, '\s+', ' '));
legacy_ref = strrep(cmac_ref, 'casper_library_correlator/', 'casper_library/Correlator/');
stock = any(strcmpi(link, {cmac_ref, legacy_ref}));
if ~stock
    if ~force_reuse_enabled(), return, end
    stock = strcmp(status, 'none') && has_stock_mask_initialization(h, cmac_ref);
elseif strcmp(status, 'inactive')
    % The disabled link retains its ancestor even if its mask was edited.
    if force_reuse_enabled()
        stock = has_stock_mask_initialization(h, cmac_ref);
    elseif ~has_stock_mask_initialization(h, cmac_ref)
        return;
    end
end
ports = get_param(h, 'PortHandles');
required = {'mult_latency', 'add_latency', 'acc_len', 'n_bits_in', 'bin_pt_in', 'multiplier_implementation'};
ok = numel(ports.Inport) == 5 && numel(ports.Outport) == 2 && ...
    ~has_execution_control_ports(ports) && ...
    all(ismember(required, get_param(h, 'MaskNames')));
end
