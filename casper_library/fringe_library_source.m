function source = fringe_library_source(blk, replacement_source)
% Recognize saved fringe links and verify copies whose links no longer protect their contents.
source = '';
verifying = nargin == 2;
if ~strcmp(get_param(blk, 'Type'), 'block'), return, end
types = {'finedelay_fstop_prog', 'finedelay_fstop_prog_cordic'};
prefix = 'casper_library_delays/';
status = get_param(blk, 'StaticLinkStatus');
type = get_param(blk, 'MaskType');
if isempty(type) && strcmp(status, 'unresolved')
    type = unresolved_casper_mask(blk);
    if isempty(type)
        saved = inactive_casper_source(blk);
        if ismember(saved, strcat(prefix, types)), type = erase(saved, prefix); end
    end
end
if ~ismember(type, types), return, end
canonical = [prefix type];
historical = ['casper_library/Delays/' type];
cordic = strcmp(type, types{2});
path = getfullname(blk);
if ~verifying && ismember(path, {canonical, historical}), return, end
if ~ismember(status, {'none', 'inactive'})
    if strcmp(inactive_casper_source(blk), canonical), source = canonical; end
    return
end
if strcmp(status, 'inactive')
    if ~strcmp(inactive_casper_source(blk), canonical), return, end
elseif ~cordic || any(~strcmp(forward_sources(child_links(blk)), canonical))
    return
end
if ~strcmp(get_param(blk, 'BlockType'), 'SubSystem') || ...
        (verifying && ~strcmp(replacement_source, canonical))
    return
end

if ~bdIsLoaded('casper_library_delays'), load_system('casper_library_delays'); end
if ~same_mask_signature(path, canonical, ~verifying), return, end
fields = {'n_input', 'fft_len', 'fft_cycle_bits', 'fft_bits', 'theta_bits'};
if cordic
    fields = [fields, {'theta_binary_bits', 'sync_period', 'stages'}];
else
    fields{end+1} = 'sine_cos_bits';
end
geometry = struct;
for field = fields
    % Read the raw binding without requesting MaskWSVariables on the fringe
    % owner. Its initializer can redraw the circuitry we are inspecting.
    value = numeric_binding(get_param(path, field{1}), path);
    if ~isscalar(value), value = NaN; end
    geometry.(field{1}) = value;
end
ports = get_param(path, 'PortHandles');
lanes = numel(ports.Outport) - 1;
if lanes < 1 || numel(ports.Inport) ~= 5 + lanes
    return
end
if lanes == geometry.n_input && stock_fringe(path, canonical, cordic, lanes, geometry, true)
    source = canonical;
elseif ~verifying && lanes == 2 && isempty(strtrim(get_param(path, 'MaskInitialization'))) && ...
        (~cordic || geometry.stages == numeric_binding(get_param(canonical, 'stages'), canonical)) && ...
        stock_fringe(path, canonical, cordic, lanes, geometry, false)
    source = canonical;
end
end

function match = stock_fringe(path, template, cordic, lanes, geometry, generated)
% The two shipped lane layouts are wired alike within each variant. Map the
% actual lane names to the shipped template, including LUT's lane-count-
% dependent suffixes for Logical and Delay.
shared = {'sync', 'theta_fract', 'theta_fs', 'fft_fs', 'en_theta_fs', 'sync_out'};
if cordic
    shared = [shared, {'sync_delay1', 'sync_delay2', 'sync_delay3', 'sync_delay4', 'sync_delay5'}];
else
    shared{end+1} = 'sync_delay';
end
match = false;
expected = shared;
overrides = repmat({{}}, size(shared));
if generated && cordic, overrides{9} = {'DelayLen', geometry.stages + 3}; end
if ~mapped_children(path, template, shared, shared, numel(shared), overrides), return, end
for lane = 1:lanes
    stock_lane = min(lane, 2);
    [names, bindings] = lane_children(cordic, lane, lanes, geometry, generated);
    stock_names = lane_children(cordic, stock_lane, 2, geometry, false);
    expected = [expected, names];
    % The shipped Port values reflect only the first two lanes.
    if generated
        bindings{1} = {'Port', 5 + lane};
        bindings{2} = {'Port', 1 + lane};
    end
    if ~mapped_children(path, template, [shared, names], [shared, stock_names], ...
            numel(shared), bindings, numel(shared)+1, generated && ~cordic)
        return
    end
end
match = same_children(path, expected);
end

