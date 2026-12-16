%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%
%                                                                             %
%   SKA Africa                                                                %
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

function bus_mult_init(blk, varargin)
  log_group = 'bus_mult_init_debug';

  clog('entering bus_mult_init', {log_group, 'trace'});
  
  % Set default vararg values.
  % reg_retiming is not an actual parameter of this block, but it is included
  % in defaults so that same_state will return false for blocks drawn prior to
  % adding reg_retiming='on' to some of the underlying Delay blocks.
  defaults = { ...
    'drawing_revision', 6, ...
    'draw_version', 10, ...
    'drawing_version', 4, ...
    'block_version', 8, ...
    'n_bits_a', 0,  'bin_pt_a',     4,   'type_a',   1, 'cmplx_a', 'off', ...
    'n_bits_b', [4],  'bin_pt_b',     3,   'type_b',   1, 'cmplx_b', 'on', ...
    'n_bits_out', 12 ,  'bin_pt_out',   7,   'type_out', 1, ...
    'floating_point', 'off', ...
    'float_type', 'single', ...
    'exp_width', 8, ...
    'frac_width', 24, ...  
    'input_vec_a', 1, ...
    'input_vec_b', 1, ...
    'pipeline_cmult_en', 'off', ...
    'pipeline_latency', 2, ...
    'overflow', 0,      'quantization', 0,   'misc', 'on', ...
    'mult_latency', 3,  'add_latency', 1 , 'conv_latency', 1, ...
    'max_fanout', 2, 'fan_latency', 0, ...
    'multiplier_implementation', 'behavioral HDL', ...
  };  
  
  check_mask_type(blk, 'bus_mult');

  xpos = 50; xinc = 80;
  ypos = 50; yinc = 50;

  port_w = 30; port_d = 14;
  rep_w = 50; rep_d = 30;
  bus_expand_w = 50;
  bus_create_w = 50;
  mult_w = 50; mult_d = 60;
  del_w = 30; del_d = 20;

  n_bits_a                   = get_var('n_bits_a', 'defaults', defaults, varargin{:});
  bin_pt_a                   = get_var('bin_pt_a', 'defaults', defaults, varargin{:});
  type_a                     = get_var('type_a', 'defaults', defaults, varargin{:});
  cmplx_a                    = get_var('cmplx_a', 'defaults', defaults, varargin{:});
  n_bits_b                   = get_var('n_bits_b', 'defaults', defaults, varargin{:});
  bin_pt_b                   = get_var('bin_pt_b', 'defaults', defaults, varargin{:});
  type_b                     = get_var('type_b', 'defaults', defaults, varargin{:});
  cmplx_b                    = get_var('cmplx_b', 'defaults', defaults, varargin{:});
  n_bits_out                 = get_var('n_bits_out', 'defaults', defaults, varargin{:});
  bin_pt_out                 = get_var('bin_pt_out', 'defaults', defaults, varargin{:});
  type_out                   = get_var('type_out', 'defaults', defaults, varargin{:});
  floating_point             = get_var('floating_point', 'defaults', defaults, varargin{:});
  float_type                 = get_var('float_type', 'defaults', defaults, varargin{:});
  exp_width                  = get_var('exp_width', 'defaults', defaults, varargin{:});
  frac_width                 = get_var('frac_width', 'defaults', defaults, varargin{:});    
  input_vec_a                = get_var('input_vec_a', 'defaults', defaults, varargin{:});
  input_vec_b                = get_var('input_vec_b', 'defaults', defaults, varargin{:});
  overflow                   = get_var('overflow', 'defaults', defaults, varargin{:});
  quantization               = get_var('quantization', 'defaults', defaults, varargin{:});
  mult_latency               = get_var('mult_latency', 'defaults', defaults, varargin{:});
  add_latency                = get_var('add_latency', 'defaults', defaults, varargin{:});
  conv_latency               = get_var('conv_latency', 'defaults', defaults, varargin{:});
  max_fanout                 = get_var('max_fanout', 'defaults', defaults, varargin{:});
  pipeline_cmult_en          = get_var('pipeline_cmult_en', 'defaults', defaults, varargin{:});
  pipeline_latency           = get_var('pipeline_latency', 'defaults', defaults, varargin{:});
  fan_latency                = get_var('fan_latency', 'defaults', defaults, varargin{:});
  misc                       = get_var('misc', 'defaults', defaults, varargin{:});
  multiplier_implementation  = get_var('multiplier_implementation', 'defaults', defaults, varargin{:});

  floating_point = strcmp(floating_point, 'on') || isequal(floating_point, 1);
  pipeline_enabled = strcmp(pipeline_cmult_en, 'on') || isequal(pipeline_cmult_en, 1);
  checkbox = {'off', 'on'};
  float_en = checkbox{1 + floating_point};
  pipeline_cmult_en = checkbox{1 + pipeline_enabled};

  % A fixed library placeholder must not suppress a floating-point drawing.
  if ~floating_point && (isempty(n_bits_a) || isempty(n_bits_b) || ...
      all(n_bits_a(:) == 0) || all(n_bits_b(:) == 0))
    if same_state(blk, 'defaults', defaults, varargin{:}), return, end
    begin_bus_redraw(blk, varargin{:});
    clean_blocks(blk);
    save_state(blk, 'defaults', defaults, varargin{:});
    clog('exiting bus_mult_init', {log_group, 'trace'});
    return;
  end

  validateattributes(fan_latency, {'numeric', 'logical'}, {'scalar', 'integer', 'nonnegative', 'finite'}, ...
    mfilename, 'fan_latency');
  validateattributes(max_fanout, {'numeric', 'logical'}, {'scalar', 'integer', 'positive', 'finite'}, ...
    mfilename, 'max_fanout');
  fan_latency = double(fan_latency);
  max_fanout = double(max_fanout);

  complex_a = strcmp(cmplx_a, 'on');
  complex_b = strcmp(cmplx_b, 'on');
  complex_product = complex_a && complex_b;
  mixed_product = xor(complex_a, complex_b);
  drawing_args = {'defaults', defaults, varargin{:}};
  use_behavioral_HDL = checkbox{1 + strcmp(multiplier_implementation, 'behavioral HDL')};
  embedded = strcmp(multiplier_implementation, 'embedded multiplier core');
  use_embedded = checkbox{1 + embedded};

  mult_latency = stage_depth(mult_latency, 'mult_latency');
  dup_latency = fan_latency;
  in_latency = 0;
  interstage_latency = 0;
  if complex_product
    % cmult uses one of the requested fanout clocks for its input replication.
    dup_latency = fan_latency - 1;
    in_latency = double(dup_latency >= 0);
    max_fanout = max_fanout*2;
    add_latency = stage_depth(add_latency, 'add_latency');
    if floating_point
      conv_latency = 0;
    else
      conv_latency = stage_depth(conv_latency, 'conv_latency');
    end
    if embedded && pipeline_enabled
      interstage_latency = stage_depth(pipeline_latency, 'pipeline_latency');
    end
  end
  replication_latency = max(0, dup_latency);

  float_type_sel = 'single';
  if floating_point
    [float_width, exp_width, frac_width, float_type_sel] = bus_float_format(float_type, exp_width, frac_width);
    validateattributes(input_vec_a, {'numeric', 'logical'}, {'scalar', 'real', 'integer', 'positive', 'finite'}, ...
      mfilename, 'input_vec_a');
    validateattributes(input_vec_b, {'numeric', 'logical'}, {'scalar', 'real', 'integer', 'positive', 'finite'}, ...
      mfilename, 'input_vec_b');
    n_bits_a = repmat(float_width, 1, double(input_vec_a));
    n_bits_b = repmat(float_width, 1, double(input_vec_b));
    bin_pt_a = 0;
    bin_pt_b = 0;
    type_a = 0;
    type_b = 0;
    n_bits_out = repmat(float_width, 1, max(numel(n_bits_a), numel(n_bits_b)));
    bin_pt_out = 0;
    type_out = 0;

    % FP bypasses the fixed-point Converts. Only cmult displays their labels.
    unused = ismember(drawing_args(1:2:end), {'overflow', 'quantization'});
    drawing_args(repelem(unused, 2)) = [];
    if complex_product
      overflow = fp_cmult_labels(overflow, numel(n_bits_out));
      quantization = fp_cmult_labels(quantization, numel(n_bits_out));
      drawing_args = [drawing_args, {'overflow', overflow, 'quantization', quantization}];
    else
      overflow = 0;
      quantization = 0;
    end
  else
    if any(n_bits_a(:) == 0) || any(n_bits_b(:) == 0)
      error('Active input widths must not contain a zero-width lane');
    end
    exp_width = 8;
    frac_width = 24;
  end

  if ~all(cellfun(@isvector, {n_bits_a, bin_pt_a, type_a, n_bits_b, bin_pt_b, type_b, ...
      n_bits_out, bin_pt_out, type_out, overflow, quantization}))
    error('Lane descriptors must be nonempty vectors');
  end
  validateattributes(n_bits_a, {'numeric', 'logical'}, {'real', 'finite', 'integer', 'positive'}, mfilename, 'n_bits_a');
  n_bits_a = reshape(double(n_bits_a), 1, []);
  validateattributes(bin_pt_a, {'numeric', 'logical'}, {'real', 'finite', 'integer'}, mfilename, 'bin_pt_a');
  bin_pt_a = reshape(double(bin_pt_a), 1, []);
  type_a = reshape(type_a, 1, []);
  validateattributes(n_bits_b, {'numeric', 'logical'}, {'real', 'finite', 'integer', 'positive'}, mfilename, 'n_bits_b');
  n_bits_b = reshape(double(n_bits_b), 1, []);
  validateattributes(bin_pt_b, {'numeric', 'logical'}, {'real', 'finite', 'integer'}, mfilename, 'bin_pt_b');
  bin_pt_b = reshape(double(bin_pt_b), 1, []);
  type_b = reshape(type_b, 1, []);
  n_bits_out = reshape(n_bits_out, 1, []);
  bin_pt_out = reshape(bin_pt_out, 1, []);
  type_out = reshape(type_out, 1, []);
  overflow = reshape(overflow, 1, []);
  quantization = reshape(quantization, 1, []);

  check_selector(type_a, 'type_a', 0:2);
  check_selector(type_b, 'type_b', 0:2);
  check_selector(type_out, 'type_out', 0:1);
  if ~floating_point
    check_selector(overflow, 'overflow', 0:2);
    check_selector(quantization, 'quantization', 0:2);
    overflow = double(overflow);
    quantization = double(quantization);
  end

  %%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%
  % check input lists for consistency %
  %%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%
 
  lenba = length(n_bits_a); lenpa = length(bin_pt_a); lenta = length(type_a);
  unique_a = unique([lenba, lenpa, lenta]);
  compa = max(unique_a);

  lenbb = length(n_bits_b); lenpb = length(bin_pt_b); lentb = length(type_b);
  unique_b = unique([lenbb, lenpb, lentb]);
  compb = max(unique_b);

  lenbo = length(n_bits_out); lenpo = length(bin_pt_out); lento = length(type_out);
  lenq = length(quantization); leno = length(overflow);

  too_many_a = length(unique_a) > 2;
  conflict_a = (length(unique_a) == 2) && (unique_a(1) ~= 1);
  if too_many_a | conflict_a,
    error('conflicting component number for bus a');
    clog('conflicting component number for bus a', {'error', log_group});
  end

  too_many_b = length(unique_b) > 2;
  conflict_b = (length(unique_b) == 2) && (unique_b(1) ~= 1);
  if too_many_b | conflict_b,
    error('conflicting component number for bus b');
    clog('conflicting component number for bus b', {'error', log_group});
  end

  %%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%
  % autocomplete input lists where necessary %
  %%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%
  comp = max(compa, compb);
  if ~floating_point
    unique_o = unique([lenbo, lenpo, lento, lenq, leno]);
    if length(unique_o) > 2 || (length(unique_o) == 2 && unique_o(1) ~= 1)
      error('conflicting component number for output bus');
    end
    if mod(comp, max(unique_o)) ~= 0
      error('Output descriptor count (%d) must divide result lane count (%d)', max(unique_o), comp);
    end
  end

  %replicate items if needed for a input
  n_bits_a      = repmat(n_bits_a, 1, compa/lenba); 
  bin_pt_a      = repmat(bin_pt_a, 1, compa/lenpa); 
  type_a        = repmat(type_a, 1, compa/lenta);   
  check_boolean_format(n_bits_a, bin_pt_a, type_a, 'a');

  %if complex we need to double down on some of these
  if mixed_product && complex_a
    compa       = compa*2;
    n_bits_a    = reshape([n_bits_a; n_bits_a], 1, compa);
    bin_pt_a    = reshape([bin_pt_a; bin_pt_a], 1, compa);
    type_a      = reshape([type_a; type_a], 1, compa);
  end
  
  %replicate items if needed for b input
  n_bits_b      = repmat(n_bits_b, 1, compb/lenbb); 
  bin_pt_b      = repmat(bin_pt_b, 1, compb/lenpb);
  type_b        = repmat(type_b, 1, compb/lentb);
  check_boolean_format(n_bits_b, bin_pt_b, type_b, 'b');
  
  if mixed_product && complex_b
    compb       = compb*2;
    n_bits_b    = reshape([n_bits_b; n_bits_b], 1, compb);
    bin_pt_b    = reshape([bin_pt_b; bin_pt_b], 1, compb);
    type_b      = reshape([type_b; type_b], 1, compb);
  end

  %replicate items if needed for output
  compo         = comp;
  n_bits_out    = repmat(n_bits_out, 1, comp/lenbo);
  bin_pt_out    = repmat(bin_pt_out, 1, comp/lenpo);
  type_out      = repmat(type_out, 1, comp/lento);
  overflow      = repmat(overflow, 1, comp/leno);
  quantization  = repmat(quantization, 1, comp/lenq);
  
  if mixed_product
    compo       = comp*2;
    n_bits_out  = reshape([n_bits_out; n_bits_out], 1, compo);    
    bin_pt_out  = reshape([bin_pt_out; bin_pt_out], 1, compo);    
    type_out    = reshape([type_out; type_out], 1, compo);         
    overflow    = reshape([overflow; overflow], 1, compo);        
    quantization= reshape([quantization; quantization], 1, compo); 
  end

  %%%%%%%%%%%%%%%%%%
  % fanout control %
  %%%%%%%%%%%%%%%%%%

  [dupa, a_src] = lane_sources(compa, compo, max_fanout, complex_a, mixed_product && ~complex_a);
  [dupb, b_src] = lane_sources(compb, compo, max_fanout, complex_b, mixed_product && ~complex_b);

  % bus_replicate emits complete copies of the input bus.
  compa = compa*dupa;
  type_a = repmat(type_a, 1, dupa);
  n_bits_a = repmat(n_bits_a, 1, dupa);
  bin_pt_a = repmat(bin_pt_a, 1, dupa);

  compb = compb*dupb;
  type_b = repmat(type_b, 1, dupb);
  n_bits_b = repmat(n_bits_b, 1, dupb);
  bin_pt_b = repmat(bin_pt_b, 1, dupb);

  use_cmult = complex_product & (floating_point | ...
    (type_a(a_src) == 1 & type_b(b_src) == 1 & type_out == 1));
  if complex_product && ~floating_point
    % The signed cmult child returns with its lines deleted on these formats.
    check_cmult_point(n_bits_a(a_src), bin_pt_a(a_src), use_cmult, 'a');
    check_cmult_point(n_bits_b(b_src), bin_pt_b(b_src), use_cmult, 'b');
    check_cmult_point(n_bits_out, bin_pt_out, use_cmult, 'output');
  end

  if same_state(blk, drawing_args{:})
    if floating_point
      save_state(blk, drawing_args, 'defaults', defaults, varargin{:});
    end
    return;
  end
  begin_bus_redraw(blk, varargin{:});

  %%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%
  % at this point all a, b, output lists should match %
  %%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%
 
  clog(['n_bits_a = ',mat2str(n_bits_a)], log_group);
  clog(['n_bits_b = ',mat2str(n_bits_b)], log_group);
  clog(['n_bits_out = ',mat2str(n_bits_out)], log_group);
  clog(['bin_pt_out = ',mat2str(bin_pt_out)], log_group);
  clog(['type_out = ',mat2str(type_out)], log_group);
  clog(['overflow = ',mat2str(overflow)], log_group);
  clog(['quantization = ',mat2str(quantization)], log_group);
  clog(['duplication factors => a: ',num2str(dupa),' b: ',num2str(dupb)], log_group);
  clog(['compa = ',num2str(compa), ' compb = ',num2str(compb), ' compo = ', num2str(compo)], log_group);
  clog(['connection vector for port a = ',mat2str(a_src)], log_group);
  clog(['connection vector for port b = ',mat2str(b_src)], log_group);

  %%%%%%%%%%%%%%%
  % input ports %
  %%%%%%%%%%%%%%%

  ypos_tmp = ypos + mult_d*compa/2;
  reuse_block(blk, 'a', 'built-in/inport', ...
    'Port', '1', 'Position', [xpos-port_w/2 ypos_tmp-port_d/2 xpos+port_w/2 ypos_tmp+port_d/2]);
  ypos_tmp = ypos_tmp + yinc + mult_d*(compa/2 + compb/2);
  
  reuse_block(blk, 'b', 'built-in/inport', ...
    'Port', '2', 'Position', [xpos-port_w/2 ypos_tmp-port_d/2 xpos+port_w/2 ypos_tmp+port_d/2]);
  ypos_tmp = ypos_tmp + yinc + mult_d*compb/2;

  if strcmp(misc, 'on'),
    reuse_block(blk, 'misci', 'built-in/inport', ...
      'Port', '3', 'Position', [xpos-port_w/2 ypos_tmp-port_d/2 xpos+port_w/2 ypos_tmp+port_d/2]);
  end
  xpos = xpos + xinc + port_w/2;  

  %%%%%%%%%%%%%%%%%%
  % fanout control %
  %%%%%%%%%%%%%%%%%%

  ypos_tmp = ypos + mult_d*compa/2;

  %replicate busses
  
  try
      get_param([blk,'/','repa'],'csp_latency');
  catch ME
      try
          update_casper_block([blk,'/','repa'])
          disp([ME.identifier,' ','Old 2016b bus_replicate block, upgrading to new toolflow'])
      catch ME
      end
  end
  
  reuse_block(blk, 'repa', 'casper_library_bus/bus_replicate', ...
    'replication', num2str(dupa), 'csp_latency', num2str(replication_latency), 'misc', 'off', ...
    'Position', [xpos-rep_w/2 ypos_tmp-rep_d/2 xpos+rep_w/2 ypos_tmp+rep_d/2]);
  add_line(blk, 'a/1', 'repa/1'); 

  ypos_tmp = ypos_tmp + yinc + mult_d*(compa/2 + compb/2);
  
  try
      get_param([blk,'/','repb'],'csp_latency');
  catch ME
      try
          update_casper_block([blk,'/','repb'])
          disp([ME.identifier,' ','Old 2016b bus_replicate block, upgrading to new toolflow'])
      catch ME
      end
  end
  
  reuse_block(blk, 'repb', 'casper_library_bus/bus_replicate', ...
    'replication', num2str(dupb), 'csp_latency', num2str(replication_latency), 'misc', 'off', ...
    'Position', [xpos-rep_w/2 ypos_tmp-rep_d/2 xpos+rep_w/2 ypos_tmp+rep_d/2]);
  add_line(blk, 'b/1', 'repb/1'); 
  
  xpos = xpos + xinc + rep_d;

  %%%%%%%%%%%%%%
  % bus expand %
  %%%%%%%%%%%%%%
  
  ypos_tmp = ypos + mult_d*compa/2; %reset ypos

  if complex_product
    outputWidth           = mat2str(2*double(n_bits_a));
    outputBinaryPt        = mat2str(0*bin_pt_a);
    outputArithmeticType  = mat2str(0*type_a);  
  else
    outputWidth           = mat2str(n_bits_a);
    outputBinaryPt        = mat2str(bin_pt_a);
    outputArithmeticType  = mat2str(double(type_a));
  end

  reuse_block(blk, 'a_debus', 'casper_library_flow_control/bus_expand', ...
    'mode', 'divisions of arbitrary size', ...
    'outputWidth', outputWidth, ...
    'outputBinaryPt', outputBinaryPt, ...
    'outputArithmeticType', outputArithmeticType, ...
    'show_format', 'on', 'outputToWorkspace', 'off', ...
    'variablePrefix', '', 'outputToModelAsWell', 'on', ...
    'Position', [xpos-bus_expand_w/2 ypos_tmp-mult_d*compa/2 xpos+bus_expand_w/2 ypos_tmp+mult_d*compa/2]);
  add_line(blk, 'repa/1', 'a_debus/1');
  ypos_tmp = ypos_tmp + mult_d*(compa/2+compb/2) + yinc;
  
  if complex_product
    outputWidth           = mat2str(2*double(n_bits_b));
    outputBinaryPt        = mat2str(0*bin_pt_b);
    outputArithmeticType  = mat2str(0*type_b);  
  else
    outputWidth           = mat2str(n_bits_b);
    outputBinaryPt        = mat2str(bin_pt_b);
    outputArithmeticType  = mat2str(double(type_b));
  end
  
  reuse_block(blk, 'b_debus', 'casper_library_flow_control/bus_expand', ...
    'mode', 'divisions of arbitrary size', ...
    'outputWidth', outputWidth, ...
    'outputBinaryPt', outputBinaryPt, ...
    'outputArithmeticType', outputArithmeticType, ...
    'show_format', 'on', 'outputToWorkspace', 'off', ...
    'variablePrefix', '', 'outputToModelAsWell', 'on', ...
    'Position', [xpos-bus_expand_w/2 ypos_tmp-mult_d*compb/2 xpos+bus_expand_w/2 ypos_tmp+mult_d*compb/2]);
  add_line(blk, 'repb/1', 'b_debus/1');
  ypos_tmp = ypos_tmp + mult_d*compa + yinc;
  

  %%%%%%%%%%%%%%%%%%
  % multiplication %
  %%%%%%%%%%%%%%%%%%

  xpos = xpos + xinc + mult_w/2;  
  ypos_tmp = ypos; %reset ypos 

  quantizations = {'Truncate', 'Round  (unbiased: +/- Inf)', 'Round  (unbiased: Even Values)'};
  overflows = {'Wrap', 'Saturate', 'Flag as error'};
  arith_types = {'Unsigned', 'Signed'};
  convert_types = {'Unsigned', 'Signed  (2''s comp)'};
  product_sources = cell(1, compo);

  for index = 1:compo
    a_index = a_src(index);
    b_index = b_src(index);
    a_input = ['a_debus/', num2str(a_index)];
    b_input = ['b_debus/', num2str(b_index)];
    quant = quantizations{quantization(index)+1};
    of = overflows{overflow(index)+1};
    arith_type = arith_types{type_out(index)+1};
    position = [xpos-mult_w/2 ypos_tmp xpos+mult_w/2 ypos_tmp+mult_d-20];
    clog(['output ',num2str(index),': (',num2str(n_bits_out(index)), ' ', ...
      num2str(bin_pt_out(index)),') ', arith_type,' ',quant,' ', of], log_group);

    if use_cmult(index)
      name = ['cmult', num2str(index)];
      reuse_block(blk, name, 'casper_library_multipliers/cmult', ...
        'n_bits_a', num2str(n_bits_a(a_index)), 'bin_pt_a', num2str(bin_pt_a(a_index)), ...
        'n_bits_b', num2str(n_bits_b(b_index)), 'bin_pt_b', num2str(bin_pt_b(b_index)), ...
        'n_bits_ab', num2str(n_bits_out(index)), 'bin_pt_ab', num2str(bin_pt_out(index)), ...
        'floating_point', float_en, 'float_type', float_type_sel, ...
        'exp_width', num2str(exp_width), 'frac_width', num2str(frac_width), ...
        'pipeline_cmult_en', pipeline_cmult_en, 'pipeline_latency', num2str(interstage_latency), ...
        'quantization', quant, 'overflow', of, 'conjugated', 'off', 'async', 'off', ...
        'multiplier_implementation', multiplier_implementation, ...
        'in_latency', num2str(in_latency), 'mult_latency', num2str(mult_latency), ...
        'add_latency', num2str(add_latency), 'conv_latency', num2str(conv_latency), ...
        'Position', position);
      add_line(blk, a_input, [name, '/1']);
      add_line(blk, b_input, [name, '/2']);
      product_sources{index} = [name, '/1'];
    elseif complex_product
      name = ['mult', num2str(index)];
      a_format = [double(n_bits_a(a_index)), double(bin_pt_a(a_index)), double(type_a(a_index))];
      b_format = [double(n_bits_b(b_index)), double(bin_pt_b(b_index)), double(type_b(b_index))];
      out_format = [double(n_bits_out(index)), double(bin_pt_out(index)), double(type_out(index))];
      product_sources{index} = typed_complex_product(blk, name, a_input, b_input, ...
        a_format, b_format, out_format, [in_latency, mult_latency, interstage_latency, ...
        add_latency, conv_latency], use_behavioral_HDL, use_embedded, quant, of, position);
    else
      name = ['scalar_mult', num2str(index)];
      cast_name = '';
      if floating_point
        a_input = reinterpret_float(blk, [name, '_a'], a_input, frac_width, position+[-55 0 -55 0]);
        b_input = reinterpret_float(blk, [name, '_b'], b_input, frac_width, position+[-55 45 -55 45]);
        reuse_block(blk, name, 'xbsIndex_r4/Mult', ...
          'latency', num2str(mult_latency), 'precision', 'Full', ...
          'use_behavioral_HDL', use_behavioral_HDL, 'use_embedded', use_embedded, ...
          'Position', position);
      elseif quantization(index) == 2
        % Mult cannot round ties to even. Form the exact product, then let a
        % zero-latency Convert apply the output format and rounding.
        reuse_block(blk, name, 'xbsIndex_r4/Mult', ...
          'latency', num2str(mult_latency), 'precision', 'Full', ...
          'use_behavioral_HDL', use_behavioral_HDL, 'use_embedded', use_embedded, ...
          'Position', position);
        cast_name = [name, '_cast'];
        reuse_block(blk, cast_name, 'xbsIndex_r4/Convert', ...
          'arith_type', convert_types{type_out(index)+1}, ...
          'n_bits', num2str(n_bits_out(index)), 'bin_pt', num2str(bin_pt_out(index)), ...
          'quantization', quant, 'overflow', of, ...
          'latency', '0', 'en', 'off', 'pipeline', 'on', ...
          'Position', [position(3)+10, position(2), position(3)+40, position(4)]);
      else
        reuse_block(blk, name, 'xbsIndex_r4/Mult', ...
          'latency', num2str(mult_latency), 'precision', 'User Defined', ...
          'n_bits', num2str(n_bits_out(index)), 'bin_pt', num2str(bin_pt_out(index)), ...
          'arith_type', arith_type, 'quantization', quant, 'overflow', of, ...
          'use_behavioral_HDL', use_behavioral_HDL, 'use_embedded', use_embedded, ...
          'Position', position);
      end
      add_line(blk, a_input, [name, '/1']);
      add_line(blk, b_input, [name, '/2']);
      product_sources{index} = [name, '/1'];
      if ~isempty(cast_name)
        add_line(blk, product_sources{index}, [cast_name, '/1']);
        product_sources{index} = [cast_name, '/1'];
      end
    end
    ypos_tmp = ypos_tmp + mult_d;
    clog('done', log_group);
  end

  misc_source = 'misci/1';
  if strcmp(misc, 'on')
    latency = replication_latency + mult_latency;
    if complex_product
      latency = latency + in_latency + add_latency + interstage_latency;
      if ~floating_point, latency = latency + conv_latency; end
    end
    if latency > 0
      ypos_tmp = ypos + mult_d*(compb+compa) + 2*yinc;
      reuse_block(blk, 'dmisc', 'xbsIndex_r4/Delay', ...
        'latency', num2str(latency), 'reg_retiming', 'on', ...
        'Position', [xpos-del_w/2 ypos_tmp-del_d/2 xpos+del_w/2 ypos_tmp+del_d/2]);
      add_line(blk, misc_source, 'dmisc/1');
      misc_source = 'dmisc/1';
    end
  end

  %%%%%%%%%%%%%%
  % bus create %
  %%%%%%%%%%%%%%
  xpos = xpos + xinc + mult_d/2;
  ypos_tmp = ypos + mult_d*compo/2; %reset ypos
 
  reuse_block(blk, 'a*b_bussify', 'casper_library_flow_control/bus_create', ...
    'inputNum', num2str(compo), ...
    'Position', [xpos-bus_create_w/2 ypos_tmp-mult_d*compo/2 xpos+bus_create_w/2 ypos_tmp+mult_d*compo/2]);
  
  if floating_point == 1
      for index = 1:compo

          reint_name_out = ['reint_out',num2str(index)];
                  
          % Insert reinterpret block 
          reuse_block(blk, reint_name_out, 'xbsIndex_r4/Reinterpret', ...
          'force_arith_type', 'on', ...
          'arith_type', 'Unsigned', ...
          'force_bin_pt', 'on', ...
          'bin_pt',num2str(0), ...
          'Position', [100 200 120 220]);
          add_line(blk, product_sources{index}, [reint_name_out,'/1']);
          
          add_line(blk, [reint_name_out,'/1'], ['a*b_bussify/',num2str(index)]); 
      end     
  else
      for index = 1:compo
          add_line(blk, product_sources{index}, ['a*b_bussify/',num2str(index)]);
      end
  end


  %%%%%%%%%%%%%%%%%
  % output port/s %
  %%%%%%%%%%%%%%%%%

  ypos_tmp = ypos + mult_d*compo/2;
  xpos = xpos + xinc + bus_create_w/2;
  reuse_block(blk, 'a*b', 'built-in/outport', ...
    'Port', '1', 'Position', [xpos-port_w/2 ypos_tmp-port_d/2 xpos+port_w/2 ypos_tmp+port_d/2]);
  add_line(blk, ['a*b_bussify/1'], ['a*b/1']);
  ypos_tmp = ypos_tmp + yinc + port_d;  

  ypos_tmp = ypos + mult_d*(compb+compa) + 2*yinc;
  if strcmp(misc, 'on')
    reuse_block(blk, 'misco', 'built-in/outport', ...
      'Port', '2', 'Position', [xpos-port_w/2 ypos_tmp-port_d/2 xpos+port_w/2 ypos_tmp+port_d/2]);
    add_line(blk, misc_source, 'misco/1');
  end

  % When finished drawing blocks and lines, remove all unused blocks.
  clean_blocks(blk);

  save_state(blk, drawing_args, 'defaults', defaults, varargin{:});

  clog('exiting bus_mult_init', {log_group, 'trace'});

