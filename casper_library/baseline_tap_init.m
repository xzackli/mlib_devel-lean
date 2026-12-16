function baseline_tap_init(blk, varargin)
% Initialize and configure a baseline_tap block in the CASPER X Engine.
%
% baseline_tap_init(blk, varargin)
%
% blk = The baseline_tap block
% varargin = {'varname', 'value', ...} pairs
% 
% Valid varnames for this block are:
% ant_sep = The separation in time of antennae data which are to be
% cross-multiplied.
% use_ded_mult = Use dedicated cores for multiplying (otherwise, use
% slices).
% use_bram_delay = Implement the stage delay (acc_len) in a BRAM delay.
defaults={
    'n_ants'            4 ,...
    'ant_sep'           1 ,...
    'n_bits'            4 ,...
    'acc_len'           32,...
    'add_latency'       1 ,...
    'mult_latency'      2 ,...
    'bram_latency'      2 ,...
    'mult_type'         1 ,...
    'use_bram_delay'    1 ,...
};

check_mask_type(blk, 'baseline_tap');
[redraw_guard, entered] = begin_tap_redraw(blk); %#ok<ASGLU>
if ~entered, return, end
% Saved callbacks pass raw dialog expressions.
mask_names = get_param(blk, 'MaskNames');
scope = get_param(blk, 'Parent');
% The legacy mask has only ant_sep and the two implementation flags.
legacy_mask = ~ismember('acc_len', mask_names);
inherited = {'n_ants', 'n_bits', 'acc_len', 'add_latency', 'mult_latency', 'bram_latency'};
params = defaults;
typed_params = defaults;
arg_names = varargin(1:2:end);
for k = 1:2:numel(params)
    name = params{k};
    arg = find(strcmp(name, arg_names), 1);
    if isempty(arg) && strcmp(name, 'mult_type')
        arg = find(strcmp('use_ded_mult', arg_names), 1);
    end
    value = params{k+1};
    if ~isempty(arg)
        value = varargin{2*arg};
        if ischar(value) || isstring(value)
            % Dialog expressions and direct overrides use the enclosing scope.
            if isempty(scope)
                arg_name = arg_names{arg};
                mask_arg = find(strcmp(arg_name, mask_names), 1);
                mask_values = get_param(blk, 'MaskValues');
                resolved = false;
                if ~isempty(mask_arg) && strcmp(value, mask_values{mask_arg})
                    mask_workspace = get_param(blk, 'MaskWSVariables');
                    mask_var = [];
                    if ~isempty(mask_workspace)
                        mask_var = find(strcmp(arg_name, {mask_workspace.Name}), 1);
                    end
                    if ~isempty(mask_var)
                        value = mask_workspace(mask_var).Value;
                        resolved = true;
                    end
                end
                if ~resolved
                    [value, resolved] = slResolve(char(value), blk, 'expression');
                end
            else
                [value, resolved] = slResolve(char(value), blk, 'expression');
            end
            if ~resolved
                error('casper:tapMaskExpression', 'Cannot resolve %s for %s.', name, blk);
            end
        end
    elseif legacy_mask && ismember(name, inherited)
        [inherited_value, resolved] = slResolve(name, blk, 'expression');
        if resolved, value = inherited_value; end
    end
    validateattributes(value, {'numeric', 'logical'}, {'scalar', 'real', 'finite', 'integer'}, mfilename, name);
    typed_params{k+1} = value;
    params{k+1} = double(value);
end

n_ants = get_var('n_ants', params{:});
ant_sep = get_var('ant_sep', params{:});
n_bits = get_var('n_bits', params{:});
acc_len = get_var('acc_len', params{:});
add_latency = get_var('add_latency', params{:});
mult_latency = get_var('mult_latency', params{:});
bram_latency = get_var('bram_latency', params{:});
mult_type = get_var('mult_type', params{:});
use_bram_delay = get_var('use_bram_delay', params{:});

if add_latency < 0 || mult_latency < 0 || add_latency + mult_latency < 1
    error('casper:cmacLatency', 'CMAC requires nonnegative add_latency and mult_latency with a sum of at least 1.');
end

if n_bits < 1
    error('casper:tapBitWidth', 'Baseline tap requires at least one input bit.');
end
if n_ants < 1
    error('casper:baselineTapAntennaCount', 'Baseline tap requires at least one antenna.');
end
if acc_len < 2
    error('casper:baselineTapAccumulationLength', 'Baseline tap requires acc_len to be at least 2 for its CMAC.');
end
if use_bram_delay && (bram_latency < 1 || acc_len <= bram_latency + 1)
    error('casper:tapBramDelayLength', ...
        'Baseline tap BRAM delay requires bram_latency >= 1 and acc_len > bram_latency + 1.');
