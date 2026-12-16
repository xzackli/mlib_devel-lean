function intact = cmac_wiring_intact(blk, cmac, sources)
intact = false;
cmac_handle = getSimulinkBlockHandle(cmac);
acc_handle = getSimulinkBlockHandle([blk '/acc_out']);
valid_handle = getSimulinkBlockHandle([blk '/valid_out']);
if cmac_handle == -1 || acc_handle == -1 || valid_handle == -1
    return;
end
ports = get_param(cmac_handle, 'PortConnectivity');
acc = get_param(acc_handle, 'PortConnectivity');
valid = get_param(valid_handle, 'PortConnectivity');
source_handles = cellfun(@(name) getSimulinkBlockHandle([blk '/' name]), sources);
if any(source_handles == -1) || numel(ports) < numel(sources) || isempty(acc) || isempty(valid)
    return;
end
intact = isequal([ports(1:numel(sources)).SrcBlock, acc(1).SrcBlock, valid(1).SrcBlock], ...
        [source_handles, cmac_handle, cmac_handle]) && ...
    isequal([ports(1:numel(sources)).SrcPort, acc(1).SrcPort, valid(1).SrcPort], ...
        [zeros(1, numel(sources)), 0, 1]);
end
