% dec_fir_async_init(blk)
%
% blk = The block to initialize.
%
% The script will pull the required variables from the block mask.
%

%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%
%                                                                             %
%   Center for Astronomy Signal Processing and Electronics Research           %
%   http://seti.ssl.berkeley.edu/casper/                                      %
%   Copyright (C) 2006 David MacMahon, Aaron Parsons                          %
%                                                                             % 
%   Copyright (C) 2010 Billy Mallard                                          %
%                                                                             % 
%   Karoo Array Telescope Project                                             % 
%   http://www.kat.ac.za                                                      % 
%   Copyright (C) 2011 Andrew Martens                                         %
%                                                                             %
%   This program is free software; you can redistribute it and/or modify      %
%   it under the terms of the GNU General Public License as published by      %
%   the Free Software Foundation; either version 2 of the License, or         %
%   (at your option) any later version.                                       %
%                                                                             %
%   This program is distributed in the hope that it will be useful,           %
%   but WITHOUT ANY WARRANTY; without even the implied warranty of            %
%   MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the             %
%   GNU General Public License for more details.                              %
%                                                                             %
%   You should have received a copy of the GNU General Public License along   %
%   with this program; if not, write to the Free Software Foundation, Inc.,   %
%   51 Franklin Street, Fifth Floor, Boston, MA 02110-1301 USA.               %
%                                                                             %
%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%

function dec_fir_async_init(blk)
clog('entering dec_fir_async_init', 'trace');

debug_fullscale_output = false;

varargin = make_varargin(blk);

% Declare any default values for arguments you might like.
% Added defaults and fixed the quatization default for 10.1 tools AWL
defaults = {'n_inputs', 1, 'output_width', 8, 'output_bp', 7, ...
    'coeff', 0.1, ...
    'quantization', 'Round  (unbiased: +/- Inf)', ...
    'add_latency', 1, 'mult_latency', 2, 'conv_latency', 2, ...
    'lshift', 1, ...
    'coeff_bit_width', 25, 'coeff_bin_pt', 24, ...
    'absorb_adders', 'on', 'adder_imp', 'DSP48', ...
    'async', 'off', 'bus_input', 'off', 'input_width', 16, ...
    'input_bp', 0, 'input_type', 'Unsigned'};

check_mask_type(blk, 'dec_fir_async');

n_inputs = get_var('n_inputs','defaults', defaults, varargin{:});
validateattributes(n_inputs, {'numeric', 'logical'}, {'scalar', 'real', 'finite', 'integer', 'nonnegative'}, ...
    mfilename, 'n_inputs');
n_inputs = double(n_inputs);
coeff = get_var('coeff', 'defaults', defaults, varargin{:});
output_width = double(get_var('output_width', 'defaults', defaults, varargin{:}));
output_bp = double(get_var('output_bp', 'defaults', defaults, varargin{:}));
quantization = get_var('quantization', 'defaults', defaults, varargin{:});
add_latency = double(get_var('add_latency', 'defaults', defaults, varargin{:}));
mult_latency = double(get_var('mult_latency', 'defaults', defaults, varargin{:}));
conv_latency = double(get_var('conv_latency', 'defaults', defaults, varargin{:}));
coeff_bit_width = get_var('coeff_bit_width', 'defaults', defaults, varargin{:});
coeff_bin_pt = get_var('coeff_bin_pt', 'defaults', defaults, varargin{:}); 
lshift = get_var('lshift', 'defaults', defaults, varargin{:}); 
absorb_adders = get_var('absorb_adders', 'defaults', defaults, varargin{:});
adder_imp = get_var('adder_imp', 'defaults', defaults, varargin{:});
async_ops = strcmp('on', get_var('async','defaults', defaults, varargin{:}));
bus_input = strcmp('on', get_var('bus_input','defaults', defaults, varargin{:}));
input_width = get_var('input_width','defaults', defaults, varargin{:});
input_bp = get_var('input_bp','defaults', defaults, varargin{:});
input_type = get_var('input_type','defaults', defaults, varargin{:});

% async_ops = true;
% bus_input = false;