end %function bus_mult_init

function labels = fp_cmult_labels(saved, count)
  % Use the saved label for each lane, cycling shorter vectors. The default
  % child label is code zero for either policy when a saved edit has no label.
  labels = zeros(1, count);
  if (isnumeric(saved) || islogical(saved)) && isreal(saved) && isvector(saved) && ~isempty(saved)
    row = reshape(double(saved), 1, []);
    selected = row(1 + mod(0:count-1, numel(row)));
    valid = ismember(selected, 0:2);
    labels(valid) = selected(valid);
  end
end

function depth = stage_depth(value, field)
  validateattributes(value, {'numeric', 'logical'}, {'scalar', 'real', 'integer', 'nonnegative', 'finite'}, ...
    mfilename, field);
  depth = double(value);
end

function check_cmult_point(widths, points, selected, operand)
  invalid = find(selected & (double(points) > double(widths)), 1);
  if ~isempty(invalid)
    error('Signed cmult %s binary point exceeds width at output lane %d', operand, invalid);
  end
end

function check_selector(values, field, codes)
  invalid = find(~ismember(values, codes), 1);
  if ~isempty(invalid)
    error('Invalid %s at lane %d: %g', field, invalid, values(invalid));
  end
end

function check_boolean_format(widths, points, types, operand)
  invalid = find(types == 2 & (widths ~= 1 | points ~= 0), 1);
  if ~isempty(invalid)
    error('Boolean operand %s at lane %d requires width 1 and binary point 0', operand, invalid);
  end
