function intact = tap_delay_parameters_intact(delay, delay_len, bram_latency, use_bram_delay)
% Check the dialog values, internal parameters, and the synchronous data path.
intact = false;
if delay_len <= 0 || ~strcmp(get_param(delay, 'Commented'), 'off'), return, end
parameters = {'DelayLen', delay_len};
if use_bram_delay
    parameters = [parameters, {'bram_latency', bram_latency}];
end
mask_names = get_param(delay, 'MaskNames');
legacy_mask = use_bram_delay && is_legacy_bram_delay_mask(mask_names);
if ~legacy_mask && ~ismember('async', mask_names), return, end
% Only the saved two-field mask can use literal bindings with literal children.
if ~block_parameters_match(delay, parameters, [], legacy_mask), return, end

delay_path = getfullname(get_param(delay, 'Handle'));
mask_vars = get_param(delay, 'MaskVariables');
delay_len_evaluated = is_evaluated(mask_vars, 'DelayLen');
bram_lat_evaluated = is_evaluated(mask_vars, 'bram_latency');
canonical = cell(0, 2);
if delay_len_evaluated
    canonical(end+1,:) = {'DelayLen', double(delay_len)};
end
if use_bram_delay
    modern_names = {'din', 'dout', 'counter', 'ram', 'constant'};
    legacy_names = {'In1', 'Out1', 'Counter', 'Single Port RAM', 'Constant2'};
    names = modern_names;
    if legacy_mask && all(cellfun(@(n) getSimulinkBlockHandle([delay_path '/' n]) ~= -1, legacy_names))
        names = legacy_names;
    end
    [din, dout, counter, ram, constant] = child_handles(delay_path, names);
    if any([din, dout, counter, ram, constant] == -1), return, end
    if ~strcmp(get_param(counter, 'Commented'), 'off') || ...
            ~strcmp(get_param(ram, 'Commented'), 'off') || ...
            ~strcmp(get_param(constant, 'Commented'), 'off'), return, end
    bitwidth = max(ceil(log2(delay_len)), 2);
    terminal = delay_len - bram_latency - 1;
    depth = 2^bitwidth;
    if bram_lat_evaluated
        canonical(end+1,:) = {'bram_latency', double(bram_latency)};
        if delay_len_evaluated
            canonical(end+1,:) = {'DelayLen - bram_latency - 1', double(terminal)};
        end
    end
    resolve_child = @(expr, block) resolve_delay_expression(expr, block, canonical);
    if xilinx_constant_identity_ok(constant)
        write_enable_ok = option_matches(constant, 'arith_type', 'Boolean') && ...
            block_parameters_match(constant, {'const', 1}, resolve_child);
    else
        write_enable_ok = force_reuse_enabled() && bram_write_enable_substitute_ok(constant);
    end
    intact = write_enable_ok && bram_counter_ports_ok(counter, 'off') && ...
        option_matches(counter, 'cnt_type', 'Count Limited') && ...
        option_matches(counter, 'operation', 'Up') && ...
        option_matches(counter, 'en', 'off') && ...
        (option_matches(counter, 'rst', 'off') || (~bram_counter_has_reset(counter) && force_reuse_enabled())) && ...
        option_matches(ram, 'write_mode', 'Read before write') && ...
        option_matches(ram, 'distributed_mem', 'Block RAM') && ...
        option_matches(ram, 'en', 'off') && ...
        block_parameters_match(counter, {'start_count', 0, 'cnt_by_val', 1, ...
            'n_bits', bitwidth, 'cnt_to', terminal, 'bin_pt', 0}, resolve_child) && ...
        block_parameters_match(ram, {'depth', depth, 'latency', bram_latency}, resolve_child) && ...
        zero_initialized_ram(ram, depth, resolve_child) && ...
        block_input_matches(din, 1, ram, 2) && block_input_matches(counter, 1, ram, 1) && ...
        block_input_matches(constant, 1, ram, 3) && block_input_matches(ram, 1, dout, 1);
else
    [din, dout, dly] = child_handles(delay_path, {'din', 'dout', 'dly'});
    if any([din, dout, dly] == -1), return, end
    if ~strcmp(get_param(dly, 'Commented'), 'off'), return, end
    resolve_child = @(expr, block) resolve_delay_expression(expr, block, canonical);
    ports = get_param(dly, 'PortHandles');
    intact = slr_delay_identity_ok(dly) && isscalar(ports.Inport) && isscalar(ports.Outport) && ...
        ~has_execution_control_ports(ports) && ...
        block_input_matches(din, 1, dly, 1) && block_input_matches(dly, 1, dout, 1) && ...
        option_matches(dly, 'en', 'off') && ...
        block_parameters_match(dly, {'latency', delay_len}, resolve_child);
end
intact = intact && strcmp(get_param(din, 'BlockType'), 'Inport') && ...
    strcmp(get_param(dout, 'BlockType'), 'Outport');
end

function zero = zero_initialized_ram(ram, depth, resolve_child)
zero = false;
if ~isfield(get_param(ram, 'DialogParameters'), 'initVector') && ...
        ~ismember('initVector', get_param(ram, 'MaskNames'))
    return;
end
% Resolving from ram starts in its parent delay's mask scope.
try
    [value, resolved] = resolve_child(get_param(ram, 'initVector'), ram);
catch
    return;
end
zero = resolved && isnumeric(value) && isreal(value) && ~isempty(value) && isvector(value) && ...
    (isscalar(value) || numel(value) == depth) && all(isfinite(value(:))) && all(value(:) == 0);
end

function evaluated = is_evaluated(mask_vars, field)
evaluated = ~isempty(regexp(mask_vars, ['(?:^|;)\s*' field '\s*=\s*@'], 'once'));
end

function matches = option_matches(block, field, expected)
matches = false;
if ~isfield(get_param(block, 'DialogParameters'), field) && ...
        ~any(strcmp(field, get_param(block, 'MaskNames')))
    return;
end
value = get_param(block, field);
matches = (ischar(value) || isstring(value)) && strcmpi(strtrim(char(value)), expected);
end

function varargout = child_handles(delay, names)
varargout = cellfun(@(name) getSimulinkBlockHandle([delay '/' name]), names, 'UniformOutput', false);
end

function [value, resolved] = resolve_delay_expression(expr, block, canonical)
% A tap callback can run before its delay mask refreshes. Only expressions
% using the verified dialog variables and arithmetic can use those values.
if ~isempty(canonical)
    match = find(strcmp(strtrim(expr), canonical(:,1)), 1);
    if ~isempty(match)
        value = canonical{match,2};
        resolved = true;
        return;
    end
end
% A deferred mask can refresh its dialog workspace without running a redraw.
delay = get_param(block, 'Parent');
if isempty(get_param(delay, 'MaskInitialization'))
    get_param(delay, 'MaskWSVariables');
end
[value, resolved] = slResolve(expr, block, 'expression');
end