function [names, bindings] = lane_children(cordic, lane, lanes, g, generated)
suffix = num2str(lane);
names = {sprintf('pol%d_in', lane-1), sprintf('out%d', lane-1)};
bindings = {{}, {}};
if cordic
    names = [names, strcat({'Fine_del_sub_blk', 'Fringe_sub_blk', 'Fract_Fringe_Adder', ...
        'CORDIC_SINCOS', 'Datatype_Conv_Cos', 'Datatype_Conv_Sine', 'Input_Del'}, suffix), ...
        strcat({'c_to_ri', 'cmult_4bit_em', 'ri_to_c'}, suffix), ...
        {sprintf('Convert%d', 2*lane), sprintf('Convert%d', 2*lane+1)}];
else
    names = [names, strcat({'Fract_Theta_Reg', 'Fract_Theta_Mult', 'Fringe_Rate_Reg', 'FFT_Cycle_Cnt', ...
        'FFT_Length', 'Fringe_Theta_Cnt', 'fstop_sel', 'fstop_mux', 'Relational_sel', ...
        'posedge', 'pulse_ext', 'Fract_Fringe_Adder', 'SineCosine', 'Input_Del'}, suffix), ...
        {sprintf('FFT_Chnl_Cnt%d', 2*lane-1), sprintf('FFT_Chnl_Cnt%d', 2*lane), ...
         sprintf('Logical%d', lane), sprintf('Logical%d', lane+lanes), sprintf('Logical%d', lane+2*lanes), ...
         sprintf('Delay%d', lane), sprintf('Delay%d', lane+lanes), sprintf('Delay%d', lane+2*lanes), ...
         sprintf('Relational%d', 2*lane-1), sprintf('Relational%d', 2*lane), sprintf('Convert%d', 3*lane-2), ...
         ['c_to_ri' suffix], ['cmult' suffix], ['ri_to_c' suffix], ...
         sprintf('Convert%d', 3*lane-1), sprintf('Convert%d', 3*lane)}];
end
if ~generated
    bindings = repmat({{}}, size(names));
    return
end
convert = {'arith_type', 'Signed', 'latency', 0, ...
    'n_bits', 'double(fft_bits)', 'bin_pt', 'double(fft_bits)-1'};
complex_input = {'n_bits', g.fft_bits, 'bin_pt', g.fft_bits-1};
multiply = {'mult_latency', 2, 'add_latency', 0};
if cordic
    phase = {'fft_len', g.fft_len, 'theta_bits', g.theta_bits, 'theta_binary_bits', g.theta_binary_bits};
    widths = {'theta_binary_bits', g.theta_binary_bits, 'fft_bits', g.fft_bits};
    pipeline = sprintf('ones(1,%.0f)', g.stages);
    bindings = [bindings, {phase, [phase, {'fft_cycle_bits', g.fft_cycle_bits, 'sync_period', g.sync_period}], ...
        {'n_bits', g.theta_bits, 'bin_pt', g.theta_binary_bits}, ...
        {'stages', g.stages, 'pe_nbits', g.theta_bits, 'pe_binpt', g.theta_binary_bits, ...
         'pipeline_x', pipeline, 'prev_stages', g.stages, 'pipeline', pipeline}, ...
        widths, widths, {'latency', g.stages+13}, ...
        complex_input, multiply, {}, convert, convert}];
