function restore_numeric_bindings(block, parameters, expected)
% The caller applies the final dialog expressions after this repair.
if ~strcmp(get_param(block, 'BlockType'), 'SubSystem'), return, end
names = parameters(1:2:end);
expressions = parameters(2:2:end);
present = ismember(names, get_param(block, 'MaskNames'));
if ~any(present), return, end
mask = Simulink.Mask.get(block);
literal = false(size(names));
matching_dialog = false(size(names));
for k = find(present)
    literal(k) = strcmp(mask.getParameter(names{k}).Evaluate, 'off');
    matching_dialog(k) = strcmp(get_param(block, names{k}), expressions{k});
end

if any(literal)
    if strcmp(get_param(block, 'StaticLinkStatus'), 'resolved')
        set_param(block, 'LinkStatus', 'inactive');
        mask = Simulink.Mask.get(block);
    end
    for k = find(literal)
        mask.getParameter(names{k}).Evaluate = 'on';
    end
    % Refresh the declarations together so the callback sees consistent inputs.
    refresh = present;
else
    refresh = false(size(names));
    if any(matching_dialog)
        workspace = get_param(block, 'MaskWSVariables');
        for k = find(matching_dialog)
            refresh(k) = ~mask_workspace_matches(workspace, names{k}, expected(k));
        end
    end
end

if any(refresh)
    % A real dialog change is needed even if Evaluate is already on.
    for k = find(refresh & matching_dialog)
        expressions{k} = ['(' expressions{k} ')'];
    end
    changes = [names(refresh); expressions(refresh)];
    set_param(block, changes{:});
end
end
