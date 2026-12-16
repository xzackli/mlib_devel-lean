function intact = delay_wiring_intact(delay, source, destination, delay_len, bram_latency, use_bram_delay, legacy_mask)
% A saved tap state requires a correctly configured delay and both data edges.
intact = false;
delay = getSimulinkBlockHandle(delay);
source = getSimulinkBlockHandle(source);
destination = getSimulinkBlockHandle(destination);
if any([delay, source, destination] == -1), return, end
if ~strcmp(get_param(delay, 'Commented'), 'off'), return, end

if use_bram_delay
    expected_type = 'delay_bram';
else
    expected_type = 'delay_slr';
end
if ~strcmp(get_param(delay, 'MaskType'), expected_type), return, end
ports = get_param(delay, 'PortHandles');
if ~isscalar(ports.Inport) || ~isscalar(ports.Outport) || has_execution_control_ports(ports), return, end
mask_names = get_param(delay, 'MaskNames');
if any(strcmp('async', mask_names))
    if ~strcmp(get_param(delay, 'async'), 'off'), return, end
elseif ~use_bram_delay || ~legacy_mask || ~is_legacy_bram_delay_mask(mask_names)
    % The saved two-field BRAM mask on the legacy baseline tap is synchronous.
    return;
end
if ~tap_delay_parameters_intact(delay, delay_len, bram_latency, use_bram_delay), return, end

delay_ports = get_param(delay, 'PortConnectivity');
destination_ports = get_param(destination, 'PortConnectivity');
intact = ~isempty(delay_ports) && ~isempty(destination_ports) && ...
    isequal(delay_ports(1).SrcBlock, source) && isequal(delay_ports(1).SrcPort, 0) && ...
    isequal(destination_ports(1).SrcBlock, delay) && isequal(destination_ports(1).SrcPort, 0);
end