else
    % Include the fixed settings written by the initializer so a newly
    % installed primitive can be checked against its own remaining defaults.
    fft_width = ceil(log2(g.fft_len/g.n_input));
    counter = {'cnt_type', 'Free Running', 'bin_pt', 0, 'arith_type', 'Unsigned', 'operation', 'Up'};
    logical_opts = {'inputs', 2, 'precision', 'Full', 'arith_type', 'Unsigned', ...
        'n_bits', 1, 'bin_pt', 0, 'align_bp', 'on', 'latency', 0};
    logical_or = [logical_opts, {'logical_function', 'OR'}];
    constant = {'arith_type', 'Unsigned', 'bin_pt', 0, 'explicit_period', 'on', 'period', 1};
    equal = {'mode', 'a=b', 'latency', 0};
    bindings = [bindings, {{'en', 'on'}, ...
        {'precision', 'User Defined', 'arith_type', 'Unsigned', 'n_bits', g.theta_bits, ...
         'bin_pt', 0, 'use_embedded', 'on', 'pipeline', 'on', 'use_rpm', 'on'}, {'en', 'on'}, ...
        [counter, {'n_bits', g.fft_cycle_bits, 'cnt_by_val', 1, 'rst', 'on', 'en', 'on'}], ...
        [constant, {'const', g.fft_len/g.n_input-1, 'n_bits', fft_width}], ...
        [counter, {'n_bits', g.theta_bits, 'cnt_by_val', 1, 'explicit_period', 'on', ...
         'period', 1, 'load_pin', 'on', 'en', 'on'}], ...
        [constant, {'n_bits', g.fft_cycle_bits, 'const', 0}], {'inputs', 2, 'precision', 'Full'}, ...
        {'mode', 'a!=b', 'latency', 0}, {}, {'pulse_len', '2^27'}, ...
        {'mode', 'Addition', 'precision', 'User Defined', 'arith_type', 'Unsigned', ...
         'n_bits', g.theta_bits, 'bin_pt', 0, 'quantization', 'Truncate', 'overflow', 'Wrap', 'latency', 2}, ...
        {'bit_width', g.sine_cos_bits, 'depth_bits', g.theta_bits}, {'latency', 7}, ...
        [counter, {'n_bits', ceil(log2(g.fft_len)), 'start_count', lane-1, 'cnt_by_val', g.n_input, 'rst', 'on'}], ...
        [counter, {'n_bits', fft_width, 'start_count', 0, 'cnt_by_val', 1, 'rst', 'on'}], ...
        logical_or, [logical_opts, {'logical_function', 'AND'}], logical_or, ...
        {'latency', 1}, {'latency', 1}, {'latency', 2}, equal, equal, ...
        {'gui_display_data_type', 'Boolean', 'arith_type', 'Boolean', 'latency', 0}, ...
        complex_input, multiply, {}, convert, convert}];
end
end

function match = mapped_children(path, template, names, stock_names, shared_count, overrides, first, generated_lut)
% Compare each input driver against its counterpart, including branch sinks
% and unconnected ports. Extra children, ports and drivers fail the match.
if nargin < 7, first = 1; end
if nargin < 8, generated_lut = false; end
match = false;
for k = first:numel(names)
    child = getSimulinkBlockHandle([path '/' names{k}]);
    stock = getSimulinkBlockHandle([template '/' stock_names{k}]);
    if child == -1 || stock == -1 || ...
            ~strcmp(get_param(child, 'Commented'), get_param(stock, 'Commented')) || ...
            ~stock_child(child, stock, overrides{k-first+1}, generated_lut)
        return
    end
    actual = get_param(child, 'PortHandles');
    expected = get_param(stock, 'PortHandles');
    if numel(actual.Inport) ~= numel(expected.Inport) || numel(actual.Outport) ~= numel(expected.Outport)
        return
    end
    for port = 1:numel(expected.Inport)
        driver = signal_driver(expected.Inport(port));
        actual_driver = signal_driver(actual.Inport(port));
        if driver == -1
            if actual_driver ~= -1, return, end
            continue
        end
        stock_name = get_param(get_param(driver, 'Parent'), 'Name');
        index = find(strcmp(stock_names, stock_name), 1);
        if isempty(index) || (k <= shared_count && index > shared_count) || actual_driver == -1
            return
        end
        producer = get_param(actual_driver, 'Parent');
        if ~strcmp(get_param(producer, 'Name'), names{index}) || ...
                ~strcmp(get_param(producer, 'Parent'), path) || ...
                get_param(actual_driver, 'PortNumber') ~= get_param(driver, 'PortNumber')
            return
        end
    end
end
match = true;
end

function match = stock_child(child, stock, overrides, generated_lut)
path = getfullname(child);
template = getfullname(stock);
links = child_links(stock);
sources = forward_sources(strrep(links, '$bdroot/', [bdroot(template) '/']));
kind = get_param(stock, 'BlockType');
vendor = regexp(sources, '^(?:xbs(?!Replacements)\w*|hdl\w*)/(.+)$', 'tokens', 'once');
vendor = vendor(~cellfun(@isempty, vendor));
if ~isempty(vendor)
    primitive = vendor{1}{1};
    match = false;
    if ~xilinx_primitive_matches(child, primitive), return, end
    fields = primitive_parameters(stock);
    match = ~isempty(fields) && dialog_matches(child, stock, fields, overrides);
    if ~match && generated_lut
        % A retained primitive inherits the saved drawing's settings. A
        % new primitive inherits the installed generator library's defaults.
        installed = vendor_template(child, primitive);
        if installed ~= -1
            fields = primitive_parameters(installed);
            match = ~isempty(fields) && dialog_matches(child, installed, fields, overrides);
        end
    end
    return
