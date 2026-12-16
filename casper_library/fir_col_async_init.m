% fir_col_init(blk, varargin)
%
% blk = The block to initialize.
% varargin = {'varname', 'value', ...} pairs
%
% Valid varnames for this block are:
% n_inputs = The number of parallel input samples.
% coeff = The FIR coefficients, top-to-bottom.
% add_latency = The latency of adders.
% mult_latency = The latency of multipliers.
% coeff_bit_width = The number of bits used for coefficients
% coeff_bin_pt = The number of fractional bits in the coefficients
% first_stage_hdl = Whether to implement the first stage in adder trees
%   as behavioral HDL so that adders are absorbed into DSP slices used for
%   multipliers where this is possible.
% adder_imp = adder implementation (Fabric, behavioral HDL, DSP48)

%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%
%                                                                             %
%   Center for Astronomy Signal Processing and Electronics Research           %
%   http://seti.ssl.berkeley.edu/casper/                                      %
%   Copyright (C) 2006 David MacMahon, Aaron Parsons                          %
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

function fir_col_async_init(blk)
clog('entering fir_col_async_init', 'trace');

showname = 'on';
sizey_goto = 15;

varargin = make_varargin(blk);

% declare any default values for arguments you might like.
defaults = {'n_inputs', 0, 'coeff', 0.1, 'add_latency', 2, ...
    'mult_latency', 3, 'coeff_bit_width', 25, 'coeff_bin_pt', 24, ...
    'first_stage_hdl', 'off', 'adder_imp', 'Fabric', 'async', 'off', ...
    'bus_input', 'off', 'dbl', 'off', 'input_width', 16, ...
    'input_bp', 0, 'input_type', 'Unsigned'};

check_mask_type(blk, 'fir_col_async');

n_inputs = get_var('n_inputs', 'defaults', defaults, varargin{:});
validateattributes(n_inputs, {'numeric', 'logical'}, {'scalar', 'real', 'finite', 'integer', 'nonnegative'}, ...
    mfilename, 'n_inputs');
n_inputs = double(n_inputs);
coeff =             get_var('coeff', 'defaults', defaults, varargin{:});
add_latency =       get_var('add_latency', 'defaults', defaults, varargin{:});
mult_latency =      get_var('mult_latency', 'defaults', defaults, varargin{:});
coeff_bit_width =   get_var('coeff_bit_width', 'defaults', defaults, varargin{:});
coeff_bin_pt =      get_var('coeff_bin_pt', 'defaults', defaults, varargin{:});
first_stage_hdl =   get_var('first_stage_hdl', 'defaults', defaults, varargin{:});
adder_imp =         get_var('adder_imp', 'defaults', defaults, varargin{:});
async_ops =         strcmp('on', get_var('async', 'defaults', defaults, varargin{:}));
bus_input =         strcmp('on', get_var('bus_input', 'defaults', defaults, varargin{:}));
double_blk =        strcmp('on', get_var('dbl', 'defaults', defaults, varargin{:}));

if n_inputs ~= 0
    validateattributes(coeff_bit_width, {'numeric', 'logical'}, {'scalar', 'real', 'finite', 'integer', 'positive'}, ...
        mfilename, 'coeff_bit_width');
    validateattributes(coeff, {'numeric', 'logical'}, {'real', 'vector', 'nonempty', 'numel', n_inputs}, ...
        mfilename, 'coeff');
    fir_coeff_words(coeff, coeff_bit_width, coeff_bin_pt);
end
[match, state_args] = fir_same_state(blk, coeff, n_inputs ~= 0, ...
    'defaults', defaults, 'fir_draw_version', 5, varargin{:});
if match, return, end
munge_block(blk, varargin{:});

% default library state
if n_inputs == 0,
    clog('fir_col_async_init no inputs', 'trace');
    delete_lines(blk);
    clean_blocks(blk);
    save_state(blk, state_args{:});
    clog('exiting fir_col_async_init', 'trace');
    return;
end

% async_ops = false;
% bus_input = false;
% double_blk = false;

% hand off to the double script if this is a doubled-up FIR
if double_blk,
    fir_dbl_col_async_init(blk, varargin{:});