if n_inputs ~= 0
    validateattributes(coeff_bit_width, {'numeric', 'logical'}, {'scalar', 'real', 'finite', 'integer', 'positive'}, ...
        mfilename, 'coeff_bit_width');
    validateattributes(coeff, {'numeric', 'logical'}, {'real'}, mfilename, 'coeff');
    fir_coeff_words(coeff, coeff_bit_width, coeff_bin_pt);
    if ~isvector(coeff) || isempty(coeff)
        error('The FIR coefficients must be a nonempty vector.');
    end
    coeff = coeff(:).';
    if mod(length(coeff), n_inputs) ~= 0
        error('The number of coefficients (%d) must be a multiple of the number of inputs (%d).', ...
            length(coeff), n_inputs);
    end
end
[match, state_args] = fir_same_state(blk, coeff, n_inputs ~= 0, ...
    'defaults', defaults, 'fir_draw_version', 5, varargin{:});
if match, return, end
munge_block(blk, varargin{:});

% default library state
if n_inputs == 0,
  clog('no inputs, clearing dec_fir_async block', 'trace');
  delete_lines(blk);
  clean_blocks(blk);
  set_param(blk,'AttributesFormatString','');
  save_state(blk, state_args{:});
  clog('exiting dec_fir_async_init', 'trace');
  return;
end

% Accept the legacy popup spelling while passing the vendor's exact labels.
switch lower(strtrim(regexprep(quantization, '\s+', ' ')))
    case 'truncate'
        quantization = 'Truncate';
    case 'round (unbiased: +/- inf)'
        quantization = 'Round  (unbiased: +/- Inf)';
    case 'round (unbiased: even values)'
        quantization = 'Round  (unbiased: Even Values)';
    otherwise
        error('Unsupported FIR output quantization: %s', quantization);
end

% how many tap-groups/columns do we need? are the coeffs symmetrical?
num_fir_col = length(coeff) / n_inputs;
coeff_sym = false;
fir_col_type = 'fir_col_async';
if mod(length(coeff),2) == 0 && mod(num_fir_col, 2)==0 
  if isequal(coeff(1:length(coeff)/2), coeff(length(coeff):-1:length(coeff)/2+1))
    num_fir_col = num_fir_col / 2;
    coeff_sym = true;
  end
end

% Preserve the named control ports' effective order on saved async blocks.
dv_out = getSimulinkBlockHandle([blk, '/dv_out']);
of_out = getSimulinkBlockHandle([blk, '/of_out']);
valid_first = async_ops && dv_out ~= -1 && of_out ~= -1 && ...
    strcmp(get_param(dv_out, 'Port'), '3') && strcmp(get_param(of_out, 'Port'), '4');

delete_lines(blk);

% Keep the frame marker in the same clock domain as the tap arithmetic.
tap_latency = mult_latency + (ceil(log2(n_inputs)) + double(coeff_sym))*add_latency;
dvalid_en = 'off';
if async_ops
    dvalid_en = 'on';
end

reuse_block(blk, 'sync_in', 'built-in/inport', ...
    'Position', [0 20 30 36], 'Port', '1');
tap_sync = 'sync_in/1';
if tap_latency > 0
    reuse_block(blk, 'sync_taps', 'xbsIndex_r4/Delay', ...
        'Position', [60 8 100 48], 'en', dvalid_en, 'latency', num2str(tap_latency));
    add_line(blk, 'sync_in/1', 'sync_taps/1');
    tap_sync = 'sync_taps/1';
end

% dv in
arithmetic_latency = tap_latency + ceil(log2(num_fir_col))*add_latency;
data_port_start = 2;
if async_ops,
    if bus_input,
        ypos = 200;
    else
        ypos = n_inputs*60 + 300;
    end
    data_port_start = 3;
    
    reuse_block(blk, 'dv_in', 'built-in/inport', ...
        'Position', [0 ypos 30 ypos+16], 'Port', '2');
    if tap_latency > 0
        add_line(blk, 'dv_in/1', 'sync_taps/2');
    end

    convert_valid = 'dv_in/1';
    if arithmetic_latency > 0
        % Track pipeline fill in accepted samples. Qualify the held sum
        % just after an enabled edge, including the last edge before a gap.
        reuse_block(blk, 'dv_filled', 'xbsIndex_r4/Delay', ...
            'Position', [60 ypos-30 100 ypos], ...
            'latency', num2str(arithmetic_latency), 'en', 'on');
        reuse_block(blk, 'dv_advance', 'xbsIndex_r4/Delay', ...
            'Position', [60 ypos+12 100 ypos+42], 'latency', '1', 'en', 'off');
        reuse_block(blk, 'dv_ready', 'xbsIndex_r4/Logical', ...
            'Position', [120 ypos-12 155 ypos+24], ...
            'logical_function', 'AND', 'inputs', '2', 'latency', '0');
        add_line(blk, 'dv_in/1', 'dv_filled/1');
        add_line(blk, 'dv_in/1', 'dv_filled/2');
        add_line(blk, 'dv_in/1', 'dv_advance/1');
        add_line(blk, 'dv_filled/1', 'dv_ready/1');
        add_line(blk, 'dv_advance/1', 'dv_ready/2');
        convert_valid = 'dv_ready/1';
    end

    reuse_block(blk, 'dv_delay', 'xbsIndex_r4/Delay', ...
        'Position', [175 ypos-8 215 ypos+32], ...
        'latency', num2str(conv_latency), 'en', 'off');
    add_line(blk, convert_valid, 'dv_delay/1');
