function test_complex_arithmetic_redraw
% Run in a CASPER Vitis Model Composer session with transient models.
check_overflow_matcher();
model = new_system;
cleanup = onCleanup(@() close_system(model, 0));
root = get_param(model, 'Name');
check_addsub(instance(root, 'casper_library_misc', 'caddsub_dsp48e'));
check_dsp_cmult(instance(root, 'casper_library_multipliers', 'cmult_dsp48e'));
check_cmult(instance(root, 'casper_library_multipliers', 'cmult'));
check_conj(instance(root, 'casper_library_misc', 'complex_conj'));
check_power(root);
end

function check_power(root)
for text_latency = {'2', "2"}
    value = text_latency{1};
    expect_failure(@() power_behav(64, value, 3), 'add_latency');
    expect_failure(@() spect_power(64, value, 3, 'behavioral', 1), 'add_latency');
end
widths = {int8(64), double(64)};
for k = 1:numel(widths)
    blk = [root, '/power', num2str(k)];
    add_block('built-in/Subsystem', blk);
    xBlock(struct('source', @power_behav, 'toplevel', blk), {widths{k}, int8(2), uint8(3)});
    check_power_latencies(blk);
    adder = [blk, '/power_adder'];
    width = str2double(get_param(adder, 'n_bits'));
    bp = str2double(get_param(adder, 'bin_pt'));
    assert(strcmp(get_param(adder, 'arith_type'), 'Unsigned') && width == 128 && bp == 126);
    assert(mod(2 * (-2^63)^2, 2^width) == 2^127);
end
sblk = [root, '/spect_power'];
add_block('built-in/Subsystem', sblk);
xBlock(struct('source', @spect_power, 'toplevel', sblk), ...
    {int8(64), int8(2), uint8(3), 'behavioral', 1});
assert(strcmp(get_param([sblk, '/sync_delay'], 'latency'), '5'));
check_power_latencies([sblk, '/power1']);
end

function check_power_latencies(blk)
assert(strcmp(get_param([blk, '/real_square'], 'latency'), '3'));
assert(strcmp(get_param([blk, '/imag_square'], 'latency'), '3'));
assert(strcmp(get_param([blk, '/power_adder'], 'latency'), '2'));
end

function blk = instance(root, library, name)
load_system(library);
blk = [root, '/', name];
add_block([library, '/', name], blk);
% Drive the initializer directly with evaluated edits, including cells and [].
set_param(blk, 'LinkStatus', 'inactive');
set_param(blk, 'MaskInitialization', '', 'UserData', []);
end

function check_addsub(blk)
inputs = {'n_bits_a', 23, 'bin_pt_a', 22, 'n_bits_b', 23, 'bin_pt_b', 22};
full = [inputs, {'full_precision', 'on'}];
custom = [inputs, {'full_precision', 'off', 'n_bits_c', 24, 'bin_pt_c'}];
caddsub_dsp48e_init(blk, full{:});
state = get_param(blk, 'UserData');
assert(~isempty(state.state));
expect_failure(@() caddsub_dsp48e_init(blk, custom{:}, {22}), 'bin_pt_c');
assert(isequal(get_param(blk, 'UserData'), state));
children = {'realign_a_re', 'realign_a_im', 'realign_b_re', 'realign_b_im', ...
    'reinterp_c_re', 'reinterp_c_im', 'cast_c_re', 'cast_c_im'};
for bp = [-1, 9]
    expect_failure(@() caddsub_dsp48e_init(blk, inputs{:}, 'full_precision', 'off', ...
        'n_bits_c', uint8(8), 'bin_pt_c', int16(bp)), 'bin_pt_c');
    assert(isequal(get_param(blk, 'UserData'), state));
    for k = 1:numel(children)
        assert(strcmp(get_param([blk, '/', children{k}], 'bin_pt'), '22'));
    end
end
for bp = [0, 8]
    caddsub_dsp48e_init(blk, inputs{:}, 'full_precision', 'off', ...
        'n_bits_c', uint8(8), 'bin_pt_c', int16(bp));
    assert(strcmp(get_param([blk, '/cast_c_re'], 'bin_pt'), num2str(bp)));
end
caddsub_dsp48e_init(blk, full{:});
check_raw_one(blk);

