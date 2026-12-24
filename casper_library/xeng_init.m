function xeng_init(blk, varargin)
% Initialize and configure the windowed CASPER X Engine with configurable output demux.
%

% Declare any default values for arguments you might like.
defaults = {'n_ants',8,...
            'n_bits',4,...
            'use_ded_mult', 1,...
            'use_bram_delay', 1,...
            'demux_factor', '1',...
            'add_latency', 1,...
            'mult_latency', 1,...   
            'bram_latency', 2,...   
            'acc_len', 128};
check_mask_type(blk, 'xeng');
redraw = begin_xeng_redraw(get_param(blk, 'Handle'));
if isempty(redraw), return, end

n_ants = get_var('n_ants', 'defaults', defaults, varargin{:});
validateattributes(n_ants, {'numeric'}, {'scalar', 'real', 'finite', 'integer'}, mfilename, 'n_ants');
if n_ants == 0
    state = {'block_version', 5, 'defaults', defaults, varargin{:}};
    if same_state(blk, state{:}), return, end
    munge_block(blk, varargin{:});
    delete_lines(blk);
    clean_blocks(blk);
    set_param(blk, 'AttributesFormatString', '');
    save_state(blk, state{:});
    return;
end

requested_n_ants = n_ants;
n_ants = max(4, double(n_ants));
if n_ants == 5
    error('casper:xengAntennaCount', 'X-engine does not support 5 antennas.');
end

acc_len = get_var('acc_len', 'defaults', defaults, varargin{:});
validateattributes(acc_len, {'numeric'}, {'scalar', 'real', 'finite', 'integer'}, mfilename, 'acc_len');
acc_len = double(acc_len);
use_ded_mult = get_var('use_ded_mult', 'defaults', defaults, varargin{:});
mult_type = get_var('mult_type', 'defaults', {'mult_type', use_ded_mult}, varargin{:});
use_bram_delay = tap_integer(blk, 'use_bram_delay', defaults, varargin);
n_bits = tap_integer(blk, 'n_bits', defaults, varargin);
add_latency = tap_integer(blk, 'add_latency', defaults, varargin);
mult_latency = tap_integer(blk, 'mult_latency', defaults, varargin);
bram_latency = tap_integer(blk, 'bram_latency', defaults, varargin);
demux_factor = get_var('demux_factor', 'defaults', defaults, varargin{:});
if ischar(demux_factor) || (isstring(demux_factor) && isscalar(demux_factor))
    expression = char(demux_factor);
    demux_factor = str2double(expression);
    if isnan(demux_factor)
        [demux_factor, resolved] = slResolve(expression, blk, 'expression');
        if ~resolved, demux_factor = NaN; end
    end
end

if add_latency < 0 || mult_latency < 0 || add_latency + mult_latency < 1
    error('casper:cmacLatency', 'CMAC requires nonnegative add_latency and mult_latency with a sum of at least 1.');
end

num_taps = floor(n_ants/2) + 1;
if num_taps >= acc_len
    error('casper:xengAccumulationLength', 'X-engine accumulation length must be > floor(n_ants/2 + 1) = %d.', num_taps);
end

% Preflight both tap types before changing even the parent mask. For
% n_ants >= 4 and acc_len > num_taps, the baseline delay (acc_len) is
% shorter than the auto delay, which is at least 2*(acc_len - 1).
if n_bits < 1
    error('casper:tapBitWidth', 'X-engine taps require at least one input bit.');
end
if use_bram_delay && (bram_latency < 1 || acc_len <= bram_latency + 1)
    error('casper:tapBramDelayLength', ...
        'X-engine BRAM taps require bram_latency >= 1 and acc_len > bram_latency + 1.');
end

if ~(isnumeric(mult_type) || islogical(mult_type)) || ~isreal(mult_type) || ~isvector(mult_type) || ...
        ~(isscalar(mult_type) || numel(mult_type) == num_taps) || ...
        ~all(ismember(mult_type, [0 1 2]))
    error('casper:xengMultiplierType', ...
        'X-engine multiplier type must be 0, 1, or 2, supplied as a scalar or one value for each of the %d taps.', num_taps);
end