end

% Preserve options such as munge, without keeping raw numeric expressions in the key.
extra_args = varargin;
extra_args(repelem(ismember(arg_names, [params(1:2:end), {'use_ded_mult'}]), 2)) = [];
state = [{'block_version', 4}, params, extra_args];
% Class-only changes update mask parameters without rewiring this drawing.
state_args = [state(1:2), typed_params, extra_args];
delay = [blk '/delay'];
delay_source = [blk '/a_del'];
delay_destination = [blk '/Delay3'];
cmac = [blk, '/dual_pol_cmac'];
cmac_ref = 'casper_library_correlator/dual_pol_cmac';
selection_bits = num2str(ceil(log2(n_ants)) + ceil(log2(acc_len)));
cmac_sources = {'Delay3', 'Mux', 'acc_in', 'Delay1', 'valid_in'};
require_managed_children(blk, [cmac_sources, {'a_del', 'rst', 'a_del_out', 'rst_out', ...
    'acc_out', 'valid_out', 'Constant', 'Counter'}], 'casper:tapMissingBlock');
[compatible_cmac, stock_cmac] = cmac_identity_ok(cmac, cmac_ref);
counter = [blk '/Counter'];
if same_state(blk, state{:}) && ...
        block_parameters_match([blk '/Constant'], {'n_bits', str2double(selection_bits), 'const', ant_sep * acc_len}) && ...
        block_parameters_match(counter, {'n_bits', str2double(selection_bits), 'cnt_to', n_ants * acc_len - 1, ...
            'start_count', 0, 'cnt_by_val', 1, 'en', 'off', 'rst', 'on'}) && ...
        counter_option_matches(counter, 'cnt_type', 'Count Limited') && ...
        counter_option_matches(counter, 'operation', 'Up') && ...
        compatible_cmac && ...
        cmac_parameters_match(cmac, n_bits, acc_len, add_latency, mult_latency, mult_type, stock_cmac)
    check_tap_cmac_ports(cmac);
    if cmac_wiring_intact(blk, cmac, cmac_sources) && baseline_branches_intact(blk) && ...
            delay_wiring_intact(delay, delay_source, delay_destination, acc_len, bram_latency, use_bram_delay, legacy_mask)
        save_state(blk, state, state_args{:});
        return;
    end
end
recover_position = legacy_mask && disconnected_v3_cmac(blk, cmac);
munge_block(blk, extra_args{:});

cmac_params = {'LinkStatus','inactive', 'mult_latency',num2str(mult_latency), ...
    'add_latency',num2str(add_latency), 'acc_len',num2str(acc_len), ...
    'n_bits_in',num2str(n_bits), 'bin_pt_in',num2str(n_bits-1)};
cmac_handle = getSimulinkBlockHandle(cmac);
position = [];
if cmac_handle ~= -1 && ~strcmp(get_param(cmac_handle, 'Commented'), 'off')
    set_param(cmac_handle, 'Commented', 'off');
end
if cmac_handle == -1
    load_system('casper_library_correlator');
    add_block(cmac_ref, cmac, 'Position', [405 98 480 172]);
    stock_cmac = true;
elseif ~compatible_cmac
    load_system('casper_library_correlator');
    if ~recover_position
        position = get_param(cmac_handle, 'Position');
    end
    replace_block(blk, 'LookUnderMasks', 'all', 'SearchDepth', 1, 'Name', 'dual_pol_cmac', cmac_ref, 'noprompt');
    stock_cmac = true;
end
status = get_param(cmac, 'StaticLinkStatus');
if ~any(strcmp(status, {'inactive', 'none'}))
    set_param(cmac, 'LinkStatus', 'inactive');
end
if stock_cmac
    restore_numeric_bindings(cmac, cmac_params(3:end), str2double(cmac_params(4:2:end)));
end
if strcmp(status, 'none')
    set_param(cmac, cmac_params{3:end});
else
    set_param(cmac, cmac_params{:});
end

if mult_type==2,
    set_param([blk,'/dual_pol_cmac'],'multiplier_implementation','standard core');
elseif mult_type==1,
    set_param([blk,'/dual_pol_cmac'],'multiplier_implementation','embedded multiplier core');
else,
    set_param([blk,'/dual_pol_cmac'],'multiplier_implementation','behavioral HDL');
end

parameters_ok = cmac_parameters_match(cmac, n_bits, acc_len, add_latency, mult_latency, mult_type, stock_cmac);
repair_legacy_connections(blk, cmac);
if ~parameters_ok
    error('casper:cmacParameters', '%s does not have the requested CMAC parameters.', cmac);
end
if ~isempty(position)
    set_param(cmac, 'Position', position);