end

% data bus in
if bus_input,
    reuse_block(blk, 'dbus_in', 'built-in/inport', ...
        'Position', [0 100 30 116], 'Port', num2str(data_port_start));
%     reuse_block(blk, 'dbus_goto', 'built-in/goto', ...
%             'GotoTag', 'dbus_in', 'showname', showname, ...
%             'Position', [60, 100, 60+sizex_goto, 100+sizey_goto]);
%     add_line(blk, 'dbus_in/1', 'dbus_goto/1');
else
    for ctr = 1:n_inputs,
        port_start = data_port_start + ((ctr-1)*2);
        reuse_block(blk, ['real',num2str(ctr)], 'built-in/inport', ...
            'Position', [0 90*ctr 30 90*ctr+15], 'Port', num2str(port_start));
        reuse_block(blk, ['imag',num2str(ctr)], 'built-in/inport', ...
            'Position', [0 90*ctr+45 30 90*ctr+60], 'Port', num2str(port_start+1));
    end
end

% if we have only one input stream, then first stage of adders
% after multipliers are these adder_trees (otherwise inside cols)
if n_inputs == 1,
  first_stage_hdl_external = absorb_adders;  
else
  first_stage_hdl_external = 'off';
end

reuse_block(blk, 'real_sum', 'casper_library_misc/adder_tree', ...
    'Position', [200*num_fir_col+400 300 200*num_fir_col+460 num_fir_col*10+350], ...
    'n_inputs',num2str(num_fir_col),'csp_latency',num2str(add_latency), ...
    'dvalid_en', dvalid_en, ... 
    'adder_imp', adder_imp, 'first_stage_hdl', first_stage_hdl_external);
reuse_block(blk, 'imag_sum', 'casper_library_misc/adder_tree', ...
    'Position', [200*num_fir_col+400 num_fir_col*10+400 200*num_fir_col+460 num_fir_col*20+450], ...
    'n_inputs',num2str(num_fir_col),'csp_latency',num2str(add_latency), ...
    'dvalid_en', dvalid_en, ... 
    'adder_imp', adder_imp, 'first_stage_hdl', first_stage_hdl_external);