end
casper = sources(startsWith(sources, 'casper_library_'));
if ~isempty(casper)
    source = casper{1};
    match = false;
    if ~linked_child_source(child, source)
        % The shipped edge detector and the LUT redraw's posedge block
        % detect the same edge, with distinct masks and implementations.
        posedge = 'casper_library_misc/posedge';
        if ~generated_lut || ~strcmp(source, 'casper_library_misc/edge_detect') || ...
                ~linked_child_source(child, posedge) || ...
                ~strcmp(get_param(stock, 'edge'), 'Rising') || ~strcmp(get_param(stock, 'polarity'), 'Active High')
            return
        end
        if ~bdIsLoaded('casper_library_misc'), load_system('casper_library_misc'); end
        source = posedge;
        stock = posedge;
    end
    match = same_mask_signature(child, stock, false) && ...
        dialog_matches(child, stock, get_param(stock, 'MaskNames'), overrides);
    if ~match || ~strcmp(get_param(child, 'StaticLinkStatus'), 'inactive'), return, end
    if strcmp(source, 'casper_library_downconverter/sincos')
        match = stock_sincos(path);
    else
        lib = strtok(source, '/');
        if ~bdIsLoaded(lib), load_system(lib); end
        match = same_mask_signature(path, source, false) && stock_system(path, source);
    end
    return
end
match = strcmp(get_param(child, 'BlockType'), kind);
if ~match, return, end
if ~isempty(sources)
    match = isequal(unique(sources), unique(forward_sources(child_links(child))));
    if ~match, return, end
end
if strcmp(kind, 'SubSystem')
    match = same_mask_signature(path, template, false) && ...
        dialog_matches(child, stock, get_param(stock, 'MaskNames'), overrides);
    if ~match, return, end
    if strcmp(get_param(stock, 'MaskType'), 'Xilinx CORDIC SINCOS')
        match = stock_cordic(path, template);
    else
        match = stock_system(path, template);
    end
elseif strcmp(kind, 'S-Function')
    match = strcmp(get_param(child, 'FunctionName'), get_param(stock, 'FunctionName')) && ...
        dialog_matches(child, stock, [primitive_parameters(stock); {'block_type'}], overrides);
elseif ismember(kind, {'Inport', 'Outport'})
    match = port_settings_match(child, stock, overrides);
else
    match = dialog_matches(child, stock, dialog_names(stock), overrides);
end
end

function match = linked_child_source(child, source)
match = false;
if ~ismember(get_param(child, 'BlockType'), {'SubSystem', 'Reference'}) || ...
        ~ismember(get_param(child, 'StaticLinkStatus'), {'resolved', 'implicit', 'inactive', 'unresolved'})
    return
end
links = child_links(child);
relative = startsWith(links, '$bdroot/');
sources = forward_sources(strrep(links, '$bdroot/', [bdroot(getfullname(child)) '/']));
if any(relative) && any(strcmp(sources(~relative), source))
    % Use an absolute source to corroborate a copied library-local reference.
    local = erase(links(relative), '$bdroot/');
    indices = find(relative);
    for k = 1:numel(local)
        historical = ['casper_library/' local{k}];
        forwarded = forward_sources({historical});
        if ~strcmp(forwarded{1}, historical)
            sources{indices(k)} = forwarded{1};
        else
            sources{indices(k)} = [strtok(source, '/') '/' local{k}];
        end
    end
end
match = ~isempty(sources) && all(strcmp(sources, source));
end

function sources = forward_sources(links)
% Forwarding the whole historical path covers every category in the table.
sources = cellfun(@casper_library_forwarding_table, links, 'UniformOutput', false);
end

function match = same_mask_signature(path, template, allow_empty)
names = get_param(path, 'MaskNames');
expected = get_param(template, 'MaskNames');
[sorted_names, order_a] = sort(names(:));
[sorted_expected, order_b] = sort(expected(:));
init = strtrim(get_param(path, 'MaskInitialization'));
match = strcmp(get_param(path, 'MaskType'), get_param(template, 'MaskType')) && ...
    isequal(sorted_names, sorted_expected) && ...
    strcmp(get_param(path, 'MaskVariables'), get_param(template, 'MaskVariables')) && ...
    (strcmp(init, strtrim(get_param(template, 'MaskInitialization'))) || (allow_empty && isempty(init))) && ...
    same_mask_callbacks(path, template, order_a, order_b) && ...
    same_callbacks(path, template);