end
if recover_position
    set_param(cmac, 'Position', [405 98 480 172]);
end
for name = {'Constant', 'Counter'}
    child = getSimulinkBlockHandle([blk '/' name{1}]);
    if ~strcmp(get_param(child, 'Commented'), 'off')
        set_param(child, 'Commented', 'off');
    end
end
set_param([blk,'/Constant'], 'n_bits', selection_bits, 'const', num2str(ant_sep * acc_len));
% Suspend limit validation while normalizing the old start, step and direction.
set_param(counter, 'cnt_type', 'Free Running');
set_param(counter, 'start_count', '0', 'cnt_by_val', '1', 'operation', 'Up', 'en', 'off', 'rst', 'on');
set_param([blk,'/Counter'], 'n_bits', selection_bits, 'cnt_to', num2str(n_ants * acc_len - 1));
set_param(counter, 'cnt_type', 'Count Limited');
connect_missing(blk, [blk '/rst'], 1, counter, 1);

if ~cmac_wiring_intact(blk, cmac, cmac_sources) || ~baseline_branches_intact(blk)
    error('casper:cmacWiring', '%s baseline tap connections could not be restored.', blk);
end


%   if mult_type==2,
%        replace_block(get_param(multipliers{i},'Parent'),'Name',get_param(multipliers{i},'Name'),...
%            'casper_library_multipliers/cmult_4bit_br*','noprompt');
%    elseif mult_type==1,
%        replace_block(get_param(multipliers{i},'Parent'),'Name',get_param(multipliers{i},'Name'),...
%            'casper_library_multipliers/cmult_4bit_em*','noprompt');
%    else,
%        replace_block(get_param(multipliers{i},'Parent'),'Name',get_param(multipliers{i},'Name'),...
%            'casper_library_multipliers/cmult_4bit_sl*','noprompt');
%    end
%end

% Configure the delay to use bram or slrs
delay_handle = getSimulinkBlockHandle(delay);
delay_type = '';
delay_mask_names = {};
delay_mask_vars = '';
has_control_ports = false;
if delay_handle == -1
    load_system('casper_library_delays');
else
    delay_type = get_param(delay_handle, 'MaskType');
    delay_mask_names = get_param(delay_handle, 'MaskNames');
    delay_mask_vars = get_param(delay_handle, 'MaskVariables');
    has_control_ports = has_execution_control_ports(get_param(delay_handle, 'PortHandles'));
end
has_async = any(strcmp('async', delay_mask_names));
has_bram_params = all(ismember({'DelayLen', 'bram_latency'}, delay_mask_names));
has_slr_params = any(strcmp('DelayLen', delay_mask_names));
eval_delay_len = ~isempty(regexp(delay_mask_vars, '(?:^|;)\s*DelayLen\s*=\s*@', 'once'));
eval_bram_lat = ~isempty(regexp(delay_mask_vars, '(?:^|;)\s*bram_latency\s*=\s*@', 'once'));
has_modern_bram_params = has_bram_params && eval_delay_len && eval_bram_lat;
has_modern_slr_params = has_slr_params && eval_delay_len;

% The three-field legacy tap has a two-field BRAM delay mask.
legacy_bram = legacy_mask && strcmp(delay_type, 'delay_bram') && ...
    is_legacy_bram_delay_mask(delay_mask_names) && ~has_control_ports;
% Reuse a matching delay to avoid re-entering its mask during replacement.
if use_bram_delay
    bram_params = {'DelayLen',num2str(acc_len), 'bram_latency',num2str(bram_latency)};
    if legacy_bram
        if ~strcmp(get_param(delay, 'LinkStatus'), 'none')
            set_param(delay, 'LinkStatus', 'inactive');
        end
        uncomment_tap_delay(delay, true, true);
        ports = get_param(delay, 'PortHandles');
        legacy_bram = isscalar(ports.Inport) && isscalar(ports.Outport);
        if legacy_bram
            set_param(delay, bram_params{:});
            % Retain the two-field delay only if its own mask keeps 1-in/1-out
            % ports and configures the delay graph correctly.
            ports = get_param(delay, 'PortHandles');
            has_control_ports = has_execution_control_ports(ports);
            legacy_bram = isscalar(ports.Inport) && isscalar(ports.Outport) && ~has_control_ports && ...
                tap_delay_parameters_intact(delay, acc_len, bram_latency, true);
        end
    end
    if ~legacy_bram
        if delay_handle == -1
            add_block('casper_library_delays/delay_bram', delay, 'Position', [225 25 270 65]);
        elseif ~strcmp(delay_type, 'delay_bram') || ~has_async || ~has_modern_bram_params || has_control_ports
            prepare_tap_delay_replacement(delay);
            replace_block(blk, 'LookUnderMasks', 'all', 'SearchDepth', 1, ...
                'Name', 'delay', 'casper_library_delays/delay_bram','noprompt');
        end
        if ~strcmp(get_param(delay, 'LinkStatus'), 'none')
            set_param(delay, 'LinkStatus', 'inactive');
        end
        uncomment_tap_delay(delay, true, false);
        set_param(delay, bram_params{:}, 'async', 'off');
    end
