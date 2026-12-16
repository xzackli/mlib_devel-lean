function ok = bram_counter_ports_ok(counter, async)
if strcmp(get_param(counter, 'BlockType'), 'SubSystem') && strcmp(get_param(counter, 'Mask'), 'on')
    get_param(counter, 'MaskWSVariables');
    mask_init = get_param(counter, 'MaskInitialization');
    if ~isempty(strtrim(mask_init)) && ...
            ~strcmp(get_param(counter, 'StaticLinkStatus'), 'resolved')
        set_param(counter, 'MaskInitialization', mask_init);
    end
end
ports = get_param(counter, 'PortHandles');
ok = numel(ports.Inport) == double(strcmp(async, 'on')) && isscalar(ports.Outport) && ...
    ~has_execution_control_ports(ports);
end
