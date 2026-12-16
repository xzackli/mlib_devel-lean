function auto_tap_init(blk, varargin)
% Initialize and configure a auto_tap block in the CASPER X Engine.
%
% auto_tap_init(blk, varargin)
%
% blk = The baseline_tap block
% varargin = {'varname', 'value', ...} pairs
% 
% Valid varnames for this block are:
% use_ded_mult = Use dedicated cores for multiplying (otherwise, use
% slices).

defaults = {
    'n_ants'            4 , ...
    'n_bits'            4 , ...
    'acc_len'           32, ...
    'add_latency'       1 , ...
    'mult_latency'      2 , ...
    'bram_latency'      2 , ...
    'mult_type'         1 , ...
    'use_bram_delay'    1 , ...
};

check_mask_type(blk, 'auto_tap');
[redraw_guard, entered] = begin_tap_redraw(blk); %#ok<ASGLU>
if ~entered, return, end
% Saved callbacks pass raw dialog expressions.
scope = get_param(blk, 'Parent');
params = defaults;
typed_params = defaults;
arg_names = varargin(1:2:end);
for k = 1:2:numel(params)
    name = params{k};
    arg = find(strcmp(name, arg_names), 1);
    value = params{k+1};
    if ~isempty(arg)
        value = varargin{2*arg};
        if ischar(value) || isstring(value)
            % Dialog expressions and direct overrides use the enclosing scope.
            if isempty(scope)
                mask_names = get_param(blk, 'MaskNames');
                mask_arg = find(strcmp(name, mask_names), 1);
                mask_values = get_param(blk, 'MaskValues');
                resolved = false;
                if ~isempty(mask_arg) && strcmp(value, mask_values{mask_arg})
                    mask_workspace = get_param(blk, 'MaskWSVariables');
                    mask_var = [];
                    if ~isempty(mask_workspace)
                        mask_var = find(strcmp(name, {mask_workspace.Name}), 1);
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
    end
    validateattributes(value, {'numeric', 'logical'}, {'scalar', 'real', 'finite', 'integer'}, mfilename, name);
    typed_params{k+1} = value;
    params{k+1} = double(value);
end

n_ants = get_var('n_ants', params{:});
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
    error('casper:tapBitWidth', 'Auto tap requires at least one input bit.');
end
if n_ants < 1
    error('casper:autoTapAntennaCount', 'Auto tap requires at least one antenna.');
end
% A singleton integration gives the CMAC counter and comparator constant zero bits.
if acc_len < 2
    error('casper:autoTapAccumulationLength', 'Auto tap requires acc_len to be at least 2 for its CMAC.');
end
delay_len = (acc_len - 1)*ceil(n_ants/2) + ceil(n_ants/2)-floor(n_ants/2);
if use_bram_delay && (bram_latency < 1 || delay_len <= bram_latency + 1)
    error('casper:tapBramDelayLength', ...
        'Auto tap BRAM delay requires bram_latency >= 1 and delay_len > bram_latency + 1.');
end

% Preserve options such as munge, without keeping raw numeric expressions in the key.
extra_args = varargin;
extra_args(repelem(ismember(arg_names, params(1:2:end)), 2)) = [];
state = [{'block_version', 3}, params, extra_args];
% Class-only changes update mask parameters without rewiring this drawing.
state_args = [state(1:2), typed_params, extra_args];
delay = [blk '/delay'];
delay_source = [blk '/a_loop'];
delay_destination = [blk '/a_end_out'];
cmac = [blk '/dual_pol_cmac'];
cmac_ref = 'casper_library_correlator/dual_pol_cmac';
cmac_sources = {'a_del', 'a_ndel', 'acc_in', 'sync_in', 'valid_in'};
require_managed_children(blk, [cmac_sources, {'a_loop', 'a_end_out', 'acc_out', ...
    'valid_out', 'sync_delay', 'sync_out'}], 'casper:tapMissingBlock');