else
    if bus_input,
        input_width = get_var('input_width','defaults', defaults, varargin{:});
        input_bp = get_var('input_bp','defaults', defaults, varargin{:});
        input_type = get_var('input_type','defaults', defaults, varargin{:});
        if strcmp(input_type, 'Signed'),
            input_type_num = 1;
        else
            input_type_num = 0;
        end
    end

    delete_lines(blk);

    fir_column_inputs(blk, n_inputs, bus_input, double_blk, async_ops);
    if bus_input,
        reuse_block(blk, 'inbus', 'casper_library_flow_control/bus_expand', 'Position', [80 30 150 30+(n_inputs*sizey_goto*3)]);
        set_param([blk, '/inbus'], ...
            'mode', 'divisions of equal size', ...
            'outputNum', num2str(2*n_inputs), ...
            'outputWidth', num2str(input_width), ...
            'outputBinaryPt', num2str(input_bp), ...
            'outputArithmeticType', num2str(input_type_num), ...
            'show_format', 'off', ...
            'outputToWorkspace', 'off');
        add_line(blk, 'dbus_in/1', 'inbus/1');
    end
    if async_ops,
        reuse_block(blk, 'dv_in', 'built-in/goto', ...
            'GotoTag', 'dv_in', 'showname', showname, ...
            'Position', [50 0 120 16]);
        add_line(blk, 'dv/1', 'dv_in/1');
    end

    % tap blocks
    for ctr = 1 : n_inputs,
        ctrstr = num2str(ctr);
        blkname = ['fir_tap', ctrstr];
        full_blkname = [blk, '/', blkname];
        tap_ypos = ctr*160 - 160;
        reuse_block(blk, blkname, 'casper_library_downconverter/fir_tap_async', ...
            'Position', [400 tap_ypos 470 tap_ypos+120], ...
            'add_latency', num2str(add_latency), ...
            'mult_latency', num2str(mult_latency), ...
            'factor', fir_coeff_string(coeff(ctr)), ...
            'coeff_bit_width', num2str(coeff_bit_width), ...
            'coeff_bin_pt', num2str(coeff_bin_pt), 'dbl', 'off');
        if async_ops,
            set_param(full_blkname, 'async', 'on');
        else
            set_param(full_blkname, 'async', 'off');
        end
        % connection to inputs
        if async_ops,
            reuse_block(blk, ['dv_in', ctrstr], 'built-in/from', 'GotoTag', 'dv_in', 'showname', showname, 'Position', [280 tap_ypos+104 360 tap_ypos+120]);
            add_line(blk, ['dv_in', ctrstr, '/1'], [blkname, '/3']);
        end
        if bus_input,
            pos = ((ctr-1)*2)+1;
            add_line(blk, ['inbus/', num2str(pos+0)], [blkname, '/1']);
            add_line(blk, ['inbus/', num2str(pos+1)], [blkname, '/2']);
        else
            add_line(blk, ['real', ctrstr, '/1'], [blkname, '/1']);
            add_line(blk, ['imag', ctrstr, '/1'], [blkname, '/2']);
        end
    end

    % output ports
    if bus_input,
        reuse_block(blk, 'outbus', 'casper_library_flow_control/bus_create', ...
            'inputNum', num2str(n_inputs*2), ...
            'Position', [600 30 650 30+(n_inputs*sizey_goto*3)]);
        reuse_block(blk, 'dbus_out', 'built-in/outport', 'Position', [700 30 730 46], 'Port', '1');
        add_line(blk, 'outbus/1', 'dbus_out/1');
    end
    for ctr = 1 : n_inputs,
        ctrstr = num2str(ctr);
        tapname = ['fir_tap', ctrstr];
        tap_ypos = ctr*160 - 160;
        if bus_input,
            pos = ((ctr-1)*2)+1;
            add_line(blk, [tapname, '/1'], ['outbus/', num2str(pos+0)]);
            add_line(blk, [tapname, '/2'], ['outbus/', num2str(pos+1)]);
        else
            reuse_block(blk, ['real_out',ctrstr], 'built-in/outport', 'Position', [550 tap_ypos    580 tap_ypos+16], 'Port', num2str(2*ctr-1));
            reuse_block(blk, ['imag_out',ctrstr], 'built-in/outport', 'Position', [550 tap_ypos+30 580 tap_ypos+46], 'Port', num2str(2*ctr));
            add_line(blk, [tapname, '/1'], ['real_out', ctrstr, '/1']);
            add_line(blk, [tapname, '/2'], ['imag_out', ctrstr, '/1']);
        end
    end

    % the output sum blocks
    if bus_input,
        reuse_block(blk, 'real_sum', 'built-in/outport', 'Position', [900 100+20*n_inputs 930 116+20*n_inputs], 'Port', '2');
        reuse_block(blk, 'imag_sum', 'built-in/outport', 'Position', [900 200+20*n_inputs 930 216+20*n_inputs], 'Port', '3');
    else
        reuse_block(blk, 'real_sum', 'built-in/outport', 'Position', [900 100+20*n_inputs 930 116+20*n_inputs], 'Port', num2str(n_inputs*2+1));
        reuse_block(blk, 'imag_sum', 'built-in/outport', 'Position', [900 200+20*n_inputs 930 216+20*n_inputs], 'Port', num2str(n_inputs*2+2));
    end

    % the adder trees
    if n_inputs > 1,
        dvalid_en = 'off';
        if async_ops
            dvalid_en = 'on';
        end
        sync_port = num2str(1 + double(async_ops));
        try
            get_param([blk,'/','adder_tree1'],'csp_latency');
        catch ME
            try
                update_casper_block([blk,'/','adder_tree1'])
                disp([ME.identifier,' ','Old 2016b adder_tree block, upgrading to new toolflow'])
            catch ME
            end
        end
        
        try
            get_param([blk,'/','adder_tree2'],'csp_latency');
        catch ME
            try
                update_casper_block([blk,'/','adder_tree2'])
                disp([ME.identifier,' ','Old 2016b adder_tree block, upgrading to new toolflow'])
            catch ME
            end
        end
        
        
        reuse_block(blk, 'adder_tree1', 'casper_library_misc/adder_tree', ...
            'Position', [800 100 850 100+20*n_inputs], 'n_inputs', num2str(n_inputs),...
            'dvalid_en', dvalid_en, 'csp_latency', num2str(add_latency), 'first_stage_hdl', first_stage_hdl, 'adder_imp', adder_imp);
        reuse_block(blk, 'adder_tree2', 'casper_library_misc/adder_tree', ...
            'Position', [800 200+20*n_inputs 850 200+20*n_inputs+20*n_inputs], 'n_inputs', num2str(n_inputs),...
            'dvalid_en', dvalid_en, 'csp_latency', num2str(add_latency), 'first_stage_hdl', first_stage_hdl, 'adder_imp', adder_imp);
        reuse_block(blk, 'c1', 'xbsIndex_r4/Constant', ...
            'gui_display_data_type', 'Fixed-point', 'arith_type', 'Unsigned', ...
            'const', '1', 'n_bits', '1', 'bin_pt', '0', ...
            'explicit_period', 'on', 'Position', [750 100 780 110]);
        reuse_block(blk, 'c2', 'xbsIndex_r4/Constant', ...
            'gui_display_data_type', 'Fixed-point', 'arith_type', 'Unsigned', ...
            'const', '1', 'n_bits', '1', 'bin_pt', '0', ...
            'explicit_period', 'on', 'Position', [750 200+20*n_inputs 780 210+20*n_inputs]);
        reuse_block(blk, 'term1','built-in/Terminator', 'Position', [1000 100 1015 115]);	
        add_line(blk, 'adder_tree1/1', 'term1/1');
        reuse_block(blk, 'term2','built-in/Terminator', 'Position', [1000 200+20*n_inputs 1015 215+20*n_inputs]);	
        add_line(blk, 'adder_tree2/1', 'term2/1');
        if async_ops
            add_line(blk, 'dv/1', 'adder_tree1/1');
            add_line(blk, 'dv/1', 'adder_tree2/1');
        end
        add_line(blk, 'c1/1', ['adder_tree1/', sync_port]);
        add_line(blk, 'c2/1', ['adder_tree2/', sync_port]);
        add_line(blk,'adder_tree1/2','real_sum/1');
        add_line(blk,'adder_tree2/2','imag_sum/1');
        for ctr=1:n_inputs,
            add_line(blk, ['fir_tap', num2str(ctr), '/3'], ['adder_tree1/', num2str(ctr+1+double(async_ops))]);
            add_line(blk, ['fir_tap', num2str(ctr), '/4'], ['adder_tree2/', num2str(ctr+1+double(async_ops))]);
        end
    else
        add_line(blk, 'fir_tap1/3', 'real_sum/1');
        add_line(blk, 'fir_tap1/4', 'imag_sum/1');
    end
end

% When finished drawing blocks and lines, remove all unused blocks.
clean_blocks(blk);

save_state(blk, state_args{:});

clog('exiting fir_col_async_init', 'trace');
