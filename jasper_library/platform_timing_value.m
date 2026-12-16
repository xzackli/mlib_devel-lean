function value = platform_timing_value(block, name)
% Use the value Simulink evaluated in the platform block's mask workspace.
variables = get_param(block, 'MaskWSVariables');
if ~isempty(variables)
    index = find(strcmp({variables.Name}, name), 1);
else
    index = [];
end
if isempty(index)
    value = get_param(block, name);
else
    value = variables(index).Value;
end
if ischar(value) || isstring(value)
    value = str2double(value);
end
validateattributes(value, {'numeric', 'logical'}, {'scalar', 'real', 'finite', 'positive'}, mfilename, name);
value = double(value);
end