end

function [copies, sources] = lane_sources(lanes, outputs, fanout, complex_operand, pair_gains)
  if pair_gains
    % Keep the legacy gain order for intact pairs. At a split pair use the
    % second gain, and group single-read runs into pairs before selecting gains.
    legacy_copies = ceil(outputs/(lanes*fanout));
    reads_per_gain = max(2, ceil(outputs/(lanes*legacy_copies)));
    gains = mod(floor((1:2:outputs-1)/reads_per_gain), lanes)+1;
    gains = repelem(gains, 2);

    reads = zeros(1, lanes);
    sources = zeros(1, outputs);
    for index = 1:outputs
      gain = gains(index);
      replica = floor(reads(gain)/fanout);
      sources(index) = gain + replica*lanes;
      reads(gain) = reads(gain)+1;
    end
    copies = ceil(max(reads)/fanout);
  else
    if complex_operand
      fanout = max(1, floor(fanout/2)*2);
    end
    copies = ceil(outputs/(lanes*fanout));
    sources = mod(0:outputs-1, lanes*copies)+1;
  end
end

function source = reinterpret_float(blk, name, input, frac_width, position)
  reuse_block(blk, name, 'xbsIndex_r4/Reinterpret', ...
    'force_arith_type', 'on', 'arith_type', 'Floating-point', ...
    'force_bin_pt', 'on', 'bin_pt', num2str(frac_width), 'Position', position);
  add_line(blk, input, [name, '/1']);
  source = [name, '/1'];
