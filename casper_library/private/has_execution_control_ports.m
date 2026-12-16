function [present, handles] = has_execution_control_ports(ports)
fields = {'Enable', 'Trigger', 'Ifaction', 'IfAction', 'Action', 'Reset', 'State'};
handles = [];
for field = fields
    if isfield(ports, field{1})
        handles = [handles, reshape(ports.(field{1}), 1, [])];
    end
end
present = ~isempty(handles);
end