else
    if delay_handle == -1
        add_block('casper_library_delays/delay_slr', delay, 'Position', [225 25 270 65]);
    elseif ~strcmp(delay_type, 'delay_slr') || ~has_async || ~has_modern_slr_params || has_control_ports
        prepare_tap_delay_replacement(delay);
        replace_block(blk, 'LookUnderMasks', 'all', 'SearchDepth', 1, ...
            'Name', 'delay', 'casper_library_delays/delay_slr','noprompt');
    end
    if ~any(strcmp(get_param(delay, 'StaticLinkStatus'), {'inactive', 'none'}))
        set_param(delay, 'LinkStatus', 'inactive');
    end
    remove_incompatible_slr_delay(delay);
    uncomment_tap_delay(delay, false, false);
    set_param(delay, 'DelayLen',num2str(acc_len), 'async', 'off');
end
% A retained legacy BRAM already passed the port and configuration checks.
if ~use_bram_delay || ~legacy_bram
    ensure_tap_delay_ports(delay, acc_len, bram_latency, use_bram_delay);
end
connect_missing(blk, delay_source, 1, delay, 1);
connect_missing(blk, delay, 1, delay_destination, 1);
if ~block_input_matches(delay_source, 1, delay, 1) || ~block_input_matches(delay, 1, delay_destination, 1)
    error('casper:tapDelayWiring', '%s does not have the required data delay connections.', delay);
end

fmtstr = sprintf('ant_sep=%d, mult=%d, bram=%d', ant_sep, mult_type, use_bram_delay);
set_param(blk, 'AttributesFormatString', fmtstr);
save_state(blk, state, state_args{:});
end

function repair_legacy_connections(blk, cmac)
% Both baseline layouts use the same CMAC connections and output branches.
sources = {'Delay3', 'Mux', 'acc_in', 'Delay1', 'valid_in'};
check_tap_cmac_ports(cmac);
for k = 1:numel(sources)
    connect_missing(blk, [blk '/' sources{k}], 1, cmac, k);
end
connect_missing(blk, cmac, 1, [blk '/acc_out'], 1);
connect_missing(blk, cmac, 2, [blk '/valid_out'], 1);
connect_missing(blk, [blk '/Delay3'], 1, [blk '/a_del_out'], 1);
connect_missing(blk, [blk '/Delay1'], 1, [blk '/rst_out'], 1);
end

function intact = baseline_branches_intact(blk)
intact = false;
branches = {'Delay3', 'a_del_out'; 'Delay1', 'rst_out'; 'rst', 'Counter'};
for k = 1:size(branches, 1)
    source = getSimulinkBlockHandle([blk '/' branches{k,1}]);
    ports = get_param([blk '/' branches{k,2}], 'PortConnectivity');
    if isempty(ports) || ~isequal(ports(1).SrcBlock, source) || ~isequal(ports(1).SrcPort, 0)
        return;
    end
end
intact = true;
end

function matches = counter_option_matches(counter, field, expected)
matches = false;
if ~isfield(get_param(counter, 'DialogParameters'), field) && ...
        ~any(strcmp(field, get_param(counter, 'MaskNames')))
    return;
end
value = get_param(counter, field);
matches = (ischar(value) || isstring(value)) && strcmpi(strtrim(char(value)), expected);
end

function disconnected = disconnected_v3_cmac(blk, cmac)
% Capture the migration signature before replacement changes the ports.
disconnected = false;
cache = get_param(blk, 'UserData');
if getSimulinkBlockHandle(cmac) == -1 || ~isfield(cache, 'parameters') || ...
        ~isfield(cache.parameters, 'block_version') || ...
        ~isequal(cache.parameters.block_version, 3)
    return;
end
handles = get_param(cmac, 'PortHandles');
ports = get_param(cmac, 'PortConnectivity');
acc = get_param([blk '/acc_out'], 'PortConnectivity');
valid = get_param([blk '/valid_out'], 'PortConnectivity');
disconnected = numel(handles.Inport) == 5 && numel(ports) >= 5 && ...
    all([ports(1:5).SrcBlock] == -1) && isempty([ports(6:end).DstBlock]) && ...
    ~isempty(acc) && acc(1).SrcBlock == -1 && ~isempty(valid) && valid(1).SrcBlock == -1;
end
