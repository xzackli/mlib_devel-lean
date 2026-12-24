function matches = block_parameters_match(block, parameters, resolve_expression, allow_literal_mask)
% Check literal options and resolve numeric expressions in the owner's scope.
matches = false;
if ~isnumeric(block), block = getSimulinkBlockHandle(block); end
if block == -1 || ~strcmp(get_param(block, 'Commented'), 'off'), return, end
dialog = get_param(block, 'DialogParameters');
mask_names = get_param(block, 'MaskNames');
allow_literal_mask = nargin >= 4 && allow_literal_mask;
is_masked = strcmp(get_param(block, 'Mask'), 'on');
check_mask_vars = is_masked && ...
    (strcmp(get_param(block, 'BlockType'), 'SubSystem') || allow_literal_mask);
if check_mask_vars, mask_vars = get_param(block, 'MaskVariables'); end
workspace_parameters = {};
for k = 1:2:numel(parameters)
    field = parameters{k};
    expected = parameters{k+1};
    if ~isfield(dialog, field) && ~any(strcmp(field, mask_names)), return, end
    expr = get_param(block, field);
    if ischar(expected) || isstring(expected)
        if ~(strcmp(expr, expected) || (strcmp(field, 'cnt_type') && strcmpi(expr, expected))), return, end
    else
        % VMC S-functions can consume numeric dialog expressions as text.
        if check_mask_vars && any(strcmp(field, mask_names))
            evaluated = ~isempty(regexp(mask_vars, ['(?:^|;)\s*' field '\s*=\s*@'], 'once'));
            if ~evaluated
                % A text-consuming mask need not interpret MATLAB expressions or whitespace.
                if ~allow_literal_mask || ~strcmp(expr, num2str(expected)), return, end
                continue;
            end
            workspace_parameters(end+1:end+2) = {field, expected};
        end
        if nargin < 3 || isempty(resolve_expression)
            [value, resolved] = slResolve(expr, block, 'expression');
        else
            [value, resolved] = resolve_expression(expr, block);
        end
        if ~resolved || ~isa(value, 'double') || ~isequal(value, double(expected)), return, end
    end
end
if ~isempty(workspace_parameters)
    workspace = get_param(block, 'MaskWSVariables');
    for k = 1:2:numel(workspace_parameters)
        if ~mask_workspace_matches(workspace, workspace_parameters{k}, workspace_parameters{k+1})
            return;
        end
    end
end
matches = true;
end