% Fail the last cast after the realigners and reinterprets have changed.
set_param([blk, '/cast_c_im'], 'Name', 'missing_cast');
expect_failure(@() caddsub_dsp48e_init(blk, custom{:}, 22), '');
ud = get_param(blk, 'UserData');
assert(isempty(ud.state) && str2double(get_param([blk, '/realign_a_re'], 'bin_pt')) == 21);
set_param([blk, '/missing_cast'], 'Name', 'cast_c_im');
caddsub_dsp48e_init(blk, full{:});
check_raw_one(blk);
end

function check_raw_one(blk)
lane_bp = str2double(get_param([blk, '/realign_a_re'], 'bin_pt'));
sum_bp = str2double(get_param([blk, '/reinterp_c_re'], 'bin_pt'));
out_bp = str2double(get_param([blk, '/cast_c_re'], 'bin_pt'));
% A.real raw 1 at BP22, B zero, truncating alignment and output cast.
assert(floor(floor(2^(lane_bp - 22)) * 2^(out_bp - sum_bp)) == 1);
end

function check_dsp_cmult(blk)
args = {'full_precision', 'on', 'n_bits_a', 12, 'bin_pt_a', 9};
for cached = [false, true]
    if cached
        cmult_dsp48e_init(blk, args{:}, 'cast_latency', 1);
    else
        cmult_dsp48e_init(blk, 'full_precision', 'on', 'n_bits_a', 8, ...
            'bin_pt_a', 7, 'cast_latency', 1);
        set_param(blk, 'UserData', []);
    end
    data = get_param(blk, 'UserData');
    old_bp = get_param([blk, '/realign_a_re'], 'bin_pt');
    expect_failure(@() cmult_dsp48e_init(blk, args{:}, 'cast_latency', {1}), 'cast_latency');
    assert(isequal(get_param(blk, 'UserData'), data));
    assert(strcmp(get_param([blk, '/realign_a_re'], 'bin_pt'), old_bp));
    assert(strcmp(get_param([blk, '/cast_c_re'], 'latency'), '1'));
    assert(strcmp(get_param([blk, '/cast_c_im'], 'latency'), '1'));
end
cmult_dsp48e_init(blk, args{:}, 'cast_latency', int8(125));
assert(strcmp(get_param([blk, '/cast_c_re'], 'latency'), '125'));
assert(strcmp(get_param([blk, '/cast_c_im'], 'latency'), '125'));
annotation = get_param(blk, 'AttributesFormatString');
assert(~isempty(regexp(annotation, 'Latency=129$', 'once')));
end

function check_cmult(blk)
args = {'n_bits_a', uint8(8), 'n_bits_b', int16(8), 'bin_pt_b', int16(0), ...
    'n_bits_ab', 8, 'bin_pt_ab', 0, 'async', 'on', 'pipelined_enable', 'on', ...
    'overflow', 'Flag as error', 'in_latency', 0, 'mult_latency', 0, 'add_latency', 0};
cmult_init(blk, args{:}, 'bin_pt_a', uint8(0));
assert(str2double(get_param([blk, '/invalid_sum'], 'n_bits')) == 17);
assert(str2double(get_param([blk, '/invalid_sum'], 'bin_pt')) == 0);
assert(str2double(get_param([blk, '/invalid_sum'], 'const')) == 0);
assert(strcmp(get_param([blk, '/invalid_sum'], 'arith_type'), 'Signed (2''s comp)'));
components = {'re', 'im'};
for k = 1:2
    mux = ['valid_mux', num2str(k)];
    cast = ['convert_', components{k}];
    check_wire(blk, 'en_bool', mux, 1);
    check_wire(blk, 'invalid_sum', mux, 2);
    check_wire(blk, ['addsub_', components{k}], mux, 3);
    check_wire(blk, mux, cast, 1);
    assert(strcmp(get_param([blk, '/', cast], 'overflow'), 'Flag as error'));
end
check_overflow_clocks(blk);

for cached = [false, true]
    set_param(blk, 'UserData', []);
    if cached, cmult_init(blk, args{:}, 'bin_pt_a', 8); end
    expect_failure(@() cmult_init(blk, args{:}, 'bin_pt_a', 8+eps(8)), 'bin_pt_a');
    expect_failure(@() cmult_init(blk, args{:}, 'bin_pt_a', {8}), 'bin_pt_a');
    bad_latency = args;
    bad_latency{find(strcmp(args, 'add_latency')) + 1} = {0};
    expect_failure(@() cmult_init(blk, bad_latency{:}, 'bin_pt_a', 8), 'add_latency');
end