if ~isnumeric(demux_factor) || ~isscalar(demux_factor) || ~isreal(demux_factor) || ~ismember(demux_factor, [1 2 4 8])
    error('casper:xengDemuxFactor', 'X-engine demux factor must be 1, 2, 4, or 8.');
end

demux_factor = double(demux_factor);
mult_type = double(mult_type);

% Both saved read controllers first read one timer period after start.
frame_clocks = n_ants * acc_len;
num_validins = n_ants * num_taps;
num_elements = n_ants * (n_ants + 1) / 2;
output_words = demux_factor * num_elements;
ship_el_del = floor(frame_clocks / num_validins / demux_factor) - 1;
if ship_el_del < 0
    error('casper:xengDescrambleOutputSpace', ...
        'Insufficient output space for this configuration. Try a lower demux setting. Else you need fewer antennas or longer xeng acc time.');
end
clocks_per_word = ship_el_del + 1;
read_clocks = output_words * clocks_per_word;
if read_clocks > frame_clocks
    error('casper:xengReadSchedule', ...
        'X-engine descrambler needs %d clocks for %d output words, but the frame has %d clocks.', ...
        read_clocks, output_words, frame_clocks);
end

% At the RAM ports the write controller delays each qualified slot by two
% clocks. It blanks tap zero in the last triangle and counts the two address
% ranges separately (the four-antenna child fixes the upper address at 9).
slots = 0:num_validins-1;
lines = floor(slots / num_taps);
taps = mod(slots, num_taps);
slot_clocks = lines * acc_len + taps;
last_triangle = taps < num_taps - 1 - lines;
lower_writes = slot_clocks(~last_triangle) + 2;
upper_writes = slot_clocks(last_triangle & taps ~= 0) + 2;
if n_ants == 4
    pivot = 9;
else
    pivot = n_ants/2 * num_taps + num_taps * n_ants/4;
end
if numel(lower_writes) ~= pivot || numel(upper_writes) ~= num_elements - pivot
    error('casper:xengReadSchedule', ...
        'X-engine descrambler cannot write every baseline once per frame with %d antennas.', n_ants);
end
% The upper triangle wraps the antenna sequence. Its slots carry the
% previous integration, so this readout needs their next traversal.
write_clocks = [lower_writes, upper_writes + frame_clocks];

% The read-start comparator sees the threshold after the qualifying slot
% advances the counter. Its rising edge adds no further clock of latency.
start_slot = ceil(num_validins * 3/4) - 1;
read_start = slot_clocks(start_slot + 1) + 3;
first_reads = read_start + ((0:num_elements-1) * demux_factor + 1) * clocks_per_word;
last_reads = first_reads + (demux_factor - 1) * clocks_per_word;
bad_baseline = find(first_reads <= write_clocks | last_reads >= write_clocks + frame_clocks, 1);
if ~isempty(bad_baseline)
    error('casper:xengReadSchedule', ...
        'X-engine descrambler reads wide address %d outside the lifetime of the requested integration.', bad_baseline - 1);
end

arg_names = varargin(1:2:end);
extra_args = varargin;
extra_args(repelem(ismember(arg_names, [defaults(1:2:end), {'mult_type'}]), 2)) = [];
state = {'block_version', 5, 'n_ants', n_ants, 'n_bits', n_bits, 'acc_len', acc_len, ...
    'demux_factor', demux_factor, 'add_latency', add_latency, 'mult_latency', mult_latency, ...
    'bram_latency', bram_latency, 'use_ded_mult', use_ded_mult, 'mult_type', mult_type, ...
    'use_bram_delay', use_bram_delay, extra_args{:}};
% Compare the resolved drawing, but back-populate the original mask values.
state_args = state;
for k = 3:2:numel(state)
    state_args{k+1} = get_var(state{k}, 'defaults', state, varargin{:});
end

if requested_n_ants < 4 && ~strcmp(get_param(blk, 'n_ants'), '4')
    warndlg('X engine is not designed to work with less than 4 antennas. Defaulting to 4.');
    warning('X Engine is not designed to work with less than 4 antennas. Defaulting to 4.');
    set_param(blk, 'n_ants', '4');
end
if same_state(blk, state{:})
    save_state(blk, state, state_args{:});
    return;
end
munge_block(blk, varargin{:});