end

function match = same_mask_callbacks(path, template, order_a, order_b)
a = get_param(path, 'MaskCallbacks');
b = get_param(template, 'MaskCallbacks');
if isempty(a) && isempty(b)
    match = true;
    return
end
if numel(a) ~= numel(order_a) || numel(b) ~= numel(order_b)
    match = false;
    return
end
match = isequal(strtrim(a(order_a)), strtrim(b(order_b)));
end

function match = same_callbacks(path, template)
callbacks = {'CopyFcn', 'DeleteFcn', 'UndoDeleteFcn', 'LoadFcn', 'ModelCloseFcn', ...
    'PreSaveFcn', 'PostSaveFcn', 'InitFcn', 'StartFcn', 'PauseFcn', 'ContinueFcn', ...
    'StopFcn', 'NameChangeFcn', 'ClipboardFcn', 'DestroyFcn', 'PreCopyFcn', 'OpenFcn', ...
    'CloseFcn', 'PreDeleteFcn', 'ParentCloseFcn', 'MoveFcn'};
actual = get_param(path, 'ObjectParameters');
stock = get_param(template, 'ObjectParameters');
match = false;
for callback = callbacks
    name = callback{1};
    a = '';
    b = '';
    if isfield(actual, name), a = strtrim(get_param(path, name)); end
    if isfield(stock, name), b = strtrim(get_param(template, name)); end
    if ~strcmp(a, b), return, end
end
match = true;
end

function match = stock_system(path, template)
names = get_param(template, 'Blocks');
match = same_children(path, names) && ...
    mapped_children(path, template, names, names, numel(names), repmat({{}}, size(names)), 1, false);
end

function match = stock_cordic(path, template)
% The vendor callback copies PE1 for each iteration and wires x/y/z by
% ordinal. Quadrant Map and Quadrant Correct keep their shipped graphs.
stages = numeric_binding(get_param(path, 'stages'), path);
parallel = 'CORDIC Fine Angle PE';
pe = [path '/' parallel];
pe_handle = getSimulinkBlockHandle(pe);
stock_pe = [template '/' parallel];
match = false;
if pe_handle == -1 || ~strcmp(get_param(pe_handle, 'BlockType'), 'SubSystem'), return, end
installed_stages = numel(get_param(pe_handle, 'Blocks')) - 6;
if ~isscalar(stages) || installed_stages < 1 || stages ~= installed_stages || ...
        ~strcmp(get_param(pe, 'Commented'), 'off') || ~same_mask_signature(pe, stock_pe, false) || ...
        ~value_matches(get_param(path, 'prev_stages'), installed_stages, path, 'prev_stages') || ...
        ~value_matches(get_param(path, 'pipeline'), ones(1, installed_stages), path, 'pipeline')
    return
end
names = get_param(template, 'Blocks');
if ~same_children(path, names), return, end
% The PE subsystem's outer connections are still checked against the template.
outer = names(~strcmp(names, parallel));
if ~mapped_children(path, template, [parallel; outer(:)].', [parallel; outer(:)].', 0, ...
        repmat({{}}, size(outer)), 2, false)
    return
end
inputs = {'x', 'y', 'z'};
outputs = {'X', 'Y', 'Terminator'};
stages_names = arrayfun(@(n) sprintf('CORDIC PE%d', n), 1:stages, 'UniformOutput', false);
if ~same_children(pe, [inputs, outputs, stages_names]), return, end
for name = [inputs, outputs]
    child = [pe '/' name{1}];
    if ~stock_child(child, [stock_pe '/' name{1}], {}, false) || ~strcmp(get_param(child, 'Commented'), 'off')
        return
    end
