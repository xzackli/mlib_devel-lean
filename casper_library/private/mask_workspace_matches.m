function matches = mask_workspace_matches(workspace, name, expected, allow_numeric_class)
matches = false;
if isempty(workspace), return, end
index = find(strcmp(name, {workspace.Name}), 1);
if isempty(index), return, end
value = workspace(index).Value;
matches = (isa(value, 'double') || ...
    (nargin >= 4 && allow_numeric_class && (isnumeric(value) || islogical(value)))) && ...
    isequal(double(value), double(expected));
end