end

function source = typed_complex_product(blk, name, a_input, b_input, a_format, b_format, ...
    out_format, delays, use_behavioral_HDL, use_embedded, quant, overflow, position)
  input_latency = delays(1);
  mult_latency = delays(2);
  pipeline_latency = delays(3);
  add_latency = delays(4);
  conv_latency = delays(5);
  a_parts = signed_components(blk, [name, '_split_a'], a_input, a_format, input_latency, position);
  b_parts = signed_components(blk, [name, '_split_b'], b_input, b_format, input_latency, position+[0 55 0 55]);

  % rr, ii, ri, ir. Widened signed operands keep both sum and difference exact.
  a_indices = [1 2 1 2];
  b_indices = [1 2 2 1];
  products = cell(1, 4);
  for index = 1:4
    mult = [name, '_product', num2str(index)];
    offset = 45*(index-1);
    reuse_block(blk, mult, 'xbsIndex_r4/Mult', ...
      'latency', num2str(mult_latency), 'precision', 'Full', 'en', 'off', ...
      'use_behavioral_HDL', use_behavioral_HDL, 'use_embedded', use_embedded, ...
      'Position', position+[155 offset 155 offset]);
    add_line(blk, a_parts{a_indices(index)}, [mult, '/1']);
    add_line(blk, b_parts{b_indices(index)}, [mult, '/2']);
    products{index} = [mult, '/1'];
    if pipeline_latency > 0
      pipe = [mult, '_pipe'];
      reuse_block(blk, pipe, 'casper_library_delays/pipeline', ...
        'csp_latency', num2str(pipeline_latency), 'Position', position+[210 offset 210 offset]);
      add_line(blk, products{index}, [pipe, '/1']);
      products{index} = [pipe, '/1'];
    end
  end

  modes = {'Subtraction', 'Addition'};
  arith_types = {'Unsigned', 'Signed  (2''s comp)'};
  pack = [name, '_pack'];
  reuse_block(blk, pack, 'casper_library_flow_control/bus_create', ...
    'inputNum', '2', 'Position', position+[400 25 400 25]);
  for index = 1:2
    suffix = num2str(index);
    sum_name = [name, '_sum', suffix];
    convert = [name, '_convert', suffix];
    offset = 90*(index-1);
    reuse_block(blk, sum_name, 'xbsIndex_r4/AddSub', ...
      'mode', modes{index}, 'latency', num2str(add_latency), 'en', 'off', ...
      'use_behavioral_HDL', 'on', 'pipelined', 'on', 'precision', 'Full', ...
      'Position', position+[270 offset 270 offset]);
    add_line(blk, products{2*index-1}, [sum_name, '/1']);
    add_line(blk, products{2*index}, [sum_name, '/2']);
    reuse_block(blk, convert, 'xbsIndex_r4/Convert', ...
      'arith_type', arith_types{out_format(3)+1}, 'n_bits', num2str(out_format(1)), ...
      'bin_pt', num2str(out_format(2)), 'quantization', quant, 'overflow', overflow, ...
      'pipeline', 'on', 'latency', num2str(conv_latency), 'Position', position+[335 offset 335 offset]);
    add_line(blk, [sum_name, '/1'], [convert, '/1']);
    add_line(blk, [convert, '/1'], [pack, '/', suffix]);
  end
  source = [pack, '/1'];