% same_state also checks that an empty evaluated value matches its mask text.
set_param(blk, 'n_bits_a', '0', 'n_bits_b', '[]');
cmult_init(blk, 'n_bits_a', 0, 'n_bits_b', []);
assert(isempty(get_param(blk, 'Blocks')));
ud = get_param(blk, 'UserData');
assert(~isempty(ud.state));
set_param(blk, 'n_bits_a', '8', 'n_bits_b', '8');
cmult_init(blk, args{:}, 'bin_pt_a', uint8(0));
check_wire(blk, 'ri_to_c', 'ab', 1);

set_param(blk, 'n_bits_b', '1 > 2');
width = slResolve(get_param(blk, 'n_bits_b'), blk);
assert(islogical(width) && ~width);
cmult_init(blk, 'n_bits_b', width);
assert(isempty(get_param(blk, 'Blocks')));
set_param(blk, 'n_bits_b', '8');
cmult_init(blk, args{:}, 'bin_pt_a', uint8(0));
check_wire(blk, 'ri_to_c', 'ab', 1);
check_floating_cmult(blk);
end

function check_overflow_clocks(source)
tmp_dir = make_temp_dir();
tmp_cleanup = onCleanup(@() remove_temp_dir(tmp_dir));
% The inner scope closes the model before the outer scope removes its files.
check_overflow_model(source, tmp_dir);
end

function check_overflow_model(source, tmp_dir)
% Simulate just the protected multiplier. Both component products exceed 127.
[~, root] = fileparts(tmp_dir);
h = new_system(root);
model_cleanup = onCleanup(@() close_model_handle(h));
load_system('xbsIndex_r4');
load_system('vmcUtilities');
add_block(source, [root, '/cmult']);
hub = [root, '/Hub'];
add_block('vmcUtilities/Vitis Model Composer Hub', hub);
% Packed signed components: (127 + 0i) * (127 + 127i).
packed = {'7F00', '7F7F'};
for k = 1:2
    port = ['operand', num2str(k)];
    add_block('xbsIndex_r4/Constant', [root, '/', port], 'arith_type', 'Unsigned', ...
        'const', num2str(hex2dec(packed{k})), 'n_bits', '16', 'bin_pt', '0', ...
        'explicit_period', 'on', 'period', '1');
    add_line(root, [port, '/1'], ['cmult/', num2str(k)]);
end
add_block('simulink/Sources/Step', [root, '/valid'], 'Time', '4', ...
    'Before', '0', 'After', '1', 'SampleTime', '1');
add_block('xbsIndex_r4/Gateway In', [root, '/valid_in'], ...
    'gui_display_data_type', 'Fixed-point', ...
    'arith_type', 'Unsigned', 'n_bits', '1', 'bin_pt', '0', 'period', '1');
add_line(root, 'valid/1', 'valid_in/1');
add_line(root, 'valid_in/1', 'cmult/3');
add_block('xbsIndex_r4/Gateway Out', [root, '/data_out']);
add_block('simulink/Sinks/To Workspace', [root, '/samples'], ...
    'VariableName', 'product', 'SaveFormat', 'Array');
add_line(root, 'cmult/1', 'data_out/1');
add_line(root, 'data_out/1', 'samples/1');
add_block('xbsIndex_r4/Gateway Out', [root, '/valid_out']);
add_block('built-in/Terminator', [root, '/term']);
add_line(root, 'cmult/2', 'valid_out/1');
add_line(root, 'valid_out/1', 'term/1');
set_param(root, 'Solver', 'FixedStepDiscrete', 'FixedStep', '1');
save_system(root, fullfile(tmp_dir, [root '.slx']));
vmchub_set_param(hub, root, 'SelectHardware', 'xczu48dr-ffvg1517-2-e');

out = sim(root, 'StopTime', '3', 'ReturnWorkspaceOutputs', 'on');
product = out.get('product');
assert(~isempty(product) && all(product(:) == 0));
local_log = fullfile(tmp_dir, 'model_composer_hdl.log');
if isfile(local_log)
    delete(local_log);
    assert(~isfile(local_log), 'Could not remove previous log: %s', local_log);
end
try
    sim(root, 'StopTime', '6', 'ReturnWorkspaceOutputs', 'on');
catch ex
    report = getReport(ex, 'extended', 'hyperlinks', 'off');
    if isfile(local_log)
        raw_log = fileread(local_log);
        assert(exception_references_log(ex, local_log) && ...
            has_vmc_convert_overflow(raw_log, root), '%s\n====\n%s', report, raw_log);
    else
        assert(has_sysgen_convert_overflow(ex.message, root), '%s', report);
    end
    return
end
error('Expected the valid sample to overflow a CMULT output Convert.');
end