% the tap columns
for ctr = 1:num_fir_col,
    blk_name = [fir_col_type, num2str(ctr)];
    prev_blk_name = [fir_col_type, num2str(ctr-1)];
    
    symmet_str = 'off';
    async_str = 'off';
    binput_str = 'off';
    if coeff_sym,
        symmet_str = 'on';
    end
    if async_ops,
        async_str = 'on';
    end
    if bus_input,
        binput_str = 'on';
    end
    reuse_block(blk, blk_name, ['casper_library_downconverter/', fir_col_type], ...
        'Position', [200*ctr+200 50 200*ctr+300 250], 'n_inputs', num2str(n_inputs),...
        'coeff', fir_coeff_string(coeff(ctr*n_inputs:-1:(ctr-1)*n_inputs+1)),...
        'mult_latency', num2str(mult_latency), 'add_latency', num2str(add_latency), ...
        'coeff_bit_width', num2str(coeff_bit_width), 'coeff_bin_pt', num2str(coeff_bin_pt), ...
        'adder_imp', adder_imp, 'first_stage_hdl', absorb_adders, ...
        'async', async_str, 'dbl', symmet_str, 'bus_input', binput_str, ...
        'input_width', num2str(input_width), 'input_bp', num2str(input_bp), 'input_type', input_type);
    % Unchanged mask values can skip the column callback on a cache upgrade.
    % Recheck its drawing before wiring the numbered data and DV ports.
    fir_col_async_init([blk, '/', blk_name]);
    sum_port = num2str(ctr+1+double(async_ops));
    if bus_input,
        if ctr == 1,
            add_line(blk, 'dbus_in/1', [blk_name, '/1']);
        else
            add_line(blk, [prev_blk_name, '/1'], [blk_name, '/1']);
        end
        if coeff_sym,
            add_line(blk, [blk_name, '/3'], ['real_sum/', sum_port]);
            add_line(blk, [blk_name, '/4'], ['imag_sum/', sum_port]);
        else
            add_line(blk, [blk_name, '/2'], ['real_sum/', sum_port]);
            add_line(blk, [blk_name, '/3'], ['imag_sum/', sum_port]);
        end
        if async_ops,
            if coeff_sym,
                add_line(blk, 'dv_in/1', [blk_name, '/3']);
            else
                add_line(blk, 'dv_in/1', [blk_name, '/2']);
            end
        end
    else
        if ctr == 1,
            for ctr2 = 1:n_inputs,
                add_line(blk, ['real', num2str(ctr2), '/1'], [blk_name, '/', num2str(2*ctr2-1)]);
                add_line(blk, ['imag', num2str(ctr2), '/1'], [blk_name, '/', num2str(2*ctr2)]);
            end
        else
            for ctr2 = 1:n_inputs,
                add_line(blk, [prev_blk_name, '/', num2str(ctr2*2-1)], [blk_name, '/', num2str(ctr2*2-1)]);
                add_line(blk, [prev_blk_name, '/', num2str(ctr2*2)],   [blk_name, '/', num2str(ctr2*2)]);
            end
        end
        
        if async_ops,
            if coeff_sym,
                add_line(blk, [blk_name, '/', num2str(n_inputs*4+1)], ['real_sum/', num2str(ctr+2)]);
                add_line(blk, [blk_name, '/', num2str(n_inputs*4+2)], ['imag_sum/', num2str(ctr+2)]);
            else
                add_line(blk, [blk_name, '/', num2str(n_inputs*2+1)], ['real_sum/', num2str(ctr+2)]);
                add_line(blk, [blk_name, '/', num2str(n_inputs*2+2)], ['imag_sum/', num2str(ctr+2)]);
            end
        else
            if coeff_sym,
                add_line(blk, [blk_name, '/', num2str(n_inputs*4+1)], ['real_sum/', num2str(ctr+1)]);
                add_line(blk, [blk_name, '/', num2str(n_inputs*4+2)], ['imag_sum/', num2str(ctr+1)]);
            else
                add_line(blk, [blk_name, '/', num2str(n_inputs*2+1)], ['real_sum/', num2str(ctr+1)]);
                add_line(blk, [blk_name, '/', num2str(n_inputs*2+2)], ['imag_sum/', num2str(ctr+1)]);
            end
        end
        if async_ops,
            if coeff_sym,
                add_line(blk, 'dv_in/1', [blk_name, '/', num2str(n_inputs*4+1)]);
            else
                add_line(blk, 'dv_in/1', [blk_name, '/', num2str(n_inputs*2+1)]);
            end
        end
    end
end

reuse_block(blk, 'shift1', 'xbsIndex_r4/Shift', ...
    'shift_dir', 'Left', 'shift_bits', num2str(lshift), ...
    'Position', [200*num_fir_col+500 300 200*num_fir_col+530 315]);
reuse_block(blk, 'shift2', 'xbsIndex_r4/Shift', ...
    'shift_dir', 'Left', 'shift_bits', num2str(lshift), ...
    'Position', [200*num_fir_col+500 500 200*num_fir_col+530 515]);


% The sign extension fits exactly for -2^k <= x < 2^k. Compare the
% shifted values directly so both scalar and packed input types propagate.
limit_exp = output_width - output_bp - 1;
bounds = {'overflow_min', 'overflow_limit'};
limit_bp = max(0, -limit_exp);
unit_type = 'Signed (2''s comp)';
units = {'-1', '1'};
x = 200*num_fir_col;
if limit_exp > 0
    % Concatenate k zero bits after the two-bit codes for -1 and +1.
    unit_type = 'Unsigned';
    units = {'3', '1'};
    reuse_block(blk, 'overflow_zeros', 'xbsIndex_r4/Constant', ...
        'const', '0', 'arith_type', 'Unsigned', 'gui_display_data_type', 'Fixed-point', ...
        'n_bits', num2str(limit_exp), 'bin_pt', '0', 'Position', [x+380 655 x+425 675]);