fix_pnt_pos = (n_bits-1)*2;
xeng_delay = add_latency + mult_latency + acc_len + num_taps + 1;
bit_growth = ceil(log2(acc_len));
ant_bits = ceil(log2(n_ants));
n_bits_xeng_out = (2*n_bits + 1 + bit_growth);
n_bits_scaled_out = 2^(ceil(log2(n_bits_xeng_out)));

if (mod(n_ants,2) ~= 0)
    warndlg(sprintf('X engine is not tested for non-2^N antennas. YMMV.'));
    warning('X engine is not tested for non-2^N antennas. YMMV.');
end

%fprintf('variables all done\n');

% Begin redrawing
%================
set_param(blk,'LinkStatus','inactive'); 
delete_lines(blk);

% Add taps
x = 275;

reuse_block(blk, 'auto_tap', 'casper_library_correlator/auto_tap',...
                'Position',[135, 51, 230, 169], ...
                'n_ants',num2str(n_ants), ...                            
                'n_bits',num2str(n_bits), ...
                'acc_len',num2str(acc_len), ...
                'add_latency',num2str(add_latency), ...
                'mult_latency',num2str(mult_latency), ...
                'bram_latency',num2str(bram_latency), ...
                'mult_type',num2str(mult_type(1)), ...
                'use_bram_delay', num2str(use_bram_delay));
            
for i=1:floor(n_ants/2),
        name = ['baseline_tap', num2str(i)];
        reuse_block(blk, name, 'casper_library_correlator/baseline_tap', ...
            'n_ants',num2str(n_ants), ...            
            'n_bits',num2str(n_bits), ...
            'acc_len',num2str(acc_len), ...
            'add_latency',num2str(add_latency), ...
            'mult_latency',num2str(mult_latency), ...
            'bram_latency',num2str(bram_latency), ...
            'mult_type',num2str(mult_type(min(i+1, numel(mult_type)))), ...
            'ant_sep', num2str(i), 'Position', [x, 52, x+95, 168], ...
            'use_bram_delay', num2str(use_bram_delay));
        x = x + 135;
end

% Add Misc static blocks
reuse_block(blk, 'Constant', 'xbsIndex_r4/Constant', 'Position', [15,89,85,121],...
            'const','0',...
            'gui_display_data_type','Fixed-point','arith_type','Unsigned',...
            'bin_pt','0',...
            'explicit_period','on',...
            'period','1',...
            'n_bits',sprintf('%d',8 * n_bits_xeng_out));

reuse_block(blk, 'sample_and_hold1', 'casper_library_misc/sample_and_hold', 'Position', [140,255,180,315],...
            'period',sprintf('%d',n_ants * acc_len),...
            'LinkStatus','inactive');

reuse_block(blk, 'sample_and_hold2', 'casper_library_misc/sample_and_hold', 'Position', [x + 100,190,x+140,250],...
            'period',sprintf('%d',n_ants * acc_len),...
            'LinkStatus','inactive');

reuse_block(blk, 'sample_and_hold3', 'casper_library_misc/sample_and_hold', 'Position', [x + 250,190,x+290,250],...
            'period',sprintf('%d',n_ants * acc_len),...
            'LinkStatus','inactive');

reuse_block(blk, 'delay', 'xbsIndex_r4/Delay','Position', [x + 350, 220, x + 380, 230],...
            'reg_retiming','on',...
            'latency','1');

reuse_block(blk, 'Constant1', 'xbsIndex_r4/Constant', 'Position', [15,124,85,156],...
            'const','0',...
            'gui_display_data_type','Boolean','arith_type','Boolean',...
            'bin_pt','0',...
            'explicit_period','on',...
            'period','1',...
            'n_bits','1');
        
reuse_block(blk, 'window_delay', 'casper_library_delays/window_delay',...
            'Position', [135, 200, x-135+95, 230], ...
            'delay',num2str(xeng_delay));

% Add ending terminators
reuse_block(blk, 'Term1', 'built-in/Terminator', 'Position', [x, 25, x + 20, 45]);
reuse_block(blk, 'Term2', 'built-in/Terminator', 'Position', [x, 65, x + 20, 85]);
reuse_block(blk, 'Term3', 'built-in/Terminator', 'Position', [x, 130, x + 20, 150]);
     