function close_model_handle(h)
if ishandle(h)
    close_system(h, 0);
end
end

function remove_temp_dir(tmp_dir)
if isfolder(tmp_dir)
    rmdir(tmp_dir, 's');
end
end

function tmp_dir = make_temp_dir()
for attempt = 1:16
    tmp_dir = tempname;
    [created, message, msgid] = mkdir(tmp_dir);
    if created && ~strcmp(msgid, 'MATLAB:MKDIR:DirectoryExists')
        return
    end
    assert(strcmp(msgid, 'MATLAB:MKDIR:DirectoryExists'), '%s', message);
end
error('Could not create an exclusive temporary directory.');
end

function matched = exception_references_log(ex, local_log)
try
    log_file = java.io.File(local_log);
    canonical_log = char(log_file.getCanonicalPath());
catch
    matched = false;
    return
end
matched = exception_tree_references_log(ex, canonical_log);
end

function matched = exception_tree_references_log(ex, canonical_log)
self_matches = message_is_vmc_log_wrapper(ex.message, canonical_log);
if isempty(ex.cause)
    matched = self_matches;
    return
end
for k = 1:numel(ex.cause)
    if ~exception_tree_references_log(ex.cause{k}, canonical_log)
        matched = false;
        return
    end
end
message = strtrim(ex.message);
matched = self_matches || isempty(message) || ...
    ~isempty(regexp(message, '^Error due to multiple causes\.?$', 'once'));
end