end
for idx = 1:2
    y = 555+40*idx;
    unit = [bounds{idx}, '_unit'];
    reuse_block(blk, unit, 'xbsIndex_r4/Constant', ...
        'const', units{idx}, 'arith_type', unit_type, 'gui_display_data_type', 'Fixed-point', ...
        'n_bits', num2str(max(2, limit_bp)), 'bin_pt', '0', 'Position', [x+380 y x+425 y+16]);
    bits = unit;
    if limit_exp > 0
        bits = [bounds{idx}, '_bits'];
        reuse_block(blk, bits, 'xbsIndex_r4/Concat', 'num_inputs', '2', ...
            'Position', [x+440 y x+475 y+24]);
        add_line(blk, [unit, '/1'], [bits, '/1']);
        add_line(blk, 'overflow_zeros/1', [bits, '/2']);
    end
    % For k <= 0 the stored codes are already signed +/-1. Setting their
    % binary point gives the exact fractional bounds without underflow.
    limit = [bounds{idx}, '_signed'];
    reuse_block(blk, limit, 'xbsIndex_r4/Reinterpret', ...
        'force_arith_type', 'on', 'arith_type', 'Signed  (2''s comp)', ...
        'force_bin_pt', 'on', 'bin_pt', num2str(limit_bp), 'Position', [x+490 y x+535 y+24]);
    add_line(blk, [bits, '/1'], [limit, '/1']);
end

reuse_block(blk, 'or_reduce', 'xbsIndex_r4/Logical', ...
    'logical_function', 'OR', 'inputs', '4', 'latency', '0', ...
    'Position', [200*num_fir_col+620 485 200*num_fir_col+650 590]);

compare_modes = {'a>b', 'a<=b'};
for idx = 1:2
    shift_name = ['shift', num2str(idx)];
    % Saved convert1/convert2 children may still be convert_of subsystems.
    convert_name = ['quantize', num2str(idx)];
    row = 100+200*idx;
    reuse_block(blk, convert_name, 'xbsIndex_r4/Convert', ...
        'n_bits', num2str(output_width), 'bin_pt', num2str(output_bp), ...
        'arith_type', 'Signed  (2''s comp)', 'quantization', quantization, ...
        'overflow', 'Wrap', 'latency', num2str(conv_latency), 'pipeline', 'on', ...
        'Position', [200*num_fir_col+560 row 200*num_fir_col+590 row+15]);
    add_line(blk, [shift_name, '/1'], [convert_name, '/1']);
    for side = 1:2
        cmp = [bounds{side}, num2str(idx)];
        reuse_block(blk, cmp, 'xbsIndex_r4/Relational', ...
            'mode', compare_modes{side}, 'latency', num2str(conv_latency), ...
            'Position', [200*num_fir_col+560 row+20*side 200*num_fir_col+590 row+20*side+15]);
        add_line(blk, [bounds{side}, '_signed/1'], [cmp, '/1']);
        add_line(blk, [shift_name, '/1'], [cmp, '/2']);
        add_line(blk, [cmp, '/1'], ['or_reduce/', num2str(2*(idx-1)+side)]);
    end
end

reuse_block(blk, 'ri_to_c', 'casper_library_misc/ri_to_c', ...
    'Position', [200*num_fir_col+620 400 200*num_fir_col+650 430]);

reuse_block(blk, 'sync_out', 'built-in/outport', ...
    'Position', [200*num_fir_col+680 250 200*num_fir_col+710 265], 'Port', '1');
reuse_block(blk, 'dout', 'built-in/outport', ...
    'Position', [200*num_fir_col+680 400 200*num_fir_col+710 415], 'Port', '2');
% Overflow keeps port 3 for new blocks and synchronous instances.
control_names = {'of_out'};
control_positions = {[200*num_fir_col+680 510 200*num_fir_col+710 525]};
if async_ops
    control_names{2} = 'dv_out';
    control_positions{2} = [235 ypos 265 ypos+16];
    if valid_first
        control_names = control_names([2 1]);
        control_positions = control_positions([2 1]);
    end
elseif dv_out ~= -1
    delete_block(dv_out);
end
for idx = 1:length(control_names)
    reuse_block(blk, control_names{idx}, 'built-in/outport', ...
        'Position', control_positions{idx}, 'Port', num2str(idx+2));