% Set output port positions (the order here is a conflict with the SKA repo
reuse_block(blk, 'sync_out', 'built-in/outport','Position', [x + 400, 160, x + 430, 174]);
reuse_block(blk, 'acc', 'built-in/outport','Position', [x + 400, 100, x + 430, 114]);
reuse_block(blk, 'valid', 'built-in/outport','Position', [x + 400, 130, x + 430, 144]);
reuse_block(blk, 'mcnt_out', 'built-in/outport','Position', [x + 400, 190, x + 430, 204]);

% Set input port positions
reuse_block(blk, 'sync_in', 'built-in/inport','Position', [55,178,85,192]);
reuse_block(blk, 'ant', 'built-in/inport','Position', [55,53,85,67]);
reuse_block(blk, 'window_valid', 'built-in/inport','Position', [55,223,85,237]);
reuse_block(blk, 'mcnt_in', 'built-in/inport','Position', [55,293,85,307]);

last_baseline_tap = ['baseline_tap', num2str(floor(n_ants/2))];

% Migrate obsolete inactive descrambler copies (pre-ceil(log2(acc_len)) width
% or pre-ReadArmed startup qualification) while preserving custom user blocks.
if (n_ants == 4)
    desc_name = 'xeng_descramble_4ant';
else
    desc_name = 'xeng_descramble';
end
desc_blk = [blk, '/', desc_name];
if getSimulinkBlockHandle(desc_blk) ~= -1 && ...
        strcmp(get_param(desc_blk, 'AncestorBlock'), ['casper_library_correlator/', desc_name]) && ...
        (getSimulinkBlockHandle([desc_blk, '/ReadArmed']) == -1 || ...
         isempty(strfind(get_param(desc_blk, 'MaskInitialization'), 'ceil(log2(acc_len))')))
    delete_block(desc_blk);
end

if (n_ants == 4)
    reuse_block(blk, 'xeng_descramble_4ant', 'casper_library_correlator/xeng_descramble_4ant', ...
        'Position', [x + 100, 105, x + 200, 163], ...
        'n_bits', sprintf('%d',n_bits), ...
        'demux_factor', sprintf('%d',demux_factor),...
        'LinkStatus','inactive',...
        'acc_len', sprintf('%d',acc_len));
    
    add_line(blk, [last_baseline_tap, '/4'], 'xeng_descramble_4ant/1','autorouting', 'on');
    add_line(blk, [last_baseline_tap, '/5'], 'xeng_descramble_4ant/2', 'autorouting', 'on');
    add_line(blk, [last_baseline_tap, '/7'], 'xeng_descramble_4ant/3', 'autorouting', 'on');
    add_line(blk, 'window_delay/1', 'xeng_descramble_4ant/4', 'autorouting', 'on');
    
    add_line(blk, 'xeng_descramble_4ant/1', 'acc/1', 'autorouting', 'on');
    add_line(blk, 'xeng_descramble_4ant/2', 'valid/1', 'autorouting', 'on');
    add_line(blk, 'xeng_descramble_4ant/3', 'sync_out/1', 'autorouting', 'on');
    add_line(blk, 'xeng_descramble_4ant/3', 'sample_and_hold3/1', 'autorouting', 'on');
    

    
else
    reuse_block(blk, 'xeng_descramble', 'casper_library_correlator/xeng_descramble', ...
        'Position', [x + 100, 105, x + 200, 163], ...
        'num_ants', sprintf('%d',n_ants), ...
        'n_bits', sprintf('%d',n_bits), ...
        'demux_factor', sprintf('%d',demux_factor),...
        'LinkStatus','inactive',...
        'acc_len', sprintf('%d',acc_len));
    add_line(blk, 'xeng_descramble/1', 'acc/1', 'autorouting', 'on');
    add_line(blk, 'xeng_descramble/2', 'valid/1', 'autorouting', 'on');
    add_line(blk, 'xeng_descramble/3', 'sync_out/1', 'autorouting', 'on');
    add_line(blk, 'xeng_descramble/3', 'sample_and_hold3/1', 'autorouting', 'on');
    
    add_line(blk, [last_baseline_tap, '/4'], 'xeng_descramble/1','autorouting', 'on');
    add_line(blk, [last_baseline_tap, '/5'], 'xeng_descramble/2', 'autorouting', 'on');
    add_line(blk, [last_baseline_tap, '/7'], 'xeng_descramble/3', 'autorouting', 'on');
    add_line(blk, 'window_delay/1', 'xeng_descramble/4', 'autorouting', 'on');

end


% Add lines
%==========
add_line(blk, 'ant/1', 'auto_tap/1', 'autorouting', 'on');
add_line(blk, 'ant/1', 'auto_tap/2', 'autorouting', 'on');
add_line(blk, 'Constant/1', 'auto_tap/4', 'autorouting', 'on');
add_line(blk, 'Constant1/1', 'auto_tap/5', 'autorouting', 'on');
add_line(blk, 'sync_in/1', 'auto_tap/6', 'autorouting', 'on');
add_line(blk, 'window_valid/1', 'window_delay/1', 'autorouting', 'on');

add_line(blk, 'sync_in/1', 'sample_and_hold1/1', 'autorouting', 'on');

add_line(blk, 'mcnt_in/1', 'sample_and_hold1/2', 'autorouting', 'on');
add_line(blk, 'sample_and_hold1/1', 'sample_and_hold2/2', 'autorouting', 'on');
add_line(blk, 'sample_and_hold2/1', 'sample_and_hold3/2', 'autorouting', 'on');
add_line(blk, 'sample_and_hold3/1', 'delay/1', 'autorouting', 'on');
add_line(blk, 'delay/1', 'mcnt_out/1', 'autorouting', 'on');

for i=1:floor(n_ants / 2)
    if i == 1
        prevblk = 'auto_tap';
    else
        prevblk = ['baseline_tap', num2str(i-1)];
    end
    thisblk = ['baseline_tap', num2str(i)];
    add_line(blk, [prevblk, '/1'], [thisblk, '/1'], 'autorouting', 'on');
    add_line(blk, [prevblk, '/2'], [thisblk, '/2'], 'autorouting', 'on');
    add_line(blk, [prevblk, '/3'], [thisblk, '/3'], 'autorouting', 'on');
    add_line(blk, [prevblk, '/4'], [thisblk, '/4'], 'autorouting', 'on');
    add_line(blk, [prevblk, '/5'], [thisblk, '/5'], 'autorouting', 'on');
    add_line(blk, [prevblk, '/6'], [thisblk, '/6'], 'autorouting', 'on');
    add_line(blk, [prevblk, '/7'], [thisblk, '/7'], 'autorouting', 'on');
end

add_line(blk, [last_baseline_tap, '/1'], 'auto_tap/3', 'autorouting', 'on');
add_line(blk, [last_baseline_tap, '/2'], 'Term1/1', 'autorouting', 'on');
add_line(blk, [last_baseline_tap, '/3'], 'Term2/1', 'autorouting', 'on');
add_line(blk, [last_baseline_tap, '/6'], 'Term3/1', 'autorouting', 'on');
add_line(blk, [last_baseline_tap, '/7'], 'sample_and_hold2/1', 'autorouting', 'on');

clean_blocks(blk);

fmtstr = sprintf('n_ant=%d, bits=%d, mult_typ=%s, bram_typ=%d', n_ants, n_bits, num2str(mult_type), use_bram_delay);
set_param(blk, 'AttributesFormatString', fmtstr);
save_state(blk, state, state_args{:});
end

function value = tap_integer(blk, name, defaults, args)
% Match the tap callbacks' scalar contract before changing the parent graph.
value = get_var(name, 'defaults', defaults, args{:});
if ischar(value) || (isstring(value) && isscalar(value))
    [value, resolved] = slResolve(char(value), blk, 'expression');
    if ~resolved
        error('casper:tapMaskExpression', 'Cannot resolve %s for %s.', name, blk);
    end
end
validateattributes(value, {'numeric', 'logical'}, {'scalar', 'real', 'finite', 'integer'}, mfilename, name);
value = double(value);
end

function guard = begin_xeng_redraw(block, release)
% Child parameter evaluation on a freshly loaded model can re-enter xeng_init.
persistent active
guard = [];
if nargin == 2 && release
    active(active == block) = [];
elseif ~ismember(block, active)
    guard = onCleanup(@() begin_xeng_redraw(block, true));
    active(end+1) = block;
end
end
