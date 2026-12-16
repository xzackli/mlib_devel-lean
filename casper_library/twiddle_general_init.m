% twiddle_general_init(blk, varargin)
%
% blk = The block to configure
% varargin = {'varname', 'value, ...} pairs

%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%
%                                                                             %
%   Karoo Array Telesope                                                      %
%   http://www.kat.ac.za                                                      %
%   Copyright (C) 2013 Andrew Martens                                         %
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

function twiddle_general_init(blk, varargin)
clog('entering twiddle_general_init','trace');

defaults = { ...
    'drawing_version', 6, ...
    'n_inputs', 1, ...
    'FFTSize', 2, ...
    'async', 'off', ...
    'Coeffs', [0 1], ...
    'StepPeriod', 0, ...
    'input_bit_width', 18, ...
    'bin_pt_in', 17, ...
    'coeff_bit_width', 18, ...
    'add_latency', 1, ...
    'mult_latency', 2, ...
    'conv_latency', 1, ...
    'bram_latency', 2, ...
    'add_pipe_latency', 0, ...
    'mult_pipe_latency', 0, ...        
    'coeffs_bit_limit', 9, ...
    'coeff_sharing', 'on', ...
    'coeff_decimation', 'on', ...
    'coeff_generation', 'on', ...
    'cal_bits', 1, ...
    'floating_point', false, ...
    'float_type', 'single', ...
    'exp_width', 8, ...
    'frac_width', 24, ...  
    'n_bits_rotation', 25, ...
    'max_fanout', 4, ...
    'use_hdl', 'off', ...
    'use_embedded', 'off', ...
    'quantization', 'Round  (unbiased: +/- Inf)', ...
    'overflow', 'Wrap', ...
    'init_version', 1};

state_args = {'defaults', defaults, 'draw_version', 2, varargin{:}};
if same_state(blk, state_args{:}), return, end
clog('twiddle_general_init post same_state', 'trace');
check_mask_type(blk, 'twiddle_general');

% Only widen local operands. Keep the original mask classes in state_args.
n_inputs          = double(get_var('n_inputs', 'defaults', defaults, varargin{:}));
FFTSize           = double(get_var('FFTSize', 'defaults', defaults, varargin{:}));
Coeffs            = double(get_var('Coeffs', 'defaults', defaults, varargin{:}));
StepPeriod        = double(get_var('StepPeriod', 'defaults', defaults, varargin{:}));
input_bit_width   = double(get_var('input_bit_width', 'defaults', defaults, varargin{:}));
bin_pt_in         = double(get_var('bin_pt_in', 'defaults', defaults, varargin{:}));
coeff_bit_width   = double(get_var('coeff_bit_width', 'defaults', defaults, varargin{:}));
add_latency       = double(get_var('add_latency', 'defaults', defaults, varargin{:}));
mult_latency      = double(get_var('mult_latency', 'defaults', defaults, varargin{:}));
conv_latency      = double(get_var('conv_latency', 'defaults', defaults, varargin{:}));
bram_latency      = double(get_var('bram_latency', 'defaults', defaults, varargin{:}));
add_pipe_latency  = double(get_var('add_pipe_latency', 'defaults', defaults, varargin{:}));
mult_pipe_latency = double(get_var('mult_pipe_latency', 'defaults', defaults, varargin{:}));
coeffs_bit_limit  = double(get_var('coeffs_bit_limit', 'defaults', defaults, varargin{:}));
coeff_sharing     = get_var('coeff_sharing', 'defaults', defaults, varargin{:});
coeff_decimation  = get_var('coeff_decimation', 'defaults', defaults, varargin{:});
coeff_generation  = get_var('coeff_generation', 'defaults', defaults, varargin{:});
cal_bits          = double(get_var('cal_bits', 'defaults', defaults, varargin{:}));
n_bits_rotation   = double(get_var('n_bits_rotation', 'defaults', defaults, varargin{:}));
floating_point    = get_var('floating_point', 'defaults', defaults, varargin{:});
float_type        = get_var('float_type', 'defaults', defaults, varargin{:});
exp_width         = double(get_var('exp_width', 'defaults', defaults, varargin{:}));
frac_width        = double(get_var('frac_width', 'defaults', defaults, varargin{:}));
max_fanout        = double(get_var('max_fanout', 'defaults', defaults, varargin{:}));
use_hdl           = get_var('use_hdl', 'defaults', defaults, varargin{:});
use_embedded      = get_var('use_embedded', 'defaults', defaults, varargin{:});
quantization      = get_var('quantization', 'defaults', defaults, varargin{:});
overflow          = get_var('overflow', 'defaults', defaults, varargin{:});
async           = get_var('async', 'defaults', defaults, varargin{:});

%default case, leave clean block with nothing for storage in the libraries 
if n_inputs == 0 || FFTSize == 0,
  munge_block(blk, varargin{:});
  delete_lines(blk);
  clean_blocks(blk);
  set_param(blk, 'AttributesFormatString', '');
  save_state(blk, state_args{:});
  clog('exiting twiddle_general_init', 'trace');
  return;
end

%convert
if strcmp(quantization, 'Truncate'), quant = '0';
elseif strcmp(quantization, 'Round  (unbiased: +/- Inf)'), quant = '1';
elseif strcmp(quantization, 'Round  (unbiased: Even Values)'), quant = '2';
else %TODO 
end

switch overflow
  case 'Wrap', of = '0';
  case 'Saturate', of = '1';
  case {'Error', 'Flag as error'}, of = '2';
  otherwise, error('twiddle_general_init: Unknown overflow mode "%s".', overflow);
end

floating_point = isequal(floating_point, true) || isequal(floating_point, 1) || strcmp(floating_point, 'on');
if floating_point
    float_en = 'on';
else
    float_en = 'off';
end

if isequal(float_type, 2) || strcmp(float_type, 'custom')
    float_type_sel = 'custom';
else
    float_type_sel = 'single';
    exp_width = 8;
    frac_width = 24;
end

component_width = input_bit_width;
if floating_point
    component_width = exp_width + frac_width;
end
packed_width = 2*n_inputs*component_width;
if floating_point, fan_latency = ceil(log2(n_inputs))+1; end

if floating_point || (strcmp(use_hdl, 'off') && strcmp(use_embedded, 'on'))
    multiplier_implementation = 'embedded multiplier core';
elseif strcmp(use_hdl, 'off')
    multiplier_implementation = 'standard core';
else
    multiplier_implementation = 'behavioral HDL';
end

% cmult only inserts its internal pipeline for the embedded implementation.
if mult_pipe_latency > 0 && strcmp(multiplier_implementation, 'embedded multiplier core')
    pipeline_mult_en = 'on';
else
    pipeline_mult_en = 'off';
    mult_pipe_latency = 0;
end

% Preflight the child before replacing this wrapper's saved wiring.
coeff_gen_timing(Coeffs, FFTSize, StepPeriod, coeff_generation, cal_bits, ...
    bram_latency, mult_latency, add_latency, conv_latency, floating_point, coeff_bit_width, n_bits_rotation);
munge_block(blk, varargin{:});
delete_lines(blk);

%sync signal path
reuse_block(blk, 'sync_in', 'built-in/Inport', 'Port', '3', 'Position', [10 108 40 122]);
reuse_block(blk, 'sync_out', 'built-in/Outport', 'Port', '3', 'Position', [750 233 780 247]);

%a signal path
reuse_block(blk, 'ai', 'built-in/Inport', 'Port', '1', 'Position', [10 273 40 287]);
reuse_block(blk, 'ao', 'built-in/Outport', 'Port', '1', 'Position', [750 283 780 297]);

%b signal path
reuse_block(blk, 'bi', 'built-in/Inport', 'Port', '2', 'Position', [10 213 40 227]);

if strcmp(async, 'on'), inputNum = 4;
else, inputNum = 3;
end

reuse_block(blk, 'bwo', 'built-in/Outport', 'Port', '2', 'Position', [750 133 780 147]);

%data valid for asynchronous operation
if strcmp(async, 'on'),
  reuse_block(blk, 'en', 'built-in/Inport', 'Port', '4', 'Position', [10 183 40 197]);
  reuse_block(blk, 'dvalid', 'built-in/Outport', 'Port', '4', 'Position', [750 333 780 347]);
end

if floating_point && isscalar(Coeffs) && Coeffs(1) == 1
    % Match the general singleton's input fanout, complex multiply and post pipeline.
    latency = fan_latency + mult_latency + add_latency + mult_pipe_latency + max(0, add_pipe_latency);
    draw_float_quarter_turn(blk, n_inputs, component_width, latency, async);
    clean_blocks(blk);
    set_param(blk, 'AttributesFormatString', 'Floating-point quarter-turn');
    save_state(blk, state_args{:});
    clog('exiting twiddle_general_init', 'trace');
    return;
end

reuse_block(blk, 'bus_create', 'casper_library_flow_control/bus_create', ...
        'inputNum', num2str(inputNum), 'Position', [145 204 200 326]);
add_line(blk, 'bi/1', 'bus_create/1');
add_line(blk, 'sync_in/1', 'bus_create/2');
add_line(blk, 'ai/1', 'bus_create/3');

% Coefficient generator
reuse_block(blk, 'coeff_gen', 'casper_library_ffts_twiddle_coeff_gen/coeff_gen', ...
        'FFTSize', 'FFTSize', 'Coeffs', mat2str(Coeffs), ...
        'coeff_bit_width', 'coeff_bit_width', 'StepPeriod', 'StepPeriod', ...
        'async', async, 'misc', 'on', ...
        'floating_point', float_en, ...
        'float_type', float_type_sel, ...
        'exp_width', num2str(exp_width), ...
        'frac_width', num2str(frac_width), ... 
        'bram_latency', 'bram_latency', 'mult_latency', 'mult_latency', ...
        'add_latency', 'add_latency', 'conv_latency', 'conv_latency', ...
        'coeffs_bit_limit', 'coeffs_bit_limit', 'coeff_sharing', coeff_sharing, ...
        'coeff_decimation', coeff_decimation, 'coeff_generation', coeff_generation, ...
        'cal_bits', 'cal_bits', 'n_bits_rotation', 'n_bits_rotation', ...           
        'quantization', quantization, 'Position', [225 78 285 302]);
add_line(blk, 'sync_in/1', 'coeff_gen/1');

if strcmp(async, 'on'), 
  add_line(blk, 'en/1', 'bus_create/4'); 
  add_line(blk, 'en/1', 'coeff_gen/2'); 
  add_line(blk, 'bus_create/1', 'coeff_gen/3'); 
  
  reuse_block(blk, 'Terminator', 'built-in/Terminator', 'Position', [305 180 325 200]);
  add_line(blk, 'coeff_gen/2', 'Terminator/1'); 
  outputWidth = [packed_width, packed_width+2];
else, 
  add_line(blk, 'bus_create/1', 'coeff_gen/2'); 
  outputWidth = [packed_width, packed_width+1];
end

%bus expand pre multipliers
reuse_block(blk, 'bus_expand', 'casper_library_flow_control/bus_expand', ...
        'mode', 'divisions of arbitrary size', 'outputNum', '2', ...
        'outputWidth', mat2str(outputWidth), 'outputBinaryPt', '[0 0]', ...
        'outputArithmeticType', '[0 0]', 'Position', [345 164 395 366]);

if strcmp(async,'on'), add_line(blk, 'coeff_gen/3', 'bus_expand/1');
else add_line(blk, 'coeff_gen/2', 'bus_expand/1');
end

if floating_point
    output_bits = num2str(component_width);
    output_bin_pt = '0';
    output_type = '0';
    mult_quant = quant;
    mult_overflow = of;
    input_vec_b = n_inputs;
else
    output_bits = 'double(input_bit_width)+double(coeff_bit_width)+1';
    output_bin_pt = 'double(bin_pt_in)+double(coeff_bit_width)-1';
    output_type = '1';
    mult_quant = '0';
    mult_overflow = '0';
    input_vec_b = 1;
    % The optimized fixed singleton paths already include this input register.
    fan_latency = double(isscalar(Coeffs));
end

reuse_block(blk, 'bus_mult', 'casper_library_bus/bus_mult', ...
        'n_bits_a', 'coeff_bit_width', ...
        'bin_pt_a', 'double(coeff_bit_width)-1', 'type_a', '1', 'cmplx_a', 'on', ...
        'n_bits_b', mat2str(repmat(component_width, 1, n_inputs)), ...
        'bin_pt_b', 'bin_pt_in', 'type_b', '1', 'cmplx_b', 'on', ...
        'n_bits_out', output_bits, 'bin_pt_out', output_bin_pt, 'type_out', output_type, ...
        'quantization', mult_quant, 'overflow', mult_overflow, ...
        'floating_point', float_en, 'float_type', float_type_sel, ...
        'exp_width', num2str(exp_width), 'frac_width', num2str(frac_width), ...
        'input_vec_a', '1', 'input_vec_b', num2str(input_vec_b), ...
        'multiplier_implementation', multiplier_implementation, ...
        'mult_latency', 'mult_latency', 'add_latency', 'add_latency', 'conv_latency', '0', ...
        'pipeline_cmult_en', pipeline_mult_en, 'pipeline_latency', num2str(mult_pipe_latency), ...
        'max_fanout', 'max_fanout', 'fan_latency', num2str(fan_latency), ...
        'misc', 'on', 'Position', [430 66 485 364]);
add_line(blk, 'coeff_gen/1', 'bus_mult/1');
add_line(blk, 'bus_expand/1', 'bus_mult/2');
add_line(blk, 'bus_expand/2', 'bus_mult/3');

product = 'bus_mult/1';
sidebands = 'bus_mult/2';
if add_pipe_latency > 0
    reuse_block(blk, 'product_pipeline', 'casper_library_delays/pipeline', ...
            'csp_latency', num2str(add_pipe_latency), 'Position', [490 109 510 131]);
    reuse_block(blk, 'misc_pipeline', 'casper_library_delays/pipeline', ...
            'csp_latency', num2str(add_pipe_latency), 'Position', [490 292 510 314]);
    add_line(blk, product, 'product_pipeline/1');
    add_line(blk, sidebands, 'misc_pipeline/1');
    product = 'product_pipeline/1';
    sidebands = 'misc_pipeline/1';
end

if ~floating_point
    reuse_block(blk, 'bus_convert', 'casper_library_bus/bus_convert', ...
          'n_bits_in', 'repmat(double(input_bit_width)+double(coeff_bit_width)+1, 1, double(n_inputs))', ...
          'bin_pt_in', 'double(bin_pt_in)+double(coeff_bit_width)-1', 'cmplx', 'on', ...
          'n_bits_out', 'double(input_bit_width)+1', 'bin_pt_out', 'bin_pt_in', ...
          'quantization', quant, 'overflow', of, ...
          'csp_latency', 'conv_latency', 'of', 'off', 'misc', 'on', ...
          'Position', [515 64 570 366]);
    add_line(blk, product, 'bus_convert/1');
    add_line(blk, sidebands, 'bus_convert/2');
    product = 'bus_convert/1';
    sidebands = 'bus_convert/2';
end
add_line(blk, product, 'bwo/1');

outputWidth = [1 packed_width];  % sync and packed A
outputBinaryPt = [0 0];
outputArithmeticType = [2 0];
if strcmp(async, 'on')
    outputWidth = [outputWidth, 1];
    outputBinaryPt = [outputBinaryPt, 0];
    outputArithmeticType = [outputArithmeticType, 2];
end

reuse_block(blk, 'bus_expand1', 'casper_library_flow_control/bus_expand', ...
        'mode', 'divisions of arbitrary size', 'outputNum', num2str(inputNum-1), ...
        'outputWidth', mat2str(outputWidth), ...
        'outputBinaryPt', mat2str(outputBinaryPt), ...
        'outputArithmeticType', mat2str(outputArithmeticType), ...
        'Position', [600 212 650 363]);
add_line(blk, sidebands, 'bus_expand1/1');
add_line(blk, 'bus_expand1/1', 'sync_out/1');
add_line(blk, 'bus_expand1/2', 'ao/1');
if strcmp(async, 'on'), add_line(blk, 'bus_expand1/3', 'dvalid/1'); end

clean_blocks(blk);

fmtstr = sprintf('data=(%d,%d)\ncoeffs=(%d,%d)\n(%s,%s)', ...
    input_bit_width, bin_pt_in, coeff_bit_width, coeff_bit_width-1, quantization, overflow);
set_param(blk, 'AttributesFormatString', fmtstr);
save_state(blk, state_args{:});
clog('exiting twiddle_general_init', 'trace');

end

function draw_float_quarter_turn(blk, n_inputs, component_width, latency, async)
% Lane order is [Re Im]. Rotate by -i using only bit operations.
reuse_block(blk, 'rotation_split', 'casper_library_flow_control/bus_expand', ...
    'mode', 'divisions of arbitrary size', ...
    'outputWidth', mat2str(repmat([1, component_width-1, component_width], 1, n_inputs)), ...
    'outputBinaryPt', '0', 'outputArithmeticType', '0', 'Position', [145 175 195 255]);
reuse_block(blk, 'rotation_pack', 'casper_library_flow_control/bus_create', ...
    'inputNum', num2str(3*n_inputs), 'Position', [375 175 425 255]);
add_line(blk, 'bi/1', 'rotation_split/1');

for lane = 1:n_inputs
    first = 3*(lane-1);
    sign = ['invert_sign', num2str(lane)];
    y = 175 + 30*(lane-1);
    reuse_block(blk, sign, 'xbsIndex_r4/Inverter', 'latency', '0', 'Position', [260 y 295 y+20]);
    add_line(blk, ['rotation_split/', num2str(first+1)], [sign, '/1']);
    add_line(blk, ['rotation_split/', num2str(first+3)], ['rotation_pack/', num2str(first+1)]);
    add_line(blk, [sign, '/1'], ['rotation_pack/', num2str(first+2)]);
    add_line(blk, ['rotation_split/', num2str(first+2)], ['rotation_pack/', num2str(first+3)]);
end

paths = {'ai', 'ao'; 'rotation_pack', 'bwo'; 'sync_in', 'sync_out'};
if strcmp(async, 'on'), paths(end+1,:) = {'en', 'dvalid'}; end
for index = 1:size(paths, 1)
    delay = ['rotation_delay', num2str(index)];
    y = 110 + 65*index;
    reuse_block(blk, delay, 'xbsIndex_r4/Delay', ...
        'latency', num2str(latency), 'reg_retiming', 'on', 'Position', [545 y 585 y+24]);
    add_line(blk, [paths{index,1}, '/1'], [delay, '/1']);
    add_line(blk, [delay, '/1'], [paths{index,2}, '/1']);
end
end