end
for n = 1:stages
    iter = [pe '/' stages_names{n}];
    first = [stock_pe '/CORDIC PE1'];
    if getSimulinkBlockHandle(iter) == -1 || ~strcmp(get_param(iter, 'BlockType'), 'SubSystem') || ...
            ~same_mask_signature(iter, first, false) || ...
            ~strcmp(get_param(iter, 'Commented'), 'off') || ...
            ~dialog_matches(iter, first, get_param(first, 'MaskNames'), ...
                {'ii', n-1, 'pipeline', sprintf('pipeline(1,%d)', n)}) || ...
            ~stock_system(iter, first)
        return
    end
    ports = get_param(iter, 'PortHandles');
    if numel(ports.Inport) ~= 3 || numel(ports.Outport) ~= 3, return, end
    for k = 1:3
        if n == 1
            previous = get_param([pe '/' inputs{k}], 'PortHandles');
            driver = previous.Outport(1);
        else
            previous = get_param([pe '/' stages_names{n-1}], 'PortHandles');
            driver = previous.Outport(k);
        end
        if signal_driver(ports.Inport(k)) ~= driver, return, end
        if n == stages
            sink = get_param([pe '/' outputs{k}], 'PortHandles');
            if signal_driver(sink.Inport(1)) ~= ports.Outport(k), return, end
        end
    end
end
parent_ports = get_param(pe, 'PortHandles');
match = numel(parent_ports.Inport) == 3 && numel(parent_ports.Outport) == 2 && ...
    signal_driver(parent_ports.Inport(1)) == block_output(path, 'Constant') && ...
    signal_driver(parent_ports.Inport(2)) == block_output(path, 'Constant1') && ...
    signal_driver(parent_ports.Inport(3)) == block_output(path, 'Quadrant Map');
end

function match = stock_sincos(path)
% sincos is generated from MATLAB by the downconverter library initializer.
% Both LUT outputs use the full-range, positive sine/cosine ROMs.
match = false;
if ~same_children(path, {'theta', 'sine', 'cos', 'rom0', 'rom1'}), return, end
% sincos creates standard built-in ports, as does the shipped LUT.
lut = 'casper_library_delays/finedelay_fstop_prog';
theta = getSimulinkBlockHandle([path '/theta']);
if theta == -1 || ~strcmp(get_param(theta, 'BlockType'), 'Inport') || ...
        ~isscalar(get_param(theta, 'PortHandles').Outport) || ...
        ~port_settings_match(theta, [lut '/sync'], {}) || ~strcmp(get_param(theta, 'Commented'), 'off')
    return
end
driver = block_output(path, 'theta');
functions = {'sin', 'cos'};
outputs = {'sine', 'cos'};
% Accept a complete saved or widened ROM pair. A hybrid can be a user edit.
saved_pair = true;
widened_pair = true;
for k = 1:2
    name = sprintf('rom%d', k-1);
    rom = [path '/' name];
    if ~xilinx_primitive_matches(rom, 'ROM'), return, end
    sources = child_links(rom);
    sources = sources(endsWith(sources, '/ROM'));
    vendor = rom_template(sources);
    if isempty(vendor), return, end
    fields = primitive_parameters(vendor);
    saved = {'depth', '2^depth_bits', ...
        'initVector', [functions{k} '(2*pi*(0:(2^depth_bits-1))/(2^depth_bits))'], ...
        'latency', 'bram_latency', 'n_bits', 'bit_width', 'bin_pt', 'bit_width-1'};
    widened = {'depth', '2^double(depth_bits)', ...
        'initVector', [functions{k} '(2*pi*(0:2^double(depth_bits)-1)/2^double(depth_bits))'], ...
        'latency', 'double(bram_latency)', 'n_bits', 'double(bit_width)', 'bin_pt', 'double(bit_width)-1'};
    saved_pair = saved_pair && dialog_matches(rom, vendor, fields, saved);
    widened_pair = widened_pair && dialog_matches(rom, vendor, fields, widened);
    if ~saved_pair && ~widened_pair, return, end
    from = get_param(rom, 'PortHandles');
    to = [path '/' outputs{k}];
    if ~strcmp(get_param(to, 'BlockType'), 'Outport'), return, end
    port = get_param(to, 'PortHandles');
    if ~strcmp(get_param(rom, 'Commented'), 'off') || ~strcmp(get_param(to, 'Commented'), 'off') || ...
            ~port_settings_match(to, [lut '/sync_out'], {'Port', k}) || ~isscalar(port.Inport) || ...
            numel(from.Inport) ~= 1 || numel(from.Outport) ~= 1 || ...
            signal_driver(from.Inport(1)) ~= driver || ...
            signal_driver(port.Inport(1)) ~= from.Outport(1)
        return
    end
end
match = true;
end

function vendor = rom_template(sources)
vendor = '';
candidates = unique([sources(:); {'hdlMemory/ROM'; 'xbsMemory_r4/ROM'; 'xbsIndex_r4/ROM'}], 'stable');
for candidate = candidates.'
    path = candidate{1};
    lib = strtok(path, '/');
    try
        if ~bdIsLoaded(lib), load_system(lib); end
    catch
        continue
    end
    if getSimulinkBlockHandle(path) ~= -1
        vendor = path;
        return
    end