end
if async_ops
    add_line(blk, 'dv_delay/1', 'dv_out/1');
end

add_line(blk, 'real_sum/2',     'shift1/1');
add_line(blk, 'imag_sum/2',     'shift2/1');
add_line(blk, 'quantize1/1',     'ri_to_c/1');
add_line(blk, 'quantize2/1',     'ri_to_c/2');
add_line(blk, 'or_reduce/1',     'of_out/1');

add_line(blk, 'ri_to_c/1',      'dout/1');
% The sum trees advance their markers with the data. Release a held marker
% only with its advancing result, then clock it through the conversion delay.
tree_sync_port = num2str(1 + double(async_ops));
add_line(blk, tap_sync, ['real_sum/', tree_sync_port]);
add_line(blk, tap_sync, ['imag_sum/', tree_sync_port]);
convert_sync = 'real_sum/1';
if async_ops
    add_line(blk, 'dv_in/1', 'real_sum/1');
    add_line(blk, 'dv_in/1', 'imag_sum/1');
    reuse_block(blk, 'sync_ready', 'xbsIndex_r4/Logical', ...
        'Position', [200*num_fir_col+480 235 200*num_fir_col+510 270], ...
        'logical_function', 'AND', 'inputs', '2', 'latency', '0');
    add_line(blk, convert_sync, 'sync_ready/1');
    add_line(blk, convert_valid, 'sync_ready/2');
    convert_sync = 'sync_ready/1';
end
reuse_block(blk, 'sync_convert', 'xbsIndex_r4/Delay', ...
    'Position', [200*num_fir_col+560 235 200*num_fir_col+600 270], ...
    'latency', num2str(conv_latency), 'en', 'off');
add_line(blk, convert_sync, 'sync_convert/1');
add_line(blk, 'sync_convert/1', 'sync_out/1');

% backward links for symmetric coefficients
if coeff_sym,
    if bus_input,
        for ctr = 2:num_fir_col,
            blk_name = [fir_col_type, num2str(ctr)];
            prev_blk_name = [fir_col_type, num2str(ctr-1)];
            add_line(blk, [blk_name, '/2'], [prev_blk_name, '/2']);
        end
        % and the last one feeds back to itself
        blk_name = [fir_col_type, num2str(num_fir_col)];
        add_line(blk, [blk_name, '/1'], [blk_name, '/2']);
    else
        for ctr = 1:num_fir_col,
            if ctr ~= 1
                blk_name = [fir_col_type,num2str(ctr)];
                prev_blk_name = [fir_col_type,num2str(ctr-1)];
                for ctr2=1:n_inputs,
                    add_line(blk, [blk_name,'/', num2str(2*n_inputs+ctr2*2-1)], [prev_blk_name, '/', num2str(2*n_inputs+ctr2*2-1)]);
                    add_line(blk, [blk_name,'/', num2str(2*n_inputs+ctr2*2)],   [prev_blk_name, '/', num2str(2*n_inputs+ctr2*2)]);
                end
            end
        end
        for ctr = 1:n_inputs,
            blk_name = [fir_col_type, num2str(num_fir_col)];
            add_line(blk,[blk_name, '/', num2str(ctr*2-1)], [blk_name, '/', num2str(2*n_inputs+ctr*2-1)]);
            add_line(blk,[blk_name, '/', num2str(ctr*2)],   [blk_name, '/', num2str(2*n_inputs+ctr*2)]);
        end
    end
end

if debug_fullscale_output,
    portnum = 4 + double(async_ops);
    reuse_block(blk, 'real_fs', 'built-in/outport', ...
        'Position', [200*num_fir_col+680 370 200*num_fir_col+710 385], 'Port', num2str(portnum));
    reuse_block(blk, 'imag_fs', 'built-in/outport', ...
        'Position', [200*num_fir_col+680 430 200*num_fir_col+710 445], 'Port', num2str(portnum+1));
    add_line(blk,'real_sum/2','real_fs/1');
    add_line(blk,'imag_sum/2','imag_fs/1');
end

% When finished drawing blocks and lines, remove all unused blocks.
clean_blocks(blk);

% Set attribute format string (block annotation)
annotation=sprintf('%d taps\n%d_%d r/i', length(coeff), output_width, output_bp);
set_param(blk,'AttributesFormatString',annotation);

save_state(blk, state_args{:});

clog('exiting dec_fir_async_init', 'trace');
