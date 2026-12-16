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

function cmult_init(blk, varargin)
% Configure a cmult block.
%
% cmult_init(blk, n_bits_b, bin_pt_b, n_bits_w, bin_pt_w, ...
%          n_bits_bw, bin_pt_bw, quantization, overflow, ...
%          mult_latency, add_latency)
%
% blk = Block to configure
% n_bits_X = Number of bits for port X.
%            Assumed equal for both components.
% bin_pt_X = Binary Point for port X.
%            Assumed equal for both components.
% quantization = Quantization mode
%                1 = 'Truncate'
%                2 = 'Round  (unbiased: +/- Inf)'
%                3 = 'Round  (unbiased: Even Values)'
% overflow - Overflow mode
%            1 = 'Wrap'
%            2 = 'Saturate'
% mult_latency = Latency to use for the underlying real multipliers.
% add_latency = Latency to use for the underlying real adders.
% conjugated = Whether to conjugate the 'b' input.

  % Set default vararg values.
  % reg_retiming is not an actual parameter of this block, but it is included
  % in defaults so that same_state will return false for blocks drawn prior to
  % adding reg_retiming='on' to some of the underlying Delay blocks.
  defaults = { ...
    'n_bits_a', 18, ...
    'bin_pt_a', 17, ...
    'n_bits_b', 18, ...
    'bin_pt_b', 17, ...
    'n_bits_ab', 37, ...
    'bin_pt_ab', 14, ...
    'quantization', 'Truncate', ...
    'overflow', 'Wrap', ...
    'floating_point', '0', ...
    'float_type', 'single', ...
    'exp_width', 8, ...
    'frac_width', 24, ...      
    'mult_latency', 3, ...
    'add_latency', 1, ...
    'conv_latency', 1, ...
    'in_latency', 0, ...
    'pipeline_cmult_en', 'off', ...
    'pipeline_latency', 2, ...
    'conjugated', 'off', ...
    'async', 'off', ...
    'pipelined_enable', 'on', ...
    'multiplier_implementation', 'behavioral HDL', ...
    'reg_retiming', 'on', ...
    'draw_version', 4, ...
  };

  floating_point            = get_var('floating_point', 'defaults', defaults, varargin{:});
  quantization              = get_var('quantization','defaults',defaults,varargin{:});
  overflow                  = get_var('overflow','defaults',defaults,varargin{:});
  mult_latency              = get_var('mult_latency','defaults',defaults,varargin{:});
  add_latency               = get_var('add_latency','defaults',defaults,varargin{:});
  conv_latency              = get_var('conv_latency','defaults',defaults,varargin{:});
  in_latency                = get_var('in_latency','defaults',defaults,varargin{:});
  pipeline_cmult_en         = get_var('pipeline_cmult_en', 'defaults', defaults, varargin{:});
  pipeline_latency          = get_var('pipeline_latency', 'defaults', defaults, varargin{:});  
  conjugated                = get_var('conjugated','defaults',defaults,varargin{:});
  async                     = get_var('async','defaults',defaults,varargin{:});
  pipelined_enable          = get_var('pipelined_enable','defaults',defaults,varargin{:});
  multiplier_implementation = get_var('multiplier_implementation','defaults',defaults,varargin{:});

  % Saved masks can supply evaluated checkbox/radio values or literal strings.
  floating_point = strcmp(floating_point, 'on') || strcmp(floating_point, '1') || ...
      isequal(floating_point, 1) || isequal(floating_point, true);
  pipeline_cmult_en = strcmp(pipeline_cmult_en, 'on') || strcmp(pipeline_cmult_en, '1') || ...
      isequal(pipeline_cmult_en, 1) || isequal(pipeline_cmult_en, true);

  empty_template = false;
  if floating_point
    float_type = get_var('float_type', 'defaults', defaults, varargin{:});
    if isequal(float_type, 2) || strcmp(float_type, 'custom')
      exp_width = get_var('exp_width', 'defaults', defaults, varargin{:});
      frac_width = get_var('frac_width', 'defaults', defaults, varargin{:});
      exp_width = mask_integer(exp_width, 'exp_width', 'positive');
      frac_width = mask_integer(frac_width, 'frac_width', 'positive');
    else
      exp_width = 8;
      frac_width = 24;
    end
    component_width = exp_width + frac_width;
    n_bits_a = component_width;
    n_bits_b = component_width;
    n_bits_ab = component_width;
    bin_pt_a = 0;
    bin_pt_b = 0;
  else
    % Either zero width selects the template, even if the other edit is empty.
    n_bits_a = get_var('n_bits_a', 'defaults', defaults, varargin{:});
    n_bits_b = get_var('n_bits_b', 'defaults', defaults, varargin{:});
    empty_template = ((isnumeric(n_bits_a) || islogical(n_bits_a)) && isequal(n_bits_a, 0)) || ...
                     ((isnumeric(n_bits_b) || islogical(n_bits_b)) && isequal(n_bits_b, 0));
    if ~empty_template
      n_bits_ab = get_var('n_bits_ab', 'defaults', defaults, varargin{:});
      bin_pt_a = get_var('bin_pt_a', 'defaults', defaults, varargin{:});
      bin_pt_b = get_var('bin_pt_b', 'defaults', defaults, varargin{:});
      bin_pt_ab = get_var('bin_pt_ab', 'defaults', defaults, varargin{:});
      n_bits_a = mask_integer(n_bits_a, 'n_bits_a', 'positive');
      n_bits_b = mask_integer(n_bits_b, 'n_bits_b', 'positive');
      n_bits_ab = mask_integer(n_bits_ab, 'n_bits_ab', 'positive');
      bin_pt_a = mask_integer(bin_pt_a, 'bin_pt_a', 'nonnegative', '<=', n_bits_a);
      bin_pt_b = mask_integer(bin_pt_b, 'bin_pt_b', 'nonnegative', '<=', n_bits_b);
      bin_pt_ab = mask_integer(bin_pt_ab, 'bin_pt_ab', 'nonnegative', '<=', n_bits_ab);
      sum_width = n_bits_a + n_bits_b + 1;
      sum_bin_pt = bin_pt_a + bin_pt_b;
    end
  end

  if ~empty_template
    pipelined_valid = strcmp(async, 'on') && strcmp(pipelined_enable, 'on');
    common_ce = strcmp(async, 'on') && ~pipelined_valid;
    mult_latency = mask_integer(mult_latency, 'mult_latency', 'nonnegative');
    add_latency = mask_integer(add_latency, 'add_latency', 'nonnegative');

    arithmetic_en = 'off';
    input_latency = 0;
    if common_ce
      arithmetic_en = 'on';
    else
      input_latency = mask_integer(in_latency, 'in_latency', 'nonnegative');
    end

    product_latency = 0;
    if pipeline_cmult_en && strcmp(multiplier_implementation, 'embedded multiplier core')
      product_latency = mask_integer(pipeline_latency, 'pipeline_latency', 'nonnegative');
    end

    output_conversion_latency = 0;
    if ~floating_point
      output_conversion_latency = mask_integer(conv_latency, 'conv_latency', 'nonnegative');
    end
    product_valid_latency = input_latency + mult_latency + product_latency;
    total_latency = product_valid_latency + add_latency + output_conversion_latency;
  end

  % The drawing hash can match even when an edit is a cell or fractional.
  if same_state(blk, 'defaults', defaults, varargin{:}), return, end

  % Detach now, and leave the mask active until the requested drawing is ready.
  munge_action = get_var('munge', varargin{:});
  apply_munge = any(strcmp(munge_action, {'dumbdown', 'unmask'}));
  munge_block(blk);

  % A failed redraw must not leave a cache hit for the old drawing.
  ud = get_param(blk, 'UserData');
  if isstruct(ud) && isfield(ud, 'state')
    ud.state = [];
    set_param(blk, 'UserData', ud);
  end
  delete_lines(blk);

  if empty_template
    clean_blocks(blk);
    set_param(blk, 'AttributesFormatString', '');
    if apply_munge
      munge_block(blk, 'munge', munge_action);
    end
    save_state(blk, 'defaults', defaults, varargin{:});
    return
  end

  %ports

  reuse_block(blk, 'a', 'built-in/Inport', 'Port', '1', 'Position', [5 148 35 162]);
  reuse_block(blk, 'b', 'built-in/Inport', 'Port', '2', 'Position', [5 333 35 347]);
 
  if strcmp(async, 'on')
    reuse_block(blk, 'en', 'built-in/Inport', 'Port', '3', 'Position', [5 478 35 492]);
    reuse_block(blk, 'en_bool', 'xbsIndex_r4/Slice', ...
      'boolean_output', 'on', 'nbits', '1', 'mode', 'Lower Bit Location + Width', ...
      'base0', 'LSB of Input', 'bit0', '0', 'Position', [90 475 125 495]);
    add_line(blk, 'en/1', 'en_bool/1');
  end
 
  %replication layer
 
  try
      get_param([blk,'/a_replicate'],'csp_latency');
  catch ME
      try
          update_casper_block([blk,'/a_replicate'])
          disp([ME.identifier,' ','Old 2016b bus_replicate block, upgrading to new toolflow'])
      catch ME
      end
  end
  
  reuse_block(blk, 'a_replicate', 'casper_library_bus/bus_replicate', ...
      'replication', '2', 'csp_latency', num2str(input_latency), 'misc', 'off', ...
      'Position', [90 143 125 167]);
  add_line(blk, 'a/1', 'a_replicate/1'); 
  
  try
      get_param([blk,'/b_replicate'],'csp_latency');
  catch ME
      try
          update_casper_block([blk,'/b_replicate'])
          disp([ME.identifier,' ','Old 2016b bus_replicate block, upgrading to new toolflow'])
      catch ME
      end
  end

  reuse_block(blk, 'b_replicate', 'casper_library_bus/bus_replicate', ...
      'replication', '2', 'csp_latency', num2str(input_latency), 'misc', 'off', ...
      'Position', [90 328 125 352]);
  add_line(blk, 'b/1', 'b_replicate/1'); 

      
  %bus_expand layer
  
  reuse_block(blk, 'a_expand', 'casper_library_flow_control/bus_expand', ...
      'mode', 'divisions of equal size', 'outputNum', '4', ...
      'outputWidth', mat2str(repmat(n_bits_a, 1, 4)), ...
      'outputBinaryPt', mat2str(repmat(bin_pt_a, 1, 4)), ...
      'outputArithmeticType', mat2str(ones(1,4)), ...
      'Position', [180 106 230 199]);
  add_line(blk, 'a_replicate/1', 'a_expand/1'); 
  
  reuse_block(blk, 'b_expand', 'casper_library_flow_control/bus_expand', ...
      'mode', 'divisions of equal size', 'outputNum', '4', ...
      'outputWidth', mat2str(repmat(n_bits_b, 1, 4)), ...
      'outputBinaryPt', mat2str(repmat(bin_pt_b, 1, 4)), ...
      'outputArithmeticType', mat2str(ones(1,4)), ...
      'Position', [180 291 230 384]);
  add_line(blk, 'b_replicate/1', 'b_expand/1'); 

  
  %multipliers
  
  if strcmp(multiplier_implementation, 'behavioral HDL')
    use_behavioral_HDL = 'on';
    use_embedded = 'off';
  else
    use_behavioral_HDL = 'off';
    if strcmp(multiplier_implementation, 'embedded multiplier core')
      use_embedded = 'on';
    elseif strcmp(multiplier_implementation, 'standard core')
      use_embedded = 'off';
    else
    end
  end
  
  if floating_point
      
      % Insert reinterpret block and connect to mult rere
      reuse_block(blk, 'reintp_aexp1', 'xbsIndex_r4/Reinterpret', ...
      'force_arith_type', 'on', ...
      'arith_type', 'Floating-point', ...
      'force_bin_pt', 'on', ...
      'bin_pt',num2str(frac_width), ...
      'Position', [100 200 120 220]);
      add_line(blk, 'a_expand/1', 'reintp_aexp1/1');
  
      % Insert reinterpret block and connect to mult rere
      reuse_block(blk, 'reintp_bexp1', 'xbsIndex_r4/Reinterpret', ...
      'force_arith_type', 'on', ...
      'arith_type', 'Floating-point', ...
      'force_bin_pt', 'on', ...
      'bin_pt',num2str(frac_width), ...
      'Position', [100 200 120 220]);
      add_line(blk, 'b_expand/1', 'reintp_bexp1/1');      

      reuse_block(blk, 'rere', 'xbsIndex_r4/Mult', ...
        'use_behavioral_HDL', use_behavioral_HDL, 'use_embedded', use_embedded, ...
        'en', arithmetic_en, 'latency', num2str(mult_latency), 'precision', 'Full', ...
        'Position', [290 102 340 153]);
      add_line(blk, 'reintp_aexp1/1', 'rere/1');
      add_line(blk, 'reintp_bexp1/1', 'rere/2');
      % ---
      
      % Insert reinterpret block and connect to mult rere
      reuse_block(blk, 'reintp_aexp2', 'xbsIndex_r4/Reinterpret', ...
      'force_arith_type', 'on', ...
      'arith_type', 'Floating-point', ...
      'force_bin_pt', 'on', ...
      'bin_pt',num2str(frac_width), ...
      'Position', [100 200 120 220]);
      add_line(blk, 'a_expand/2', 'reintp_aexp2/1');
  
      % Insert reinterpret block and connect to mult rere
      reuse_block(blk, 'reintp_bexp2', 'xbsIndex_r4/Reinterpret', ...
      'force_arith_type', 'on', ...
      'arith_type', 'Floating-point', ...
      'force_bin_pt', 'on', ...
      'bin_pt',num2str(frac_width), ...
      'Position', [100 200 120 220]);
      add_line(blk, 'b_expand/2', 'reintp_bexp2/1');   
      
      reuse_block(blk, 'imim', 'xbsIndex_r4/Mult', ...
        'use_behavioral_HDL', use_behavioral_HDL, 'use_embedded', use_embedded, ...
        'en', arithmetic_en, 'latency', num2str(mult_latency), 'precision', 'Full', ...
        'Position', [290 172 340 223]);
      add_line(blk, 'reintp_aexp2/1', 'imim/1');
      add_line(blk, 'reintp_bexp2/1', 'imim/2');
      % ---
      
      % Insert reinterpret block and connect to mult rere
      reuse_block(blk, 'reintp_aexp3', 'xbsIndex_r4/Reinterpret', ...
      'force_arith_type', 'on', ...
      'arith_type', 'Floating-point', ...
      'force_bin_pt', 'on', ...
      'bin_pt',num2str(frac_width), ...
      'Position', [100 200 120 220]);
      add_line(blk, 'a_expand/3', 'reintp_aexp3/1');
  
      % Insert reinterpret block and connect to mult rere
      reuse_block(blk, 'reintp_bexp3', 'xbsIndex_r4/Reinterpret', ...
      'force_arith_type', 'on', ...
      'arith_type', 'Floating-point', ...
      'force_bin_pt', 'on', ...
      'bin_pt',num2str(frac_width), ...
      'Position', [100 200 120 220]);
      add_line(blk, 'b_expand/3', 'reintp_bexp3/1');   
      
      % Insert reinterpret block and connect to mult rere
      reuse_block(blk, 'reintp_aexp4', 'xbsIndex_r4/Reinterpret', ...
      'force_arith_type', 'on', ...
      'arith_type', 'Floating-point', ...
      'force_bin_pt', 'on', ...
      'bin_pt',num2str(frac_width), ...
      'Position', [100 200 120 220]);
      add_line(blk, 'a_expand/4', 'reintp_aexp4/1');      

      % Insert reinterpret block and connect to mult rere
      reuse_block(blk, 'reintp_bexp4', 'xbsIndex_r4/Reinterpret', ...
      'force_arith_type', 'on', ...
      'arith_type', 'Floating-point', ...
      'force_bin_pt', 'on', ...
      'bin_pt',num2str(frac_width), ...
      'Position', [100 200 120 220]);
      add_line(blk, 'b_expand/4', 'reintp_bexp4/1');  
      
      reuse_block(blk, 'imre', 'xbsIndex_r4/Mult', ...
        'use_behavioral_HDL', use_behavioral_HDL, 'use_embedded', use_embedded, ...
        'en', arithmetic_en, 'latency', num2str(mult_latency), 'precision', 'Full', ...
        'Position', [290 267 340 318]);
        %add_line(blk, 'reintp_aexp3/1', 'reim/1');
       add_line(blk, 'reintp_aexp4/1', 'imre/1');      
       add_line(blk, 'reintp_bexp3/1', 'imre/2');
      % ---
     

      reuse_block(blk, 'reim', 'xbsIndex_r4/Mult', ...
        'use_behavioral_HDL', use_behavioral_HDL, 'use_embedded', use_embedded, ...
        'en', arithmetic_en, 'latency', num2str(mult_latency), 'precision', 'Full', ...
        'Position', [290 337 340 388]);
      %add_line(blk, 'reintp_aexp4/1', 'imre/1');
      add_line(blk, 'reintp_aexp3/1', 'reim/1');
      add_line(blk, 'reintp_bexp4/1', 'reim/2');     
      
  else
      reuse_block(blk, 'rere', 'xbsIndex_r4/Mult', ...
        'use_behavioral_HDL', use_behavioral_HDL, 'use_embedded', use_embedded, ...
        'en', arithmetic_en, 'latency', num2str(mult_latency), 'precision', 'Full', ...
        'Position', [290 102 340 153]);
      add_line(blk, 'a_expand/1', 'rere/1');
      add_line(blk, 'b_expand/1', 'rere/2');

      reuse_block(blk, 'imim', 'xbsIndex_r4/Mult', ...
        'use_behavioral_HDL', use_behavioral_HDL, 'use_embedded', use_embedded, ...
        'en', arithmetic_en, 'latency', num2str(mult_latency), 'precision', 'Full', ...
        'Position', [290 172 340 223]);
      add_line(blk, 'a_expand/2', 'imim/1');
      add_line(blk, 'b_expand/2', 'imim/2');

      reuse_block(blk, 'imre', 'xbsIndex_r4/Mult', ...
        'use_behavioral_HDL', use_behavioral_HDL, 'use_embedded', use_embedded, ...
        'en', arithmetic_en, 'latency', num2str(mult_latency), 'precision', 'Full', ...
        'Position', [290 267 340 318]);
      add_line(blk, 'a_expand/4', 'imre/1');
      add_line(blk, 'b_expand/3', 'imre/2');

      reuse_block(blk, 'reim', 'xbsIndex_r4/Mult', ...
        'use_behavioral_HDL', use_behavioral_HDL, 'use_embedded', use_embedded, ...
        'en', arithmetic_en, 'latency', num2str(mult_latency), 'precision', 'Full', ...
        'Position', [290 337 340 388]);
      add_line(blk, 'a_expand/3', 'reim/1');
      add_line(blk, 'b_expand/4', 'reim/2');    
  end

  products = {'rere', 'imim', 'imre', 'reim'};
  product_sources = strcat(products, '/1');
  for k = 1:numel(products)
    if common_ce
      add_line(blk, 'en_bool/1', [products{k}, '/3']);
    end
    if product_latency > 0
      pipeline = ['pipeline', num2str(k - 1)];
      y = 115 + 77 * (k - 1);
      position = [365 y 415 y+20];
      if common_ce
        reuse_block(blk, pipeline, 'xbsIndex_r4/Delay', ...
          'ShowName', 'off', 'Position', position, 'reg_retiming', 'off', ...
          'en', 'on', 'latency', num2str(product_latency));
        add_line(blk, 'en_bool/1', [pipeline, '/2']);
      else
        reuse_block(blk, pipeline, 'casper_library_delays/pipeline', ...
          'ShowName', 'off', 'Position', position, ...
          'csp_latency', num2str(product_latency));
      end
      add_line(blk, product_sources{k}, [pipeline, '/1']);
      product_sources{k} = [pipeline, '/1'];
    end
  end

  reuse_block(blk, 'addsub_re', 'xbsIndex_r4/AddSub', ...
    'en', arithmetic_en, 'use_behavioral_HDL', 'on', 'pipelined', 'on', ...
    'latency', num2str(add_latency), 'use_rpm', 'on', 'precision', 'Full', ...
    'Position', [445 94 495 236]);
  add_line(blk, product_sources{1}, 'addsub_re/1');
  add_line(blk, product_sources{2}, 'addsub_re/2');

  reuse_block(blk, 'addsub_im', 'xbsIndex_r4/AddSub', ...
    'en', arithmetic_en, 'use_behavioral_HDL', 'on', 'pipelined', 'on', ...
    'latency', num2str(add_latency), 'use_rpm', 'on', 'precision', 'Full', ...
    'Position', [445 259 495 401]);
  add_line(blk, product_sources{3}, 'addsub_im/1');
  add_line(blk, product_sources{4}, 'addsub_im/2');

  if common_ce
    add_line(blk, 'en_bool/1', 'addsub_re/3');
    add_line(blk, 'en_bool/1', 'addsub_im/3');
  end

  % Set conjugation mode.
  if strcmp(conjugated, 'on')
    set_param([blk, '/addsub_re'], 'mode', 'Addition');
    set_param([blk, '/addsub_im'], 'mode', 'Subtraction');
  else
    set_param([blk, '/addsub_re'], 'mode', 'Subtraction');
    set_param([blk, '/addsub_im'], 'mode', 'Addition');
  end
  
  % In pipelined-valid mode the arithmetic advances every clock.
  valid_source = 'en_bool/1';
  if pipelined_valid && product_valid_latency > 0
    reuse_block(blk, 'valid_products', 'xbsIndex_r4/Delay', ...
      'en', 'off', 'latency', num2str(product_valid_latency), 'reg_retiming', 'on', ...
      'Position', [365 475 415 495]);
    add_line(blk, valid_source, 'valid_products/1');
    valid_source = 'valid_products/1';
  end
  if pipelined_valid && add_latency > 0
    reuse_block(blk, 'valid_sum', 'xbsIndex_r4/Delay', ...
      'en', 'off', 'latency', num2str(add_latency), 'reg_retiming', 'on', ...
      'Position', [465 475 515 495]);
    add_line(blk, valid_source, 'valid_sum/1');
    valid_source = 'valid_sum/1';
  end