end
end

function handle = vendor_template(child, primitive)
% The index may only forward the primitive to an implementation library.
links = child_links(child);
pattern = ['^(?:xbs(?!Replacements)\w*|hdl\w*)/' regexptranslate('escape', primitive) '$'];
links = links(~cellfun('isempty', regexpi(links, pattern, 'once')));
libraries = {'xbsIndex_r4'; 'hdlBasic'; 'hdlMath'; 'hdlDataTypes'; 'hdlTypes'; ...
    'hdlMemory'; 'hdlIndex'; 'xbsBasic_r4'; 'xbsMath_r4'; 'xbsTypes_r4'; 'xbsMemory_r4'};
candidates = unique([links(:); strcat(libraries, ['/' primitive])], 'stable');
handle = -1;
for candidate = candidates.'
    path = candidate{1};
    lib = strtok(path, '/');
    try
        if ~bdIsLoaded(lib), load_system(lib); end
    catch
        continue
    end
    handle = getSimulinkBlockHandle(path);
    if handle ~= -1, return, end
end
end

function output = block_output(path, name)
output = -1;
handle = getSimulinkBlockHandle([path '/' name]);
if handle == -1, return, end
ports = get_param(handle, 'PortHandles');
if ~isempty(ports.Outport), output = ports.Outport(1); end
end

function names = primitive_parameters(block)
% Compare the installed primitive's dialog, including disabled controls
% such as rst, en and load_pin. Exclude vendor UI state.
mask = get_param(block, 'MaskNames');
names = unique([dialog_names(block); mask(:)]);
names = names(~startsWith(names, {'sg_', 'sggui_', 'info', 'xl_', 'RTWMemSec'}) & ...
    ~ismember(names, {'block_type', 'block_version', 'MultithreadedSim', 'has_advanced_control', ...
    'dsp48_infoedit', 'XmcBlockStatus'}));
end

function names = dialog_names(block)
params = get_param(block, 'DialogParameters');
names = {};
if isstruct(params), names = fieldnames(params); end
end

function match = port_settings_match(child, stock, overrides)
fields = {'Port', 'PortDimensions', 'OutDataTypeStr', 'OutMin', 'OutMax', 'SampleTime', 'SignalType', 'BusOutputAsStruct'};
match = dialog_matches(child, stock, intersect(fields, dialog_names(stock)), overrides) && ...
    same_callbacks(child, stock);
end

function match = dialog_matches(child, stock, fields, overrides)
match = false;
fields = unique([fields(:); reshape(overrides(1:2:end), [], 1)]);
for k = 1:numel(fields)
    name = fields{k};
    try
        actual = get_param(child, name);
        index = find(strcmp(overrides(1:2:end), name), 1);
        if isempty(index)
            expected = get_param(stock, name);
        else
            expected = overrides{2*index};
        end
        if ~value_matches(actual, expected, child, name)
            return
        end
    catch ex
        if ~strcmp(ex.identifier, 'Simulink:Commands:ParamUnknown'), rethrow(ex); end
        return
    end
end
match = true;
end

function match = value_matches(actual, expected, child, name)
if isstring(actual) && isscalar(actual), actual = char(actual); end
if isstring(expected) && isscalar(expected), expected = char(expected); end
if ischar(actual), actual = strtrim(regexprep(actual, '\s+', ' ')); end
if ischar(expected), expected = strtrim(regexprep(expected, '\s+', ' ')); end
match = isequal(actual, expected);
if match, return, end
if ismember(name, {'cnt_type', 'operation', 'mode', 'implementation', 'gui_display_data_type', ...
        'quantization', 'overflow', 'precision', 'arith_type', 'op_type', 'logical_function', 'explicit_period', ...
        'distributed_mem', 'optimize', 'write_mode', 'shift_dir', 'opt'})
    if ischar(actual) && ischar(expected)
        if strcmp(name, 'arith_type')
            actual = regexprep(actual, ' \(2''s comp\)$', '');
            expected = regexprep(expected, ' \(2''s comp\)$', '');
        elseif strcmp(name, 'explicit_period')
            if strcmpi(actual, 'Explicit'), actual = 'on'; end
            if strcmpi(expected, 'Explicit'), expected = 'on'; end
        elseif strcmp(name, 'gui_display_data_type') && ...
                strcmpi(get_param(child, 'arith_type'), 'Boolean')
            if strcmpi(actual, 'Fixed-point'), actual = 'Boolean'; end
            if strcmpi(expected, 'Fixed-point'), expected = 'Boolean'; end
        end
        match = strcmpi(actual, expected);
        if match, return, end
    end
