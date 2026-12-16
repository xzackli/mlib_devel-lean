%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%
%                                                                             %
%   Center for Astronomy Signal Processing and Electronics Research           %
%   http://seti.ssl.berkeley.edu/casper/                                      %
%   Copyright (C) 2007 Terry Filiba, Aaron Parsons                            %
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

function pfb_fir_init(blk, varargin)
% Initialize and configure the Polyphase Filter Bank.
%
% pfb_fir_init(blk, varargin)
%
% blk = The block to configure.
% varargin = {'varname', 'value', ...} pairs
% 
% Valid varnames for this block are:
% PFBSize = The size of the PFB
% TotalTaps = Total number of taps in the PFB
% WindowType = The type of windowing function to use.
% n_inputs = The number of parallel inputs
% MakeBiplex = Double up the PFB to feed a biplex FFT
% BitWidthIn = Input Bitwidth
% BitWidthOut = Output Bitwidth (0 == as needed)
% CoeffBitWidth = Bitwidth of Coefficients.
% CoeffDistMem = Implement coefficients in distributed memory
% add_latency = Latency through each adder.
% mult_latency = Latency through each multiplier
% bram_latency = Latency through each BRAM.
% quantization = 'Truncate', 'Round  (unbiased: +/- Inf)', or 'Round
% (unbiased: Even Values)'
% fwidth = Scaling of the width of each PFB channel
% coeffs_share = Both polarizations will share coefficients.

clog('entering pfb_fir_init','trace');

% Declare any default values for arguments you might like.
defaults = {'PFBSize', 5, 'TotalTaps', 2, ...
    'WindowType', 'hamming', 'n_inputs', 1, 'MakeBiplex', 'off', ...
    'BitWidthIn', 8, 'BitWidthOut', 0, 'CoeffBitWidth', 18, ...
    'CoeffDistMem', 'off', 'add_latency', 1, 'mult_latency', 2, ...
    'bram_latency', 2, 'fan_latency', 1, ...
    'quantization', 'Round  (unbiased: +/- Inf)', ...
    'fwidth', 1, 'mult_spec', [2 2], ...
    'coeffs_share', 'off', 'coeffs_fold', 'off', 'block_version', 4};

TotalTaps = double(get_var('TotalTaps', 'defaults', defaults, varargin{:}));
WindowType = get_var('WindowType', 'defaults', defaults, varargin{:});
custom_window = TotalTaps > 0 && strcmp(WindowType, 'userwindow');
if ~custom_window && same_state(blk, 'defaults', defaults, varargin{:}), return, end
clog('pfb_fir_init post same_state','trace');
check_mask_type(blk, 'pfb_fir');
munge_block(blk, varargin{:});

PFBSize = double(get_var('PFBSize', 'defaults', defaults, varargin{:}));
n_inputs = double(get_var('n_inputs', 'defaults', defaults, varargin{:}));
MakeBiplex = get_var('MakeBiplex', 'defaults', defaults, varargin{:});
BitWidthIn = double(get_var('BitWidthIn', 'defaults', defaults, varargin{:}));
BitWidthOut = double(get_var('BitWidthOut', 'defaults', defaults, varargin{:}));
CoeffBitWidth = double(get_var('CoeffBitWidth', 'defaults', defaults, varargin{:}));
CoeffDistMem = get_var('CoeffDistMem', 'defaults', defaults, varargin{:});
add_latency = double(get_var('add_latency', 'defaults', defaults, varargin{:}));
mult_latency = double(get_var('mult_latency', 'defaults', defaults, varargin{:}));
fan_latency = double(get_var('fan_latency', 'defaults', defaults, varargin{:}));
bram_latency = get_var('bram_latency', 'defaults', defaults, varargin{:});
quantization = get_var('quantization', 'defaults', defaults, varargin{:});
fwidth = get_var('fwidth', 'defaults', defaults, varargin{:});
mult_spec = double(get_var('mult_spec', 'defaults', defaults, varargin{:}));
coeffs_share = get_var('coeffs_share', 'defaults', defaults, varargin{:});