%code below taken from original cmult_init script but unsure of what is supposed to happen 
%  % If overflow mode is "wrap", do the wrap for free in the multipliers
%  % and post-multiply adders to save bits.
%  wrapables={'rere', 'imim', 'imre', 'reim', 'addsub_re', 'addsub_im'};
%  if overflow == 1,
%    bin_pt_wrap=bin_pt_b+bin_pt_a;
%    n_bits_wrap=(n_bits_ab-bin_pt_ab)+bin_pt_wrap;

%    for name=wrapables
%      set_param([blk,'/',name{1}], ...
%        'precision',    'User Defined', ...
%        'arith_type',   'Signed  (2''s comp)', ...
%        'n_bits',        num2str(n_bits_wrap), ...
%        'bin_pt',        num2str(bin_pt_wrap), ...
%        'quantization', 'Truncate', ...
%        'overflow',     'Wrap');
%    end
%  else
%    for name=wrapables
%      set_param([blk, '/', name{1}], 'precision', 'Full');
%    end
%  end

  if floating_point
      % Insert reinterpret block and connect to ri_to_c
      reuse_block(blk, 'reintp_a', 'xbsIndex_r4/Reinterpret', ...
      'force_arith_type', 'on', ...
      'arith_type', 'Unsigned', ...
      'force_bin_pt', 'on', ...
      'bin_pt',num2str(0), ...
      'Position', [100 200 120 220]);
      add_line(blk, 'addsub_re/1', 'reintp_a/1');     
      
      
      reuse_block(blk, 'reintp_b', 'xbsIndex_r4/Reinterpret', ...
      'force_arith_type', 'on', ...
      'arith_type', 'Unsigned', ...
      'force_bin_pt', 'on', ...
      'bin_pt',num2str(0), ...
      'Position', [100 200 120 220]);
      add_line(blk, 'addsub_im/1', 'reintp_b/1');    
      
     
      % output ports

      reuse_block(blk, 'ri_to_c', 'casper_library_misc/ri_to_c', ...
              'Position', [660 229 700 271]);
      set_param([blk, '/ri_to_c'], 'LinkStatus', 'inactive');
      add_line(blk,'reintp_a/1','ri_to_c/1');
      add_line(blk,'reintp_b/1','ri_to_c/2');
      
  else
      sums = {'addsub_re/1', 'addsub_im/1'};
      if pipelined_valid && strcmp(overflow, 'Flag as error')
        % A discarded sum must not trigger a conversion overflow.
        reuse_block(blk, 'invalid_sum', 'xbsIndex_r4/Constant', ...
          'arith_type', 'Signed (2''s comp)', 'const', '0', ...
          'n_bits', num2str(sum_width), ...
          'bin_pt', num2str(sum_bin_pt), 'Position', [455 435 495 455]);
        for k = 1:numel(sums)
          mux = ['valid_mux', num2str(k)];
          y = 152 + 165 * (k - 1);
          reuse_block(blk, mux, 'xbsIndex_r4/Mux', ...
            'inputs', '2', 'en', 'off', 'latency', '0', 'precision', 'Full', ...
            'Position', [530 y 565 y+35]);
          add_line(blk, valid_source, [mux, '/1']);
          add_line(blk, 'invalid_sum/1', [mux, '/2']);
          add_line(blk, sums{k}, [mux, '/3']);
          sums{k} = [mux, '/1'];
        end
      end

      %convert
      reuse_block(blk, 'convert_re', 'xbsIndex_r4/Convert', ...
        'en', arithmetic_en, 'n_bits', num2str(n_bits_ab), 'bin_pt', num2str(bin_pt_ab), ...
        'quantization', quantization, 'overflow', overflow, 'pipeline', 'on', ...
        'latency', num2str(output_conversion_latency), 'Position', [595 152 640 183]);
      add_line(blk, sums{1}, 'convert_re/1');

      reuse_block(blk, 'convert_im', 'xbsIndex_r4/Convert', ...
        'en', arithmetic_en, 'n_bits', num2str(n_bits_ab), 'bin_pt', num2str(bin_pt_ab), ...
        'quantization', quantization, 'overflow', overflow, 'pipeline', 'on', ...
         'latency', num2str(output_conversion_latency), 'Position', [595 317 640 348]);
      add_line(blk, sums{2}, 'convert_im/1');
      
      
      if common_ce
        add_line(blk, 'en_bool/1', 'convert_re/2');
        add_line(blk, 'en_bool/1', 'convert_im/2');
      end

      if pipelined_valid && output_conversion_latency > 0
        reuse_block(blk, 'den', 'xbsIndex_r4/Delay', ...
          'en', 'off', 'latency', num2str(output_conversion_latency), 'reg_retiming', 'on', ...
          'Position', [600 475 635 495]);
        add_line(blk, valid_source, 'den/1');
        valid_source = 'den/1';
      end

      % output ports

      reuse_block(blk, 'ri_to_c', 'casper_library_misc/ri_to_c', ...
              'Position', [660 229 700 271]);
      set_param([blk, '/ri_to_c'], 'LinkStatus', 'inactive');
      add_line(blk,'convert_re/1','ri_to_c/1');
      add_line(blk,'convert_im/1','ri_to_c/2');
  end

  reuse_block(blk, 'ab', 'built-in/Outport', ...
          'Port', '1', ...
          'Position', [745 243 775 257]);
  add_line(blk,'ri_to_c/1','ab/1');

  if pipelined_valid
    reuse_block(blk, 'dvalid', 'built-in/Outport', ...
      'Port', '2', ...
      'Position', [745 438 775 452]);
    add_line(blk, valid_source, 'dvalid/1');
  end

  clean_blocks(blk);

  % Set attribute format string (block annotation)
  latency_unit = '';
  if common_ce
    latency_unit = ' enabled clocks';
  end
  if floating_point
    annotation = sprintf('%d-bit float (%d exponent, %d fraction)\nLatency=%d%s', ...
      n_bits_ab, exp_width, frac_width, total_latency, latency_unit);
  else
    annotation = sprintf('%d_%d * %d_%d ==> %d_%d\n%s, %s\nLatency=%d%s', ...
      n_bits_a,bin_pt_a,n_bits_b,bin_pt_b,n_bits_ab,bin_pt_ab,quantization,overflow,total_latency,latency_unit);
  end
  set_param(blk,'AttributesFormatString',annotation);

  if apply_munge
    munge_block(blk, 'munge', munge_action);
  end
  save_state(blk, 'defaults', defaults, varargin{:});