end

function parts = signed_components(blk, name, input, format, latency, position)
  if latency > 0
    delay = [name, '_delay'];
    reuse_block(blk, delay, 'xbsIndex_r4/Delay', ...
      'latency', num2str(latency), 'reg_retiming', 'on', ...
      'Position', position+[-55 0 -55 0]);
    add_line(blk, input, [delay, '/1']);
    input = [delay, '/1'];
  end
  reuse_block(blk, name, 'casper_library_flow_control/bus_expand', ...
    'mode', 'divisions of equal size', 'outputNum', '2', ...
    'outputWidth', num2str(format(1)), 'outputBinaryPt', num2str(format(2)), ...
    'outputArithmeticType', num2str(format(3)), 'show_format', 'on', ...
    'outputToWorkspace', 'off', 'variablePrefix', '', 'outputToModelAsWell', 'on', ...
    'Position', position);
  add_line(blk, input, [name, '/1']);
  parts = {[name, '/1'], [name, '/2']};
  if format(3) ~= 1
    for index = 1:2
      convert = [name, '_signed', num2str(index)];
      offset = 25*(index-1);
      reuse_block(blk, convert, 'xbsIndex_r4/Convert', ...
        'arith_type', 'Signed  (2''s comp)', 'n_bits', num2str(format(1)+1), ...
        'bin_pt', num2str(format(2)), 'quantization', 'Truncate', 'overflow', 'Wrap', ...
        'latency', '0', 'Position', position+[65 offset 65 offset]);
      add_line(blk, parts{index}, [convert, '/1']);
      parts{index} = [convert, '/1'];
    end
  end
end