sync_delay = [blk '/sync_delay'];
allow_literal_sync = custom_sync_delay(sync_delay);
[compatible_cmac, stock_cmac] = cmac_identity_ok(cmac, cmac_ref);
sync_delay_len = add_latency + mult_latency + acc_len + floor(n_ants/2 + 1) + 1;
if same_state(blk, state{:}) && ...
        block_parameters_match(sync_delay, {'DelayLen', sync_delay_len}, [], allow_literal_sync) && ...
        sync_delay_wiring_intact(blk, sync_delay) && compatible_cmac && ...
        cmac_parameters_match(cmac, n_bits, acc_len, add_latency, mult_latency, mult_type, stock_cmac)
    check_tap_cmac_ports(cmac);
    if cmac_wiring_intact(blk, cmac, cmac_sources) && ...
            delay_wiring_intact(delay, delay_source, delay_destination, delay_len, bram_latency, use_bram_delay, false)
        save_state(blk, state, state_args{:});
        return;
    end
end
munge_block(blk, extra_args{:});

fix_pnt_pos = (n_bits-1)*2;
bit_growth = ceil(log2(acc_len));
ant_bits = ceil(log2(n_ants));
n_bits_out = (2*n_bits + 1 + bit_growth);

cmac_params = {'LinkStatus','inactive', 'mult_latency',num2str(mult_latency), ...
    'add_latency',num2str(add_latency), 'acc_len',num2str(acc_len), ...
    'n_bits_in',num2str(n_bits), 'bin_pt_in',num2str(n_bits-1)};
[position, stock_cmac] = restore_tap_cmac(blk, cmac, cmac_ref, cmac_params, compatible_cmac, stock_cmac);

if mult_type==2,
    set_param([blk,'/dual_pol_cmac'],'multiplier_implementation','standard core');
elseif mult_type==1,
    set_param([blk,'/dual_pol_cmac'],'multiplier_implementation','embedded multiplier core');
else
    set_param([blk,'/dual_pol_cmac'],'multiplier_implementation','behavioral HDL');
end
parameters_ok = cmac_parameters_match(cmac, n_bits, acc_len, add_latency, mult_latency, mult_type, stock_cmac);
finalize_tap_cmac(blk, cmac, cmac_sources, position);
if ~parameters_ok
    error('casper:cmacParameters', '%s does not have the requested CMAC parameters.', cmac);
end

delay_handle = getSimulinkBlockHandle(delay);
delay_type = '';
mask_names = {};
delay_mask_vars = '';
has_control_ports = false;
if delay_handle == -1
    load_system('casper_library_delays');
else
    delay_type = get_param(delay_handle, 'MaskType');
    mask_names = get_param(delay_handle, 'MaskNames');
    delay_mask_vars = get_param(delay_handle, 'MaskVariables');
    has_control_ports = has_execution_control_ports(get_param(delay_handle, 'PortHandles'));
end
eval_delay_len = ~isempty(regexp(delay_mask_vars, '(?:^|;)\s*DelayLen\s*=\s*@', 'once'));
eval_bram_lat = ~isempty(regexp(delay_mask_vars, '(?:^|;)\s*bram_latency\s*=\s*@', 'once'));
has_bram_params = all(ismember({'DelayLen', 'bram_latency', 'async'}, mask_names)) && ...
    eval_delay_len && eval_bram_lat;
has_slr_params = all(ismember({'DelayLen', 'async'}, mask_names)) && eval_delay_len;
% Reuse a matching delay to avoid re-entering its mask during replacement.
if use_bram_delay
    if delay_handle == -1
        add_block('casper_library_delays/delay_bram', delay, 'Position', [405 315 445 355]);
    elseif ~strcmp(delay_type, 'delay_bram') || ~has_bram_params || has_control_ports
        prepare_tap_delay_replacement(delay);
        replace_block(blk, 'LookUnderMasks', 'all', 'SearchDepth', 1, ...
            'Name', 'delay', 'casper_library_delays/delay_bram','noprompt');
    end
    if ~strcmp(get_param(delay, 'LinkStatus'), 'none')
        set_param(delay, 'LinkStatus', 'inactive');
    end
    uncomment_tap_delay(delay, use_bram_delay, false);
    set_param(delay, 'DelayLen',num2str(delay_len), 'bram_latency',num2str(bram_latency), 'async', 'off');
