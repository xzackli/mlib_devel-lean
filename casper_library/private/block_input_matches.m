function matches = block_input_matches(source, output, destination, input)
handles = get_param(destination, 'PortHandles');
if numel(handles.Inport) < input
    matches = false;
    return;
end
ports = get_param(destination, 'PortConnectivity');
matches = numel(ports) >= input && ...
    isequal(ports(input).SrcBlock, get_param(source, 'Handle')) && ...
    isequal(ports(input).SrcPort, output - 1);
end
