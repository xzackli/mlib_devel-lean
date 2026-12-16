function ok = slr_delay_identity_ok(dly)
% VMC resolves legacy Xilinx links to a sysgen S-function in hdlBasic.
delay_refs = {'xbsIndex_r4/Delay', 'xbsBasic_r4/Delay', 'hdlIndex/Delay', 'hdlBasic/Delay'};
kind = get_param(dly, 'BlockType');
ok = false;
if strcmp(kind, 'Reference')
    link = strtrim(regexprep(get_param(dly, 'SourceBlock'), '\s+', ' '));
    ok = any(strcmpi(link, delay_refs));
elseif strcmp(kind, 'S-Function') && strcmp(get_param(dly, 'FunctionName'), 'sysgen') && ...
        ismember(get_param(dly, 'MaskType'), {'Delay Block', 'Xilinx Delay Block'})
    links = {get_param(dly, 'ReferenceBlock'), get_param(dly, 'AncestorBlock')};
    links = strtrim(regexprep(links, '\s+', ' '));
    ok = any(cellfun(@(link) any(strcmpi(link, delay_refs)), links));
end
if ~ok && force_reuse_enabled()
    fields = {'en', 'latency', 'reg_retiming'};
    dialog = get_param(dly, 'DialogParameters');
    mask_names = get_param(dly, 'MaskNames');
    ports = get_param(dly, 'PortHandles');
    ok = all(cellfun(@(field) isfield(dialog, field) || ismember(field, mask_names), fields)) && ...
        ismember(numel(ports.Inport), [1 2]) && isscalar(ports.Outport) && ...
        ~has_execution_control_ports(ports);
end
end
