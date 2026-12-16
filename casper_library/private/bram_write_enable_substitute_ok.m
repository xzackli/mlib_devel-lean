function ok = bram_write_enable_substitute_ok(block)
% A Simulink Constant drives its Value, even if its mask exposes const.
ok = false;
if ~strcmp(get_param(block, 'BlockType'), 'Constant') || ...
        ~strcmp(get_param(block, 'Commented'), 'off')
    return;
end
is_masked = strcmp(get_param(block, 'Mask'), 'on');
ws = [];
ws_names = {};
if is_masked
    ws = get_param(block, 'MaskWSVariables');
    mask_init = get_param(block, 'MaskInitialization');
    if ~isempty(strtrim(mask_init)) && ...
            ~strcmp(get_param(block, 'StaticLinkStatus'), 'resolved')
        set_param(block, 'MaskInitialization', mask_init);
        ws = get_param(block, 'MaskWSVariables');
    end
    if ~isempty(ws)
        ws_names = {ws.Name};
    end
end
ports = get_param(block, 'PortHandles');
if ~isempty(ports.Inport) || ~isscalar(ports.Outport) || has_execution_control_ports(ports)
    return;
end
out_type = strtrim(get_param(block, 'OutDataTypeStr'));
exact_types = {'Inherit: Inherit from ''Constant value''', 'boolean', ...
    'double', 'single', 'int8', 'uint8', 'int16', 'uint16', ...
    'int32', 'uint32', 'int64', 'uint64'};
if ~any(strcmp(out_type, exact_types))
    return;
end
expr = strtrim(get_param(block, 'Value'));
if isempty(expr)
    return;
end
% Route both masked and unmasked Constants through the side-effect-free,
% iterative structural mtree evaluator (never calling slResolve(..., 'expression')).
try
    tree = mtree(expr);
    if tree.isempty || any(tree.iskind('ERR')) || ~tree.root.Next.isempty
        return;
    end
    root = tree.root;
    if iskind(root, 'PRINT') || iskind(root, 'EXPR')
        root = root.Arg;
    end
    [value, resolved] = eval_constant_node_iter(root, block, ws, ws_names);
catch
    return;
end
ok = resolved && is_builtin_real_scalar(value) && value == 1;
end

function [value, ok] = eval_constant_node_iter(node, block, ws, ws_names)
value = [];
ok = false;

% Phase 1: Iteratively peel outer parentheses and unary +/- operators.
unary_ops = {};
while true
    if node.isempty
        return;
    end
    if iskind(node, 'PARENS')
        node = node.Arg;
    elseif iskind(node, 'UPLUS')
        unary_ops{end+1} = '+'; %#ok<AGROW>
        node = node.Arg;
    elseif iskind(node, 'UMINUS')
        unary_ops{end+1} = '-'; %#ok<AGROW>
        node = node.Arg;
    else
        break;
    end
end

% Phase 2: Iteratively peel chained scalar struct field accesses.
fields = {};
while true
    if node.isempty
        return;
    end
    if iskind(node, 'PARENS')
        node = node.Arg;
    elseif iskind(node, 'DOT')
        if ~iskind(node.Right, 'FIELD')
            return;
        end
        fields{end+1} = char(string(node.Right)); %#ok<AGROW>
        node = node.Left;
    elseif iskind(node, 'DOTLP')
        fname = extract_literal_field(node.Right);
        if isempty(fname)
            return;
        end
        fields{end+1} = fname; %#ok<AGROW>
        node = node.Left;
    else
        break;
    end
end

% Phase 3: Evaluate the root leaf (bare 0-arg CALL without parens -> ID).
if iskind(node, 'CALL') && node.Right.isempty && iskind(node.Left, 'ID') && ...
        strcmp(strtrim(char(tree2str(node))), char(string(node.Left)))
    node = node.Left;
end

if iskind(node, 'INT') || iskind(node, 'DOUBLE')
    value = str2double(char(string(node)));
    if ~isfinite(value)
        return;
    end
elseif iskind(node, 'HEX') || iskind(node, 'BINARY')
    [value, leaf_ok] = eval_radix_literal(char(string(node)));
    if ~leaf_ok
        return;
    end
elseif iskind(node, 'ID')
    name = char(string(node));
    idx = find(strcmp(name, ws_names), 1);
    if ~isempty(idx)
        value = ws(idx).Value;
    else
        try
            [value, var_ok] = slResolve(name, block, 'variable');
        catch
            return;
        end
        if ~var_ok
            if any(strcmp(name, {'true', 'false'}))
                value = strcmp(name, 'true');
            else
                return;
            end
        end
    end
else
    return;
end

% Phase 4: Replay chained struct field accesses from root outward.
for k = numel(fields):-1:1
    if ~is_plain_scalar_struct(value) || ~isfield(value, fields{k})
        return;
    end
    value = value.(fields{k});
end

% Phase 5: Replay unary +/- operators with native MATLAB class semantics.
for k = numel(unary_ops):-1:1
    if ~is_builtin_real_scalar(value)
        return;
    end
    if unary_ops{k} == '+'
        value = +value;
    else
        value = -value;
    end
end

ok = true;
end

function fname = extract_literal_field(rhs)
fname = '';
while ~rhs.isempty && iskind(rhs, 'PARENS')
    rhs = rhs.Arg;
end
if rhs.isempty
    return;
end
if iskind(rhs, 'CHARVECTOR')
    raw = char(string(rhs));
    if numel(raw) < 2
        return;
    end
    candidate = strrep(raw(2:end-1), '''''', '''');
elseif iskind(rhs, 'STRING')
    raw = char(string(rhs));
    if numel(raw) < 2
        return;
    end
    candidate = strrep(raw(2:end-1), '""', '"');
else
    return;
end
if isvarname(candidate)
    fname = candidate;
end
end

function [value, ok] = eval_radix_literal(token)
value = [];
ok = false;
if isempty(regexp(token, '^0[xX][0-9A-Fa-f]+([uUsS](8|16|32|64))?$', 'once')) && ...
        isempty(regexp(token, '^0[bB][01]+([uUsS](8|16|32|64))?$', 'once'))
    return;
end
try
    value = eval(token);
    ok = is_builtin_real_scalar(value);
catch
    ok = false;
end
end

function tf = is_plain_scalar_struct(v)
% Use non-overloadable builtin checks so user objects cannot spoof or throw.
tf = strcmp(builtin('class', v), 'struct') && builtin('isscalar', v);
end

function tf = is_builtin_real_scalar(v)
% Restrict to built-in numeric/logical scalars without invoking object methods.
classes = {'double', 'single', 'logical', 'int8', 'uint8', ...
    'int16', 'uint16', 'int32', 'uint32', 'int64', 'uint64'};
tf = any(strcmp(builtin('class', v), classes)) && ...
    builtin('isreal', v) && builtin('isscalar', v);
end
