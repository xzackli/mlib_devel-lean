function value = mask_workspace_value(block, name)
% Read a value evaluated by Simulink in this instance's mask workspace.
workspace = get_param(block, 'MaskWSVariables');
index = find(strcmp({workspace.Name}, name), 1);
if isempty(index)
    error('casper:maskWorkspaceValue', 'Simulink did not resolve %s for %s.', name, getfullname(block));
end
value = workspace(index).Value;
end