% Keep the empty configuration clear of coefficient and adder calculations.
if TotalTaps == 0
    delete_lines(blk);
    clean_blocks(blk);
    set_param(blk, 'AttributesFormatString', '');
    save_state(blk, 'defaults', defaults, varargin{:});
    return;
end

% Apply all delay dimensions together, including when reusing a first tap.
% These edits also take precedence over the typed parent arguments during propagation.
first_tap_dims = {'PFBSize', tostring(PFBSize), 'n_inputs', tostring(n_inputs)};
% Tap masks index packed products relative to the MSB. Their VMC Mult
% and Delay blocks also evaluate mult_latency directly as a double.
tap_args = {'TotalTaps', TotalTaps, 'BitWidthIn', BitWidthIn, ...
            'CoeffBitWidth', CoeffBitWidth, 'mult_latency', mult_latency, 'defaults', defaults};

% check the multiplier specifications first off
tap_multipliers = multiplier_specification(mult_spec, TotalTaps, blk);

% share coeffs in a 2-pol setup?
pols = 1;
share_coefficients = false;
if strcmp(MakeBiplex, 'on'),
    pols = 2;
    if strcmp(coeffs_share, 'on')
        share_coefficients = true;
    end
end

% Compute the maximum gain through all of the 2^PFBSize sub-filters.  This is
% used to determine how much bit growth is really needed.  The maximum gain of
% each filter is the sum of the absolute values of its coefficients.  The
% maximum of these gains sets the upper bound on bit growth through the
% pfb_fir.  The products, partial sums, and final sum throughout the pfb_fir
% (including the adder tree) need not accomodate any more bit growth than the
% absolute maximum gain requires, provided that any "overflow" is ignored (i.e.
% set to "Wrap").  This works thanks to the wonders of modulo math.  Note that
% the "gain" for typical signals will be different (less) than the absolute
% maximum gain of each filter.  For Gaussian noise, the gain of a filter is the
% square root of the sum of the squares of the coefficients (aka
% root-sum-squares or RSS).

% Get all coefficients of the pfb_fir in one vector (by passing -1 for a)
all_coeffs = pfb_coeff_gen_calc(PFBSize, TotalTaps, WindowType, n_inputs, 0, fwidth, -1, false);
% Rearrange into matrix with 2^PFBSize rows and TotalTaps columns.
% Each row contains coefficients for one sub-filter.
all_filters = reshape(all_coeffs, 2^PFBSize, TotalTaps);
% Compute max gain
% NB: sum rows, not columns!
max_gain = max(sum(abs(all_filters), 2));
% Compute bit growth (make sure it is non-negative)
bit_growth = max(0, nextpow2(max_gain));
% Compute adder output width and binary point.  We know that the adders in the
% adder tree need to have (bit_growth+1) non-fractional bits to accommodate the
% maximum gain.  The products from the taps will have
% (BitWidthIn+CoeffBitWidth-2) fractional bits.  We will preserve them through
% the adder tree.
adder_bin_pt_out = BitWidthIn + CoeffBitWidth - 2;
adder_n_bits_out = bit_growth + 1 + adder_bin_pt_out;

% If BitWidthOut is 0, set it to accomodate bit growth in the
% non-fractional part and full-precision of the fractional part.
if BitWidthOut == 0
    BitWidthOut = adder_n_bits_out;
end

% Scaling changes the source binary point seen by the output converters.
conv_quant = quantization;
if BitWidthOut-1 >= adder_bin_pt_out+bit_growth
    conv_quant = 'Truncate';
end

% Keep the automatic-width request in the parent and pass one resolved pair.
last_tap_args = varargin;
width_pair = find(strcmp(last_tap_args(1:2:end), 'BitWidthOut'), 1);
if isempty(width_pair)
    last_tap_args = [last_tap_args, {'BitWidthOut', BitWidthOut}];
else
    last_tap_args{2*width_pair} = BitWidthOut;
end

delete_lines(blk);

% Add ports
clog('adding inports and outports', 'pfb_fir_init_debug');
portnum = 1;
reuse_block(blk, 'sync', 'built-in/inport', ...
    'Position', [0 50*portnum 30 50*portnum+15], 'Port', num2str(portnum));