else
    if delay_handle == -1
        add_block('casper_library_delays/delay_slr', delay, 'Position', [405 315 445 355]);
    elseif ~strcmp(delay_type, 'delay_slr') || ~has_slr_params || has_control_ports
        prepare_tap_delay_replacement(delay);
        replace_block(blk, 'LookUnderMasks', 'all', 'SearchDepth', 1, ...
            'Name', 'delay', 'casper_library_delays/delay_slr','noprompt');
    end
    if ~any(strcmp(get_param(delay, 'StaticLinkStatus'), {'inactive', 'none'}))
        set_param(delay, 'LinkStatus', 'inactive');
    end
    remove_incompatible_slr_delay(delay);
    uncomment_tap_delay(delay, use_bram_delay, false);
    set_param(delay, 'DelayLen',num2str(delay_len), 'async', 'off');
end
ensure_tap_delay_ports(delay, delay_len, bram_latency, use_bram_delay);
connect_missing(blk, delay_source, 1, delay, 1);
connect_missing(blk, delay, 1, delay_destination, 1);
if ~block_input_matches(delay_source, 1, delay, 1) || ~block_input_matches(delay, 1, delay_destination, 1)
    error('casper:tapDelayWiring', '%s does not have the required data delay connections.', delay);
end
if ~strcmp(get_param(sync_delay, 'Commented'), 'off')
    set_param(sync_delay, 'Commented', 'off');
end
if ~allow_literal_sync
    restore_numeric_bindings(sync_delay, {'DelayLen', num2str(sync_delay_len)}, sync_delay_len);
end
set_param(sync_delay, 'DelayLen', num2str(sync_delay_len));
connect_missing(blk, [blk '/sync_in'], 1, sync_delay, 1);
connect_missing(blk, sync_delay, 1, [blk '/sync_out'], 1);
if ~block_parameters_match(sync_delay, {'DelayLen', sync_delay_len}, [], allow_literal_sync) || ...
        ~sync_delay_wiring_intact(blk, sync_delay)
    error('casper:tapSyncDelay', '%s does not have the requested sync delay and wiring.', sync_delay);
end

%set_param([blk,'/Counter'],'cnt_type','Count Limited');    
%set_param([blk,'/Counter'],'cnt_to',num2str(acc_len-1));    
%set_param([blk,'/Counter'],'n_bits',num2str(n_bits));

%set_param([blk,'/Constant1'],'n_bits',num2str(n_bits));
%set_param([blk,'/Delay'],'latency',num2str(add_latency + mult_latency - 1));

% multipliers = find_system(blk, 'lookUnderMasks', 'all', 'FollowLinks','on', 'masktype', 'Xilinx Multiplier');
% for i=1:length(multipliers),
%     if use_ded_mult,
%         set_param(multipliers{i}, 'use_embedded', 'on');
%     else,
%         set_param(multipliers{i}, 'use_embedded', 'off');
%     end
% end

fmtstr = sprintf('mult_typ=%d, del_typ=%d', mult_type,use_bram_delay);
set_param(blk, 'AttributesFormatString', fmtstr);
save_state(blk, state, state_args{:});
end

function intact = sync_delay_wiring_intact(blk, delay)
intact = block_input_matches([blk '/sync_in'], 1, delay, 1) && ...
    block_input_matches(delay, 1, [blk '/sync_out'], 1);
end

function custom = custom_sync_delay(delay)
reference = 'casper_library_delays/sync_delay';
links = {get_param(delay, 'ReferenceBlock'), get_param(delay, 'AncestorBlock')};
links = strtrim(regexprep(links, '\s+', ' '));
custom = ~any(strcmpi(links, reference) | strcmpi(links, 'casper_library/Delays/sync_delay')) && ...
    ~(strcmp(get_param(delay, 'StaticLinkStatus'), 'none') && has_stock_mask_initialization(delay, reference)) && ...
    force_reuse_enabled();
end