end
if ischar(expected) && ismember(expected, {'on', 'off'})
    enabled = strcmp(expected, 'on');
    if ischar(actual)
        checks = {'off', 'false', '0'; 'on', 'true', '1'};
        match = any(strcmpi(actual, checks(1+enabled, :)));
    elseif islogical(actual) || isnumeric(actual)
        match = isequal(double(actual), double(enabled));
    end
    return
end
if ischar(actual) && ischar(expected) && ismember(name, {'n_bits', 'bin_pt'})
    % This cast is emitted by the fringe initializers for the final Converts.
    cast = '^double\s*\(\s*fft_bits\s*\)(\s*-\s*1)?$';
    a = regexprep(actual, cast, 'fft_bits$1');
    b = regexprep(expected, cast, 'fft_bits$1');
    if ismember(regexprep(a, '\s+', ''), {'fft_bits', 'fft_bits-1'}) && ...
            strcmp(regexprep(a, '\s+', ''), regexprep(b, '\s+', ''))
        match = true;
        return
    end
end
[a, a_ones] = constant_binding(actual, child);
[b, b_ones] = constant_binding(expected, child);
if ~isnan(a_ones) && ~isnan(b_ones)
    match = a_ones == b_ones;
elseif ~isnan(a_ones)
    match = isrow(b) && numel(b) == a_ones && all(b == 1);
elseif ~isnan(b_ones)
    match = isrow(a) && numel(a) == b_ones && all(a == 1);
else
    match = all(isfinite(a(:))) && all(isfinite(b(:))) && isequal(a, b);
end
end

function [number, ones_count] = constant_binding(value, block)
number = NaN;
ones_count = NaN;
if ischar(value)
    % Compare an all-ones expression by length without allocating a vector.
    tokens = regexp(value, '^ones\s*\(\s*1\s*,\s*([1-9][0-9]*)\s*\)$', 'tokens', 'once');
    if ~isempty(tokens)
        count = str2double(tokens{1});
        if count <= flintmax, ones_count = count; end
        return
    end
    scalar = '(?:\d+(?:\.\d*)?|\.\d+)(?:[eE][+-]?\d+)?';
    operators = regexprep(value, scalar, '0');
    if isempty(regexp(operators, '^[0\s+*/^().-]+$', 'once')) && ...
            isempty(regexp(operators, '^\[[0\s+.,;-]+\]$', 'once'))
        return
    end
end
number = numeric_binding(value, block);
end

function result = numeric_binding(value, block)
result = NaN;
if isstring(value) && isscalar(value), value = char(value); end
if ischar(value)
    literal = str2double(value);
    if ~isnan(literal), result = literal; return, end
    if ~isempty(regexp(value, '^\[\s*[+-]?\d+(?:\s+[+-]?\d+)*\s*\]$', 'once'))
        result = sscanf(value(2:end-1), '%f').';
        return
    end
    try
        value = slResolve(value, block, 'expression');
    catch
        return
    end
end
if (isnumeric(value) || islogical(value)) && isreal(value) && ~isempty(value)
    result = double(value);
end
end

function match = same_children(path, expected)
children = get_param(path, 'Blocks');
match = isequal(sort(children(:)), sort(expected(:)));
end

function driver = signal_driver(port)
line = get_param(port, 'Line');
driver = -1;
while line ~= -1 && driver == -1
    driver = get_param(line, 'SrcPortHandle');
    line = get_param(line, 'LineParent');
end
end

function links = child_links(child)
links = {get_param(child, 'ReferenceBlock'), get_param(child, 'AncestorBlock')};
if strcmp(get_param(child, 'BlockType'), 'Reference') || ...
        isfield(get_param(child, 'ObjectParameters'), 'SourceBlock')
    try
        links{end+1} = get_param(child, 'SourceBlock');
    catch ex
        if ~strcmp(ex.identifier, 'Simulink:Commands:ParamUnknown'), rethrow(ex); end
    end
end
links = strtrim(regexprep(links, '\s+', ' '));
links = links(~cellfun(@isempty, links));
end