function matched = message_is_vmc_log_wrapper(msg, canonical_log)
msg = strtrim(regexprep(msg, '\r\n?', newline));
prefix = '(?:Error reported by S-function ''sysgen'' in\s+(?:''[^''\r\n]+''|"[^"\r\n]+")\s*:\s*)?';
base = ['^' prefix 'A summary of Vitis Model Composer errors has been written to\s+'];
tok = regexp(msg, [base '''([^''\r\n]+)''\.?$'], 'tokens', 'once');
if isempty(tok)
    tok = regexp(msg, [base '"([^"\r\n]+)"\.?$'], 'tokens', 'once');
end
matched = false;
if isempty(tok)
    return
end
try
    file = java.io.File(tok{1});
    candidate_canonical = char(file.getCanonicalPath());
catch
    return
end
matched = strcmp(candidate_canonical, canonical_log);
end

function matched = has_vmc_convert_overflow(raw_log, root)
raw_log = regexprep(raw_log, '\r\n?', newline);
sections = regexp(raw_log, '(?m)^-{20,}[ \t]*$', 'split');
matched = false;
if numel(sections) < 3 || ~isempty(strtrim(sections{1})) || ~isempty(strtrim(sections{end}))
    return
end
convert_paths = {[root '/cmult/convert_re'], [root '/cmult/convert_im']};
version_banner = '^Vitis Model Composer \d+ \d{4}\.\d+ [A-Za-z]{3} [A-Za-z]{3}\s+\d+ \d\d:\d\d:\d\d [A-Za-z]+ \d{4}$';
install_lines = { ...
    '^Model Composer:[ \t]+(?:/[^:\r\n]+|[A-Za-z]:\\[^:\r\n]+)$', ...
    '^Vivado:[ \t]+(?:/[^:\r\n]+|[A-Za-z]:\\[^:\r\n]+)$', ...
    '^Vitis:[ \t]+(?:/[^:\r\n]+|[A-Za-z]:\\[^:\r\n]+)$'};
found = false;
seen_version = false;
seen_install = false;
for k = 2:numel(sections)-1
    lines = strtrim(regexp(sections{k}, '\n', 'split'));
    lines(cellfun('isempty', lines)) = [];
    if isempty(lines)
        continue
    end
    if ~seen_version && ~seen_install && ~found && numel(lines) == 1 && ...
            ~isempty(regexp(lines{1}, version_banner, 'once'))
        seen_version = true;
        continue
    end
    if ~seen_install && ~found && numel(lines) == 3 && ...
            all(cellfun(@(line, pat) ~isempty(regexp(line, pat, 'once')), lines, install_lines))
        seen_install = true;
        continue
    end
    if strcmp(lines{1}, 'Summary of Errors:')
        if numel(lines) < 3 || mod(numel(lines) - 1, 2) ~= 0
            return
        end
        messages = regexp(lines(2:2:end), '^Error[ \t]+\d+[ \t]*:[ \t]*(.+)$', 'tokens', 'once');
        blocks = regexp(lines(3:2:end), '^Block:[ \t]*(.+)$', 'tokens', 'once');
        if ~all(cellfun(@(msg, blk) ~isempty(msg) && ~isempty(blk) && ...
                is_overflow_sentence(msg{1}) && is_quoted_convert_path(blk{1}, convert_paths), messages, blocks))
            return
        end
    else
        idx = 1 + ~isempty(regexp(lines{1}, '^Error[ \t]+\d+[ \t]*:$', 'once'));
        [blk, idx] = read_detail_field(lines, idx, 'Reported by:');
        [msg, idx] = read_detail_field(lines, idx, 'Details:');
        if ~(idx == numel(lines) + 1 && is_quoted_convert_path(blk, convert_paths) && ...
                is_overflow_sentence(msg))
            return
        end
    end
    found = true;
end
matched = found;
end

function [value, idx] = read_detail_field(lines, idx, header)
value = '';
if idx <= numel(lines)
    if strcmp(lines{idx}, header) && idx < numel(lines)
        value = lines{idx + 1};
        idx = idx + 2;
    else
        tok = regexp(lines{idx}, ['^' header '[ \t]+(.+)$'], 'tokens', 'once');
        if ~isempty(tok)
            value = tok{1};
            idx = idx + 1;
        end
    end
end
end

function matched = is_quoted_convert_path(value, convert_paths)
value = strtrim(value);
matched = numel(value) >= 2 && (value(1) == '''' || value(1) == '"') && ...
    value(end) == value(1) && any(strcmp(value(2:end-1), convert_paths));
end

function matched = is_overflow_sentence(line)
xfix = '^Overflow[ \t]+detected[ \t]+in[ \t]+the[ \t]+xfix[ \t]+call[ \t]+at[ \t]+line[ \t]+\d+:\d+\.?$';
runtime = '^(?:(?:Arithmetic|Fixed-point)[ \t]+)?Overflow[ \t]+(?:detected|occurred)(?:[ \t]+during[ \t]+simulation)?\.?$';
matched = ~isempty(regexpi(strtrim(line), [xfix '|' runtime], 'once'));
end

function matched = has_sysgen_convert_overflow(msg, root)
msg = strtrim(regexprep(msg, '\r\n?', newline));
convert_paths = {[root '/cmult/convert_re'], [root '/cmult/convert_im']};
pattern = '^Error reported by S-function ''sysgen'' in[ \t]*\n?[ \t]*([''"])([^''"\n]+)\1[ \t]*:[ \t]*\n?[ \t]*([^\n]+)$';
tok = regexp(msg, pattern, 'tokens', 'once');
matched = ~isempty(tok) && any(strcmp(tok{2}, convert_paths)) && ...
    (is_overflow_sentence(tok{3}) || ...
    ~isempty(regexpi(strtrim(tok{3}), '^(?:Arithmetic|Fixed-point)[ \t]+overflow\.?$', 'once')));
end

function check_overflow_matcher()
root = 'tp731f4016_75d1_4de8_9856_3f47d989da78';
re = [root '/cmult/convert_re'];
im = [root '/cmult/convert_im'];
other = [root '_old/cmult/convert_re'];
mux = [root '/cmult/valid_mux1'];
diagnostic = 'Overflow detected in the xfix call at line 10:21.';
summary = sprintf('Summary of Errors:\nError 0001: %s\n\n     Block: ''%s''\n', diagnostic, im);
details = sprintf('Error 0001:\n\nReported by:\n  ''%s''\n\nDetails:\n%s\n', im, diagnostic);
rule = [repmat('-', 1, 80) newline];
banner = ['Vitis Model Composer 6134165 2025.1 Thu May 15 15:44:55 MDT 2025 ' newline];
vivado_line = 'Vivado: /tools/casper/m2025a/Xilinx/2025.1/Vivado';
install = sprintf(['Model Composer: /tools/casper/m2025a/Xilinx/2025.1/Model_Composer\n' ...
    '%s\n' ...
    'Vitis: /tools/casper/m2025a/Xilinx/2025.1/Vitis\n'], vivado_line);
truncated_log = [rule banner rule install rule rule summary rule newline details];
log = [truncated_log newline rule];
frame = @(section) [rule section newline rule];
legacy = 'Error reported by S-function ''sysgen'' in %s:';
quoted_re = ['''' re ''''];
legacy_re = sprintf(legacy, quoted_re);
quoted_mux = ['''' mux ''''];
summary_format = 'Summary of Errors:\nError 0001: Overflow detected.\nBlock: %s';
details_format = 'Reported by: %s\nDetails: Overflow detected.';
inline = sprintf(details_format, quoted_re);
other_pair = sprintf('\nError 0002: Device setup failed.\nBlock: %s', quoted_mux);
summary_re = strrep(summary, im, re);
details_re = strrep(details, im, re);
both_summary = [summary_re sprintf('Error 0002: %s\nBlock: ''%s''\n', diagnostic, im)];
details_im = strrep(details, '0001', '0002');
both_log = [rule banner rule install rule rule both_summary rule details_re rule details_im rule];
vmc_positive = {frame(summary), frame(details), log, frame(summary_re), ...
    frame(details_re), strrep(log, im, re), frame(inline), ...
    strrep(frame(strrep(inline, '''', '"')), newline, sprintf('\r\n')), both_log};
sysgen_positive = {sprintf([legacy ' Arithmetic overflow'], ['''' im '''']), ...
    sprintf('Error reported by S-function ''sysgen'' in\n''%s'': Overflow occurred', re), ...
    sprintf('%s\nOverflow occurred during simulation.', legacy_re), ...
    sprintf([legacy ' Fixed-point overflow'], ['"' re '"'])};
for fixture = vmc_positive
    assert(has_vmc_convert_overflow(fixture{1}, root), '%s', fixture{1});
    assert(~has_sysgen_convert_overflow(fixture{1}, root), '%s', fixture{1});
end
for fixture = sysgen_positive
    assert(has_sysgen_convert_overflow(fixture{1}, root), '%s', fixture{1});
    assert(~has_vmc_convert_overflow(fixture{1}, root), '%s', fixture{1});
end

invalid_sections = { ...
    [sprintf(summary_format, quoted_re) other_pair], ...
    sprintf('Summary of Errors:%s\nError 0001: Overflow detected.\nBlock: %s', other_pair, quoted_re), ...
    sprintf('Reported by: %s\nDetails:\nArithmetic overflow detected\n  checking is disabled.', quoted_re), ...
    sprintf('Summary of Errors:\n%s Overflow occurred\nBlock: %s', legacy_re, quoted_re), ...
    sprintf('Summary of Errors:\nError 0001: Overflow detected.\nError: Device setup failed.\nBlock: %s', quoted_re), ...
    sprintf('Error 0001:\nReported by: %s\nBlock: %s\nDetails: Overflow detected.', quoted_re, quoted_mux), ...
    sprintf('Reported by: %s\n  %s\nDetails: Overflow occurred.', quoted_re, quoted_mux), ...
    sprintf('Reported by:\n  %s\n  %s\nDetails: Overflow occurred.', quoted_re, quoted_mux), ...
    sprintf('Reported by: %s\nDetails: Overflow detected: false', quoted_re), ...
    sprintf('Summary of Errors:\nError 0001: Output overflow was not detected.\nBlock: %s', quoted_re), ...
    sprintf('Summary of Errors:\nError 0001: No\noverflow detected.\nBlock: %s', quoted_re), ...
    sprintf('Reported by: %s\nDetails:\nNo\noverflow detected.', quoted_re), ...
    sprintf('Details: Overflow detected.\nReported by: %s', quoted_re), ...
    [sprintf(summary_format, quoted_re) sprintf('\nError: Device setup failed.\nBlock: %s', quoted_mux)], ...
    [sprintf(summary_format, quoted_mux) strrep(other_pair, quoted_mux, quoted_re)], ...
    sprintf('Summary of Errors:\n%s', inline), ...
    sprintf('%s\nReported by: %s', inline, quoted_mux), ...
    sprintf('----\n%s', inline), sprintf('====\n%s', inline), ...
    sprintf('prelude\n %s%s', rule, inline)};
other_details = sprintf('Error 0002:\nReported by: %s\nDetails: Device setup failed.\n', quoted_mux);
unknown_section = sprintf('Vitis Model Composer 6134165\nUnrecognized diagnostic\n');
bad_install_path = ['Vivado: ERROR: Device setup failed.' newline];
denied_vivado = 'Vivado: /opt/Xilinx/bin/vivado: Permission denied';
vmc_negative = [cellfun(frame, invalid_sections, 'UniformOutput', false), ...
    {[rule summary_re rule other_details rule], [rule details_re rule other_details rule], ...
    [rule unknown_section rule summary_re rule], ...
    [rule bad_install_path rule summary_re rule], [rule summary_re rule bad_install_path rule], ...
    [rule summary_re rule banner rule install rule], ...
    [rule summary_re rule 'Unrecognized diagnostic' newline rule], ...
    [rule banner rule denied_vivado newline rule summary_re rule], ...
    strrep(log, vivado_line, denied_vivado), [rule banner rule banner rule summary_re rule], ...
    [rule vivado_line newline rule summary_re rule], ...
    truncated_log, summary, details, ['prelude' newline log], [log 'trailer'], [rule banner rule install rule]}];
sysgen_negative = { ...
    sprintf('%s Arithmetic overflow\n  checking is disabled.', legacy_re), ...
    [legacy_re ' Arithmetic overflow checking is disabled.'], ...
    sprintf('%s Overflow detected in block %s.', legacy_re, quoted_mux), ...
    sprintf('Error: Invalid value for parameter ''overflow'' in block %s.', quoted_re)};
for fixture = [vmc_negative, sysgen_negative]
    assert(~has_vmc_convert_overflow(fixture{1}, root), '%s', fixture{1});
    assert(~has_sysgen_convert_overflow(fixture{1}, root), '%s', fixture{1});
end
wrong_paths = {[re '.backup'], [re ':suffix'], [re '-debug'], [re '2'], other, mux, [re ' backup']};
quoted_wrong = cellfun(@(p) ['''' p ''''], wrong_paths, 'UniformOutput', false);
for value = [{re, ['''' re '"']}, wrong_paths, quoted_wrong]
    p = value{1};
    assert(~has_vmc_convert_overflow(frame(sprintf(summary_format, p)), root), '%s', p);
    assert(~has_vmc_convert_overflow(frame(sprintf(details_format, p)), root), '%s', p);
    assert(~has_sysgen_convert_overflow(sprintf([legacy ' Overflow occurred'], p), root), '%s', p);
end

log_dir = fullfile(tempdir, 'c', root);
local_log = fullfile(log_dir, 'model_composer_hdl.log');
other_log = fullfile(log_dir, 'other', 'model_composer_hdl.log');
same_log = [log_dir filesep '.' filesep 'model_composer_hdl.log'];
reference = 'A summary of Vitis Model Composer errors has been written to';
wrapper_format = ['Error reported by S-function ''sysgen'' in ''%s'':\n' reference '\n''%s'''];
wrapper = MException('test:vmc', wrapper_format, mux, local_log);
callback = MException('test:callback', 'Callback error during teardown');
wrong = MException('test:vmc', wrapper_format, mux, other_log);
alias = MException('test:vmc', strrep(wrapper_format, '\n', '\r\n'), mux, same_log);
multi = MException('Simulink:Engine:MultiCause', 'Error due to multiple causes.');
assert(exception_references_log(wrapper, local_log));
assert(exception_references_log(alias, local_log));
assert(exception_references_log(addCause(multi, wrapper), local_log));
assert(exception_references_log(addCause(multi, addCause(multi, alias)), local_log));
assert(exception_references_log(addCause(wrapper, alias), local_log));
assert(~exception_references_log(callback, local_log));
assert(~exception_references_log(wrong, local_log));
assert(~exception_references_log(addCause(callback, wrapper), local_log));
assert(~exception_references_log(addCause(wrapper, callback), local_log));
assert(~exception_references_log(addCause(wrapper, wrong), local_log));
assert(~exception_references_log(addCause(addCause(multi, wrong), addCause(multi, alias)), local_log));
assert(~exception_references_log(addCause(callback, wrong), local_log));

single_quoted_log = fullfile(tempdir, 'vmc"test', 'model_composer_hdl.log');
double_quoted_log = fullfile(tempdir, 'vmc''test', 'model_composer_hdl.log');
single_quoted = MException('test:vmc', wrapper_format, mux, single_quoted_log);
double_quoted = MException('test:vmc', [reference ' "%s"'], double_quoted_log);
standalone = MException('test:vmc', [reference ' ''%s'''], local_log);
assert(exception_references_log(single_quoted, single_quoted_log));
assert(exception_references_log(double_quoted, double_quoted_log));
assert(exception_references_log(standalone, local_log));

prepended = MException('test:vmc', 'Device setup failed.\n%s', wrapper.message);
appended = MException('test:vmc', '%s\nDevice setup failed.', wrapper.message);
two_pointers = MException('test:vmc', ['%s\n' reference ' ''%s'''], wrapper.message, other_log);
assert(~exception_references_log(prepended, local_log));
assert(~exception_references_log(appended, local_log));
assert(~exception_references_log(two_pointers, local_log));
end

function check_floating_cmult(blk)
args = {'floating_point', 'on', 'async', 'on', 'pipelined_enable', 'on', ...
    'mult_latency', 2, 'add_latency', 3};
custom = [args, {'float_type', 'custom'}];
cmult_init(blk, custom{:}, 'exp_width', uint8(8), 'frac_width', int16(24));
check_float_drawing(blk);
data = get_param(blk, 'UserData');
expect_failure(@() cmult_init(blk, custom{:}, 'exp_width', {8}, 'frac_width', 24), 'exp_width');
expect_failure(@() cmult_init(blk, custom{:}, 'exp_width', 8, 'frac_width', {24}), 'frac_width');
assert(isequal(get_param(blk, 'UserData'), data));

set_param(blk, 'n_bits_a', '[]', 'n_bits_b', '[]', 'n_bits_ab', '[]');
cmult_init(blk, args{:}, 'float_type', 'single', 'n_bits_a', [], 'n_bits_b', [], ...
    'n_bits_ab', [], 'exp_width', {8}, 'frac_width', -1);
check_float_drawing(blk);
end

function check_float_drawing(blk)
for operand = {'a', 'b'}
    expand = [blk, '/', operand{1}, '_expand'];
    assert(strcmp(get_param(expand, 'outputWidth'), '[32 32 32 32]'));
    assert(strcmp(get_param([blk, '/reintp_', operand{1}, 'exp1'], 'bin_pt'), '24'));
end
assert(strcmp(get_param(blk, 'AttributesFormatString'), ...
    sprintf('32-bit float (8 exponent, 24 fraction)\nLatency=5')));
assert(strcmp(get_param([blk, '/valid_sum'], 'latency'), '3'));
check_wire(blk, 'valid_products', 'valid_sum', 1);
check_wire(blk, 'valid_sum', 'dvalid', 1);
check_wire(blk, 'ri_to_c', 'ab', 1);
end

function check_conj(blk)
args = {'floating_point', 0, 'n_bits', int16(8), 'bin_pt', 7};
ws = get_param(bdroot(blk), 'ModelWorkspace');
ws.assignin('channel_count', 0);
set_param(blk, 'n_inputs', 'channel_count > 0');
for count = [0, 1]
    ws.assignin('channel_count', count);
    lanes = slResolve(get_param(blk, 'n_inputs'), blk);
    assert(islogical(lanes) && lanes == count);
    complex_conj_init(blk, args{:}, 'n_inputs', lanes);
    if count == 0
        assert(isempty(get_param(blk, 'Blocks')));
    else
        assert(strcmp(get_param([blk, '/bus_expand'], 'outputWidth'), '8'));
        check_wire(blk, 'munge_out', 'z*', 1);
    end
end
for cached = [false, true]
    set_param(blk, 'UserData', []);
    if cached, complex_conj_init(blk, args{:}, 'n_inputs', 1); end
    expect_failure(@() complex_conj_init(blk, args{:}, 'n_inputs', 1+eps(1)), 'n_inputs');
    expect_failure(@() complex_conj_init(blk, args{:}, 'n_inputs', {1}), 'n_inputs');
end
complex_conj_init(blk, args{:}, 'n_inputs', uint8(2));
assert(str2double(get_param([blk, '/bus_expand'], 'outputWidth')) == 16);
check_wire(blk, 'munge_out', 'z*', 1);

% Remove a child output so add_line fails partway through the one-lane redraw.
child = [blk, '/munge_in'];
set_param(child, 'LinkStatus', 'inactive');
set_param(child, 'MaskInitialization', '');
delete_block([child, '/dout']);
expect_failure(@() complex_conj_init(blk, args{:}, 'n_inputs', 1), '');
ud = get_param(blk, 'UserData');
assert(isempty(ud.state));
delete_block(child);
complex_conj_init(blk, args{:}, 'n_inputs', uint8(2));
check_wire(blk, 'munge_in', 'bus_expand', 1);
check_wire(blk, 'munge_out', 'z*', 1);
end

function check_wire(blk, source, dest, input)
src = get_param([blk, '/', source], 'PortHandles');
dst = get_param([blk, '/', dest], 'PortHandles');
line = get_param(dst.Inport(input), 'Line');
assert(line ~= -1 && get_param(line, 'SrcPortHandle') == src.Outport(1));
end

function expect_failure(run, field)
try
    run();
catch ex
    assert(isempty(field) || ~isempty(strfind(ex.message, field)), '%s', ex.message);
    return
end
error('Expected the initializer to reject this redraw.');
end
