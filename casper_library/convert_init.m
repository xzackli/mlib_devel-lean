function convert_init(blk,varargin)
% Configure a convert block
%
% convert_init(blk, bin_pt_in, ...
%   n_bits_out, bin_pt_out, quantization, overflow, latency)
%
% blk = Block to configure
% bin_pt_in = Specifies the binary point of the real/imag input components.
% n_bits_out = Specifies the width of the real/imaginary output components.
% bin_pt_out = Specifies the binary point of the real/imag output components.
% quantization = Quantization mode
%                1 = 'Truncate'
%                2 = 'Round  (unbiased: +/- Inf)'
%                3 = 'Round  (unbiased: Even Values)'
%                4 = 'Round  (unbiased: Zero)'
%                5 = 'Round  (unbiased: Odd Values)'
%                6 = 'Round  (biased: Up)'
%                7 = 'Round  (biased: Down)'
% overflow = Overflow mode
%            1 = 'Wrap'
%            2 = 'Saturate'
% latency = The latency of the underlying adder block.
%
% Editable library definitions install missing rounding paths on redraw.
% To prepare a source before configuring its links, run upgrade_convert_bias.

check_mask_type(blk, 'convert');

defaults = {'csp_latency', 2};

bin_pt_in = get_var('bin_pt_in', 'defaults', defaults, varargin{:});
bin_pt_out = get_var('bin_pt_out', 'defaults', defaults, varargin{:});
% The rounding path appends a guard bit and uses a child binary point of BP+1.
point_attr = {'scalar', 'real', 'finite', 'integer', '>=', -4096, '<=', 4095};
validateattributes(bin_pt_in, {'numeric', 'logical'}, {}, mfilename, 'bin_pt_in');
validateattributes(bin_pt_out, {'numeric', 'logical'}, {}, mfilename, 'bin_pt_out');
bin_pt_in = double(bin_pt_in);
bin_pt_out = double(bin_pt_out);
validateattributes(bin_pt_in, {'double'}, point_attr, mfilename, 'bin_pt_in');
validateattributes(bin_pt_out, {'double'}, point_attr, mfilename, 'bin_pt_out');
if bin_pt_out < 0
    error('casper:convert:NegativeOutputPoint', 'The output binary point must be nonnegative.');
end
if bin_pt_out > bin_pt_in
    error('casper:convert:FractionalUpscaling', 'Does not support upscaling of fractional bits.');
end
chop = bin_pt_in - bin_pt_out;

state_args = {'defaults', defaults, 'draw_version', 5, varargin{:}};
if same_state(blk, state_args{:}), return, end
n_bits_out = get_var('n_bits_out', 'defaults', defaults, varargin{:});
quantization = get_var('quantization', 'defaults', defaults, varargin{:});
overflow = get_var('overflow', 'defaults', defaults, varargin{:});
latency = get_var('csp_latency', 'defaults', defaults, varargin{:});
implementation = get_var('implementation', 'defaults', defaults, varargin{:});

% If bin_pt_out == bin_pt_in, set quantization mode to truncate
if bin_pt_out == bin_pt_in
    quantization = 'Truncate';
end

% Native adder modes append a zero guard bit. The other modes select
% the bit to append at a tie, then truncate after adding the bias.
slice_base0 = 'LSB of Input';
slice_bit0 = 0;
tweak_op = 'NOR';
switch quantization
case 'Truncate'
    qstr = 'truncate';
case 'Round  (unbiased: +/- Inf)'
    qstr = 'round inf';
case 'Round  (unbiased: Even Values)'
    qstr = 'round even';
    slice_bit0 = chop;
    tweak_op = 'AND';
case 'Round  (unbiased: Zero)'
    qstr = 'round zero';
    slice_base0 = 'MSB of Input';
    tweak_op = 'AND';
case 'Round  (unbiased: Odd Values)'
    qstr = 'round odd';
    slice_bit0 = chop;
    tweak_op = 'XOR';
case 'Round  (biased: Up)'
    qstr = 'round half up';
    tweak_op = 'OR';
case 'Round  (biased: Down)'
    qstr = 'round half down';
otherwise
    error('casper:convert:Quantization', 'Unknown quantization mode.');
end

% Only Truncate and round-away are common to the AddSub blocksets.
bias_point = bin_pt_in + 1;
bias_width = bias_point;
bias_type = 'Unsigned';
adder_quant = 'Truncate';
native = any(strcmp(quantization, {'Truncate', 'Round  (unbiased: +/- Inf)'}));
if native
    adder_quant = quantization;
    bias_value = '0';
elseif chop <= 53
    % Every integer through 2^53 is exactly representable as a double.
    bias_value = sprintf('%.0f', 2^chop - 1);
else
    bias_value = '-1';
    bias_type = 'Signed (2''s comp)';
    bias_width = chop;
end

% With no retained integer bits, the parity tap may be one past the MSB.
% The migrated source feeds the slice a copy of the input with its sign prepended.
needs_parity = slice_bit0 > 0 && bin_pt_out == 0 && ...
    getSimulinkBlockHandle([blk '/parity_input']) == -1;
needs_bias = ~native && chop > 53 && getSimulinkBlockHandle([blk '/bias_widen']) == -1;
needs_upgrade = needs_parity || needs_bias;

% Keep the resolved link when initializing a self-modifiable source. Older
% standalone blocks use the existing editable-instance redraw path.
if needs_upgrade || strcmp(get_param(blk, 'MaskSelfModifiable'), 'off') || ...
        any(strcmp(varargin(1:2:end), 'munge'))
    munge_block(blk, varargin{:});
end
if needs_upgrade
    upgrade_convert_bias(blk);
end

set_param([blk,'/bit'], 'base0', slice_base0, 'bit0', num2str(slice_bit0));
set_param([blk,'/tweak_op'], 'logical_function', tweak_op);
set_param([blk,'/almost_half'], ...
    'const', bias_value, 'gui_display_data_type', 'Fixed-point', ...
    'arith_type', bias_type, 'n_bits', num2str(bias_width), 'bin_pt', '0');

% This optional path also exists in models drawn by the previous initializer.
if getSimulinkBlockHandle([blk '/bias_widen']) ~= -1
    set_param([blk,'/bias_widen'], 'n_bits', num2str(bias_point));
end

  set_param([blk,'/force1'], 'bin_pt', num2str(bias_point));
  set_param([blk,'/force2'], ...
    'force_arith_type', 'on', 'arith_type', 'Unsigned', ...
    'force_bin_pt', 'on', 'bin_pt', num2str(bias_point));

  % Setup adder
  if implementation == 2
    use_behavioral_HDL = 'on';
  else
    use_behavioral_HDL = 'off';
  end
  if implementation == 1
    hw_selection = 'DSP48';
  else
    hw_selection = 'Fabric';
  end
  set_param([blk,'/adder'], ...
    'n_bits', num2str(n_bits_out), ...
    'bin_pt', num2str(bin_pt_out), ...
    'quantization', adder_quant, 'overflow', overflow, ...
    'latency', num2str(latency), ...
    'use_behavioral_HDL', use_behavioral_HDL, ...
    'hw_selection', hw_selection, ...
    'pipelined', 'on');

  % Set attribute format string (block annotation)
  annotation=sprintf('N_%d ==> %d_%d\n%s, %s\nlatency = %d', ...
    bin_pt_in,n_bits_out,bin_pt_out,qstr,lower(overflow),latency);
  set_param(blk,'AttributesFormatString',annotation);

  save_state(blk, state_args{:});  % Save and back-populate mask parameter value