reuse_block(blk, 'sync_out', 'built-in/outport', ...
    'Position', [150*(TotalTaps+2) 50*portnum 150*(TotalTaps+2)+30 50*portnum+15], 'Port', num2str(portnum));
for p=1:pols,
    for n=1:2^n_inputs,
        portnum = portnum + 1; % Skip one to allow sync & sync_out to be 1
        in_name = ['pol',num2str(p),'_in',num2str(n)];
        out_name = ['pol',num2str(p),'_out',num2str(n)];
        reuse_block(blk, in_name, 'built-in/inport', ...
            'Position', [0 50*portnum 30 50*portnum+15], 'Port', num2str(portnum));
        reuse_block(blk, out_name, 'built-in/outport', ...
            'Position', [150*(TotalTaps+2) 50*portnum 150*(TotalTaps+2)+30 50*portnum+15], 'Port', num2str(portnum));
    end
end

% Add blocks and Lines
portnum = 0;
for p=1:pols,
    for n=1:2^n_inputs,
        portnum = portnum + 1;
        in_name = ['pol',num2str(p),'_in',num2str(n)];
        out_name = ['pol',num2str(p),'_out',num2str(n)];
        
        % add the coefficient generators
        if (p == 2) && (share_coefficients == true)
            blk_name = [in_name,'_delay'];
            reuse_block(blk, blk_name, 'xbsIndex_r4/Delay', ...
                'latency', tostring(double(bram_latency)+1+fan_latency), 'Position', [150 50*portnum 150+100 50*portnum+30]);
            add_line(blk, [in_name,'/1'], [blk_name,'/1']);
        else
            blk_name = [in_name,'_coeffs'];
            if custom_window
                previous = getSimulinkBlockHandle([blk,'/',blk_name]);
                if previous ~= -1
                    delete_block(previous);
                end
            end
            reuse_block(blk, blk_name, 'casper_library_pfbs/pfb_coeff_gen', ...
                'nput', num2str(n-1), 'CoeffDistMem', CoeffDistMem, 'Position', [150 50*portnum 150+100 50*portnum+30]);
            propagate_vars([blk,'/',blk_name], 'defaults', defaults, varargin{:});
            add_line(blk, [in_name,'/1'], [blk_name,'/1']);
            add_line(blk, 'sync/1', [blk_name,'/2']);  
        end

        if p == 2 && share_coefficients
            src_block = [strrep(in_name,'pol2','pol1'),'_coeffs'];
            data_source = [in_name,'_delay/1'];
        else
            src_block = [in_name,'_coeffs'];
            data_source = [src_block,'/1'];
        end

        if TotalTaps == 1
            % Generate only the current I/Q products and their output casts.
            coeff_name = [in_name,'_coeff'];
            split_name = [in_name,'_split'];
            pack_name = [in_name,'_pack'];
            y = 50*portnum;
            reuse_block(blk, coeff_name, 'xbsIndex_r4/Reinterpret', ...
                'force_arith_type', 'on', 'arith_type', 'Signed  (2''s comp)', ...
                'force_bin_pt', 'on', 'bin_pt', tostring(CoeffBitWidth-1), ...
                'Position', [290 y 325 y+16]);
            reuse_block(blk, split_name, 'casper_library_misc/c_to_ri', ...
                'n_bits', tostring(BitWidthIn), 'bin_pt', tostring(BitWidthIn-1), ...
                'Position', [290 y+22 325 y+42]);
            reuse_block(blk, pack_name, 'casper_library_misc/ri_to_c', ...
                'Position', [565 y+8 600 y+39]);
            add_line(blk, [src_block,'/3'], [coeff_name,'/1']);
            add_line(blk, data_source, [split_name,'/1']);
            for k = 1:2
                suffix = num2str(k);
                mult_name = [in_name,'_product',suffix];
                scale_name = [in_name,'_scale',suffix];
                cast_name = [in_name,'_convert',suffix];
                ypos = y+20*(k-1);
                reuse_block(blk, mult_name, 'xbsIndex_r4/Mult', ...
                    'precision', 'Full', 'latency', tostring(mult_latency), 'en', 'off', ...
                    'use_behavioral_HDL', tap_multipliers(1).use_hdl, ...
                    'use_embedded', tap_multipliers(1).use_embedded, ...
                    'Position', [365 ypos 405 ypos+18]);
                reuse_block(blk, scale_name, 'xbsIndex_r4/Scale', ...
                    'scale_factor', tostring(-bit_growth), 'Position', [435 ypos 470 ypos+18]);
                reuse_block(blk, cast_name, 'xbsIndex_r4/Convert', ...
                    'arith_type', 'Signed  (2''s comp)', 'n_bits', tostring(BitWidthOut), ...
                    'bin_pt', tostring(BitWidthOut-1), 'quantization', conv_quant, ...
                    'overflow', 'Wrap', 'latency', tostring(add_latency), 'pipeline', 'on', ...
                    'Position', [495 ypos 535 ypos+18]);
                add_line(blk, [split_name,'/',suffix], [mult_name,'/1']);
                add_line(blk, [coeff_name,'/1'], [mult_name,'/2']);
                add_line(blk, [mult_name,'/1'], [scale_name,'/1']);
                add_line(blk, [scale_name,'/1'], [cast_name,'/1']);
                add_line(blk, [cast_name,'/1'], [pack_name,'/',suffix]);
            end
            add_line(blk, [pack_name,'/1'], [out_name,'/1']);
            if n == 1 && p == 1
                reuse_block(blk, 'singleton_sync', 'xbsIndex_r4/Delay', ...
                    'latency', tostring(mult_latency+add_latency), 'Position', [365 28 405 44]);
                add_line(blk, 'pol1_in1_coeffs/2', 'singleton_sync/1');
                add_line(blk, 'singleton_sync/1', 'sync_out/1');
            end
            continue;
        end

        clog(['adding taps for pol ', num2str(p), ' input ',num2str(n)], 'pfb_fir_init_debug');
        for t = 1:TotalTaps,
            % first tap
            if t==1,
                blk_name = [in_name,'_first_tap'];
                reuse_block(blk, blk_name, 'casper_library_pfbs/first_tap', first_tap_dims{:}, ...
                    'TotalTaps', tostring(TotalTaps), 'CoeffBitWidth', tostring(CoeffBitWidth), ...
                    'BitWidthIn', tostring(BitWidthIn), 'fwidth', tostring(fwidth), ...
                    'mult_latency', tostring(mult_latency), 'bram_latency', tostring(bram_latency), ...
                    'use_hdl', tap_multipliers(t).use_hdl, 'use_embedded', tap_multipliers(t).use_embedded,...
                    'Position', [150*(t+1) 50*portnum 150*(t+1)+100 50*portnum+30]);
                % The first tap only displays the window. Its legacy popup
                % omits custom functions accepted by the coefficient generator.
                tap_path = [blk,'/',blk_name];
                if isfield(get_param(tap_path, 'DialogParameters'), 'WindowType')
                    first_mask = Simulink.Mask.get(tap_path);
                    if ~isempty(first_mask)
                        popup = first_mask.getParameter('WindowType');
                        if ~isempty(popup) && any(strcmp(WindowType, popup.TypeOptions))
                            set_param(tap_path, 'WindowType', WindowType);
                        end
                    end
                end
                add_line(blk, data_source, [blk_name,'/1']);
                add_line(blk, 'pol1_in1_coeffs/2', [blk_name,'/2']);
                add_line(blk, [src_block,'/3'], [blk_name,'/3']);
            % last tap
            elseif t==TotalTaps,
                blk_name = [in_name,'_last_tap'];
                reuse_block(blk, blk_name, 'casper_library_pfbs/last_tap', ...
                    'BitWidthOut', tostring(BitWidthOut), ...
                    'use_hdl', tap_multipliers(t).use_hdl, 'use_embedded', tap_multipliers(t).use_embedded,...
                    'Position', [150*(t+1) 50*portnum 150*(t+1)+100 50*portnum+30]);
                propagate_vars([blk,'/',blk_name], tap_args{:}, last_tap_args{:});
                % Update innards of the adder trees using our knowledge of
                % maximum bit growth.  This uses knowledge of the
                % implementation of the "last_tap" block.  This defeats the
                % benefits of encapsulation, but the alternative is to make the
                % underlying adder_tree block smarter and then make every block
                % that encapsulates or uses an adder_tree smarter.  Forcing
                % such a global change for one or two specific cases seems a
                % greater evil, IMHO.
                pfb_add_tree = sprintf('%s/%s/pfb_add_tree', blk, blk_name);
                for k=1:2
                    % Update adder blocks in the adder trees using our
                    % knowledge of maximum bit growth.
                    adders = find_system( ...
                        sprintf('%s/adder_tree%d', pfb_add_tree, k), ...
                        'LookUnderMasks','all', 'FollowLinks','on', ...
                        'SearchDepth',1, 'RegExp','on', 'Name','^addr');
                    for kk=1:length(adders)
                        set_param(adders{kk}, ...
                            'precision', 'User Defined', ...
                            'arith_type', 'Signed  (2''s comp)', ...
                            'n_bits', tostring(adder_n_bits_out), ...
                            'bin_pt', tostring(adder_bin_pt_out), ...
                            'quantization', 'Truncate', ...
                            'overflow', 'Wrap');
                    end
                    % Adder tree output has bit_growth more non-fractional bits
                    % than BitWidthIn, but we want to keep the same number of
                    % non-fractional bits, so we must scale by 2^(-bit_growth).
                    set_param(sprintf('%s/scale%d', pfb_add_tree, k), ...
                        'scale_factor', tostring(-bit_growth));
                    % Because we have handled bit growth for maximum gain,
                    % there can be no overflow so the convert blocks can be set
                    % to "Wrap" to avoid unnecessary logic.
                    set_param(sprintf('%s/convert%d', pfb_add_tree, k), ...
                        'overflow', 'Wrap', 'quantization', conv_quant);
                end
                if t==2
                    prev_blk_name = ['pol',num2str(p),'_in',num2str(n),'_first_tap'];
                else
                    prev_blk_name = ['pol',num2str(p),'_in',num2str(n),'_tap',num2str(t-1)];
                end
                for nn=1:4
                    add_line(blk, [prev_blk_name,'/',num2str(nn)], [blk_name,'/',num2str(nn)]);
                end
                add_line(blk, [blk_name,'/1'], [out_name,'/1']);
                if n==1 && p==1
                    add_line(blk, [blk_name,'/2'], 'sync_out/1');
                end
            % intermediary taps
            else
                blk_name = ['pol',num2str(p),'_in',num2str(n),'_tap',num2str(t)];
                reuse_block(blk, blk_name, 'casper_library_pfbs/tap', ...
                    'use_hdl', tap_multipliers(t).use_hdl, 'use_embedded', tap_multipliers(t).use_embedded,...
                    'mult_latency',tostring(mult_latency), 'coeff_width', tostring(CoeffBitWidth), ...
                    'coeff_frac_width',tostring(CoeffBitWidth-1), 'delay', tostring(2^(PFBSize-n_inputs)), ...
                    'data_width',tostring(BitWidthIn), 'bram_latency', tostring(bram_latency), ...
                    'Position', [150*(t+1) 50*portnum 150*(t+1)+100 50*portnum+30]);
                if t==2,
                    prev_blk_name = ['pol',num2str(p),'_in',num2str(n),'_first_tap'];
                else
                    prev_blk_name = ['pol',num2str(p),'_in',num2str(n),'_tap',num2str(t-1)];
                end
                for nn=1:4
                    add_line(blk, [prev_blk_name,'/',num2str(nn)], [blk_name,'/',num2str(nn)]);
                end
            end
        end
    end
end

clean_blocks(blk);

fmtstr = sprintf('taps=%d, add_latency=%d\nmax scale %.3f', ...
  TotalTaps, add_latency, max_gain*2^-bit_growth);
set_param(blk, 'AttributesFormatString', fmtstr);
save_state(blk, 'defaults', defaults, varargin{:});
clog('exiting pfb_fir_init','trace');
