% coeff_gen_init(blk, varargin)
%
% blk = The block to configure
% varargin = {'varname', 'value, ...} pairs
%
%
%
%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%
%                                                                             %
%   SKA Africa                                                                %
%   http://www.kat.ac.za                                                      %
%   Copyright (C) 2009, 2013 Andrew Martens                                   %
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

function coeff_gen_init(blk, varargin)
  
  clog('entering coeff_gen_init.m',{'trace', 'coeff_gen_init_debug'});
  FFTSize = 6;

  % Set default vararg values.
  % reg_retiming is not an actual parameter of this block, but it is included
  % in defaults so that same_state will return false for blocks drawn prior to
  % adding reg_retiming='on' to some of the underlying Delay blocks.
  defaults = { ...
    'drawing_version', 8, ...
    'FFTSize', FFTSize, ...
    'Coeffs', 4, ...%bit_rev([0:2^(FFTSize-1)-1],FFTSize-1), ...
    'coeff_bit_width', 18, ...
    'StepPeriod', 0, ...
    'async', 'off', ...
    'misc', 'off', ...
    'bram_latency', 2, ...
    'mult_latency', 2, ...
    'add_latency', 1, ...
    'conv_latency', 2, ...
    'coeffs_bit_limit', 8, ...
    'coeff_sharing', 'on', ...
    'coeff_decimation', 'on', ...
    'coeff_generation', 'on', ...
    'cal_bits', 1, ...
    'floating_point', 'off', ...
    'float_type', 'single', ...
    'exp_width', 8, ...
    'frac_width', 24, ...      
    'n_bits_rotation', 25, ...
    'quantization', 'Round  (unbiased: Even Values)', ...
    'reg_retiming', 'on', ...
    'init_version', 4, ...
  };
  state_args = {'defaults', defaults, 'vmc_parameter_version', 3, varargin{:}};

  check_mask_type(blk, 'coeff_gen');
  if same_state(blk, state_args{:}), return, end
  clog('coeff_gen_init post same_state',{'trace', 'coeff_gen_init_debug'});

  % Normalize local arithmetic operands while preserving the saved mask arguments.
  FFTSize           = double(get_var('FFTSize', 'defaults', defaults, varargin{:}));
  Coeffs            = double(get_var('Coeffs', 'defaults', defaults, varargin{:}));
  coeff_bit_width   = double(get_var('coeff_bit_width', 'defaults', defaults, varargin{:}));
  StepPeriod        = double(get_var('StepPeriod', 'defaults', defaults, varargin{:}));
  async             = get_var('async', 'defaults', defaults, varargin{:});
  misc              = get_var('misc', 'defaults', defaults, varargin{:});
  bram_latency      = double(get_var('bram_latency', 'defaults', defaults, varargin{:}));
  mult_latency      = double(get_var('mult_latency', 'defaults', defaults, varargin{:}));
  add_latency       = double(get_var('add_latency', 'defaults', defaults, varargin{:}));
  conv_latency      = double(get_var('conv_latency', 'defaults', defaults, varargin{:}));
  coeffs_bit_limit  = double(get_var('coeffs_bit_limit', 'defaults', defaults, varargin{:}));
  coeff_sharing     = get_var('coeff_sharing', 'defaults', defaults, varargin{:});
  coeff_decimation  = get_var('coeff_decimation', 'defaults', defaults, varargin{:});
  coeff_generation  = get_var('coeff_generation', 'defaults', defaults, varargin{:});
  cal_bits          = double(get_var('cal_bits', 'defaults', defaults, varargin{:}));
  n_bits_rotation   = get_var('n_bits_rotation', 'defaults', defaults, varargin{:});
  floating_point    = get_var('floating_point', 'defaults', defaults, varargin{:});
  float_type        = get_var('float_type', 'defaults', defaults, varargin{:});
  exp_width         = double(get_var('exp_width', 'defaults', defaults, varargin{:}));
  frac_width        = double(get_var('frac_width', 'defaults', defaults, varargin{:}));
  quantization      = get_var('quantization', 'defaults', defaults, varargin{:});

  decimation_limit_bits = 6; %do not allow decimation below this many coefficients

  % Default case for library storage.
  if FFTSize == 0
    munge_block(blk, varargin{:});
    delete_lines(blk);
    clean_blocks(blk);
    set_param(blk, 'AttributesFormatString', '');
    save_state(blk, state_args{:});
    clog('exiting coeff_gen_init',{'coeff_gen_init_debug','trace'});
    return;
  end

  % The parent can receive evaluated mask values or their dialog tokens.
  float_enable = 'off';
  float_type_sel = 'single';
  if isequal(floating_point, 1) || any(strcmpi(floating_point, {'on', '1'}))
    float_enable = 'on';
    if isequal(float_type, 2) || any(strcmpi(float_type, {'custom', '2'}))
      float_type_sel = 'custom';
    end
  end
  if strcmp(float_type_sel, 'single')
    exp_width = 8;
    frac_width = 24;
  end
  floating_point = strcmp(float_enable, 'on');
  FFTSize = double(FFTSize);
  Coeffs = double(Coeffs);
  % The oscillator keeps the fixed internal width; a floating output widens the result.
  osc_coeff_bit_width = coeff_bit_width;
  float_format = {};
  if strcmp(float_enable, 'on')
    coeff_bit_width = double(exp_width) + double(frac_width);
    % VMC checks the display mode and fixed width fields even in floating mode.
    float_precision = 'Single';
    float_format = {'gui_display_data_type', 'Floating-point', ...
        'arith_type', 'Floating-point', 'preci_type', 'Single', ...
        'exp_width', '8', 'frac_width', '24', 'n_bits', '32', 'bin_pt', '0'};
    if strcmp(float_type_sel, 'custom')
      float_precision = 'Custom';
      float_format = {'gui_display_data_type', 'Floating-point', ...
          'arith_type', 'Floating-point', 'preci_type', 'Custom', ...
          'exp_width', num2str(exp_width), 'frac_width', num2str(frac_width), ...
          'n_bits', num2str(coeff_bit_width), 'bin_pt', '0'};
    end
  end

  % Validate the coefficient progression before replacing a saved drawing.
  vlen = numel(Coeffs);
  [lookup_latency, inorder, phase_indices, pipeline_delay_bits, multiple_bits] = ...
      coeff_gen_timing(Coeffs, FFTSize, StepPeriod, coeff_generation, cal_bits, ...
          bram_latency, mult_latency, add_latency, conv_latency, floating_point, osc_coeff_bit_width, n_bits_rotation);
  phase_steps_bits = log2(vlen);
  phase_offset_fraction = phase_indices(1) / 2^FFTSize;

  munge_block(blk, varargin{:});
  delete_lines(blk);

  %%%%%%%%%
  % ports %
  %%%%%%%%%

  reuse_block(blk, 'rst', 'built-in/inport', 'Port', '1', 'Position', [25 48 55 62]);

  reuse_block(blk, 'ri_to_c', 'casper_library_misc/ri_to_c', 'Position', [395 54 435 96]);
  reuse_block(blk, 'w', 'built-in/outport', 'Port', '1', 'Position', [490 68 520 82]);
  coefficient_src = 'ri_to_c/1';

  port_offset = 1;
  if strcmp(async, 'on'),
    reuse_block(blk, 'en', 'built-in/inport', 'Port', '2', 'Position', [25 198 55 212]);
    reuse_block(blk, 'dvalid', 'built-in/outport', 'Port', '2', 'Position', [490 198 520 212]);

    port_offset = 2;  
  end %if async

  if strcmp(misc, 'on'),
    reuse_block(blk, 'misci', 'built-in/inport', 'Port', num2str(port_offset+1), 'Position', [25 248 55 262]);
    reuse_block(blk, 'misco', 'built-in/outport', 'Port', num2str(port_offset+1), 'Position', [490 248 520 262]);
  end

  % Static coefficients.
  if vlen == 1
    reuse_block(blk, 'Terminator', 'built-in/Terminator', 'Position', [75 45 95 65]);
    add_line(blk, 'rst/1', 'Terminator/1');

    coefficient = coefficient_values(phase_offset_fraction);
    if floating_point
      constant_type = float_format;
    else
      grid = 2^(coeff_bit_width-1);
      coefficient = complex(round(real(coefficient)*grid), round(imag(coefficient)*grid)) / grid;
      constant_type = {'gui_display_data_type', 'Fixed-point', 'arith_type', 'Signed (2''s comp)', ...
          'n_bits', num2str(coeff_bit_width), 'bin_pt', num2str(coeff_bit_width-1)};
    end

    % ri_to_c packs the real bits above the imaginary bits.
    if ~floating_point && coeff_bit_width > 53
      draw_wide_constant(blk, 'real', real(coefficient), coeff_bit_width, 1);
      draw_wide_constant(blk, 'imaginary', imag(coefficient), coeff_bit_width, 2);
    else
      if ~floating_point
        rail = 1 - 2^(1-coeff_bit_width);
        coefficient = complex(min(rail, real(coefficient)), min(rail, imag(coefficient)));
      end
      reuse_block(blk, 'real', 'xbsIndex_r4/Constant', constant_type{:}, ...
          'const', sprintf('%.17g', real(coefficient)), 'explicit_period', 'on', 'period', '1', ...
          'Position', [190 43 335 67]);
      add_line(blk, 'real/1', 'ri_to_c/1');
      reuse_block(blk, 'imaginary', 'xbsIndex_r4/Constant', constant_type{:}, ...
          'const', sprintf('%.17g', imag(coefficient)), 'explicit_period', 'on', 'period', '1', ...
          'Position', [190 83 335 107]);
      add_line(blk, 'imaginary/1', 'ri_to_c/2');
    end

    if strcmp(misc, 'on'), add_line(blk, 'misci/1', 'misco/1'); end
    if strcmp(async, 'on'), add_line(blk, 'en/1', 'dvalid/1'); end

  else,
    coeffs_bit_limit = double(coeffs_bit_limit);
    % Get FPGA part from Model Composer block
    fpga = 'xc5v';
    try
      vmchub_blk = find_system(bdroot(blk), 'SearchDepth', 1,'FollowLinks','on','LookUnderMasks','all','Tag','genX');
      vmchub = vmchub_blk{1};
      fpga = vmchub_get_param(vmchub, bdroot(blk), 'SelectHardware');
    catch,
      clog('Could not find FPGA part name - is there a Model Composer block in this model? Defaulting FPGA part to xc5v (Virtex5).', {'coeff_gen_init_debug'});
      warning('coeff_gen_init: Could not find FPGA part name - is there a Model Composer block in this model? Defaulting FPGA part to xcv5 (Virtex5).');
    end %try/catch

    %parameters to decide optimisation parameters
    switch fpga(1:4)
      case 'xc6v'
        port_width = 36; %upper limit
        bram_capacity = 2^9*36;
      otherwise % including 'xc5v'
        port_width = 36; %upper limit
        bram_capacity = 2^9*36;
    end %switch

    % The packed initializer encodes two fixed-point components in one port.
    can_pack = ~floating_point && 2*coeff_bit_width <= port_width;

    %work out fraction of BRAM for all coefficients
    coeffs_volume = length(Coeffs) * 2 * coeff_bit_width;
    n_brams = coeffs_volume/bram_capacity;
 
    clog(['Coeffs = ',mat2str(Coeffs)], 'coeff_gen_init_desperate_debug');
    clog(['Need ',num2str(n_brams),' BRAM/s for all coefficients'], 'coeff_gen_init_debug');
    clog(['Can pack into same port : ',num2str(can_pack)], 'coeff_gen_init_debug');
    if vlen > 2 && ~inorder && strcmp(coeff_generation, 'on') && isempty(pipeline_delay_bits)
      warning('Forcing coefficient lookup because the oscillator schedule or packed reference width does not fit');
    end

    %If the coefficients to be generated are in order then we can generate them by 
    %bit reversing the output of a counter and performing a lookup on these values
    %
    %If the coefficients are bit reversed then we can generate them by taking the output of a 
    %counter and getting the lookup directly. We can also generate the values as the next
    %value is just the current value rotated by a particular angle.
    %
    %An initial coefficient not being 0 can be compensated for by starting the counter with a 
    %non-zero offset. Similarly for final value
    %
    %When generating coefficients by phase rotation with a StepPeriod ~= 2^0, we must use a
    %counter and control using the en port on the oscillator

    %if not allowed to generate or coeffs in order (bit reversed when being looked up) then store in lookup and use counter
    if isempty(pipeline_delay_bits)
      
      reuse_block(blk, 'Counter', 'xbsIndex_r4/Counter', ...
          'cnt_type', 'Free Running', 'start_count', '0', 'cnt_by_val', '1', ...
          'arith_type', 'Unsigned', 'n_bits', num2str(log2(vlen)+double(StepPeriod)), ...
          'use_behavioral_HDL', 'on', 'bin_pt', '0', 'rst', 'on', 'en', async, ...
          'Position', [75 29 125 81]);
      add_line(blk, 'rst/1', 'Counter/1');

      if strcmp(async, 'on'), add_line(blk, 'en/1', 'Counter/2');
      end

      reuse_block(blk, 'Slice', 'xbsIndex_r4/Slice', ...
          'nbits', num2str(log2(vlen)), ...
          'mode', 'Upper Bit Location + Width', ...
          'bit1', '0', 'base1', 'MSB of Input', ...
          'Position', [145 41 190 69]);
      add_line(blk, 'Counter/1', 'Slice/1');

      if (strcmp(async, 'on') && strcmp(misc, 'on')),
        reuse_block(blk, 'Concat', 'xbsIndex_r4/Concat', 'num_inputs', '2', 'Position', [90 182 115 278]);
        
        add_line(blk, 'en/1', 'Concat/1');
        add_line(blk, 'misci/1', 'Concat/2');
      end
      
      lookup_misc_in = '';
      if strcmp(async, 'on') && strcmp(misc, 'on')
        lookup_misc_in = 'Concat/1';
      elseif strcmp(async, 'on')
        lookup_misc_in = 'en/1';
      elseif strcmp(misc, 'on')
        lookup_misc_in = 'misci/1';
      end

      explicit_table = vlen == 2;
      if ~explicit_table
        table_bits = phase_steps_bits;

        %
        % work out optimal output functions depending on phase offset
        output_ref = {'cos', '-sin', '-cos', 'sin'};
        output_ref_index = floor(phase_offset_fraction/(1/4));
        output0 = output_ref{output_ref_index+1};
        output1 = output_ref{mod(output_ref_index+1,4)+1};

        %
        % adjust initial phase to use new reference point
        phase_offset = phase_offset_fraction - output_ref_index*(1/4);

        %can coefficients be derived from each other and themselves
        if (phase_offset == 0) && (multiple_bits <= 2), derivable = 1;
        else, derivable = 0;
        end

        %n_brams = coeffs_volume/bram_capacity

        %
        % determine whether to derive coefficients from each other or pack both

        % share coefficients if can be derived from each other and allowed
        % NOTE: we may decide to pack later as well if using single BRAM and can pack into output ports
        if (derivable == 1) && strcmp(coeff_sharing, 'on'),
          pack = 'off';
          coeffs_volume = coeffs_volume/2;
          n_brams = coeffs_volume/bram_capacity;
        else,
          pack = 'on';
        end

        %n_brams = coeffs_volume/bram_capacity

        %
        % calculate what fraction of cycle we are going to store

        % if can be derived and allowed to decimate and above limit where allowed to decimate
        % NOTE: we may decide to decimate by less later if we can fit a larger portion into a BRAM
        if (derivable == 1) && strcmp(coeff_decimation, 'on') && (table_bits > decimation_limit_bits),
          store = 2; %decimate to the max
          coeffs_volume = coeffs_volume/(2^(store-multiple_bits));
          n_brams = coeffs_volume/bram_capacity;
        else,
          store = multiple_bits; %do not decimate
        end

        %
        % A zero-clock coefficient read must use distributed memory.

        if bram_latency > 0 && coeffs_volume > 2^coeffs_bit_limit, coeffs_bram = 'on';
        else, coeffs_bram = 'off';
        end

        %
        % relook at fraction stored if using BRAM
        % store a larger fraction of coefficients if not wasting BRAMs
        % will reduce error as well as logic (large adder) to make address go backwards
        if strcmp(coeffs_bram, 'on') && (derivable == 1) && strcmp(coeff_decimation, 'on') && (n_brams < 1),
          if n_brams <= 1/4, new_store = multiple_bits;             %store up to a full cycle
          elseif n_brams <= 1/2, new_store = max(1,multiple_bits);  %store up to half a cycle
          else new_store = 2;                                       %store a quarter of a cycle
          end

          coeffs_volume = coeffs_volume * 2^(store-new_store);
          n_brams = n_brams * 2^(store-new_store);
          store = new_store;
        end

        %
        % relook at packing if using BRAM
        % if we can output both from a single port and occupy less than a BRAM with both
        % i.e if we store both sets and can output through same port, then reduce address logic
        if strcmp(pack, 'off') && strcmp(coeffs_bram, 'on') && can_pack && n_brams <= 1/2
          pack = 'on';
          coeffs_volume = coeffs_volume * 2;
          n_brams = n_brams*2;
        end

        % A full, unshared table needs no quadrant logic. Store wide
        % components at their counter addresses without packing them.
        explicit_table = strcmp(pack, 'on') && 2*coeff_bit_width > 64 && store == multiple_bits;
      end

      if explicit_table
        phases = phase_indices / 2^FFTSize;
        use_bram = coeffs_volume > 2^coeffs_bit_limit;
        use_bram = use_bram && bram_latency > 0;
        [lookup_misc, coefficient_src] = draw_explicit_lookup(blk, phases, coeff_bit_width, ...
            float_format, can_pack, double(bram_latency), lookup_latency, use_bram, lookup_misc_in);
      else
        if strcmp(coeffs_bram, 'on'), bram = 'BRAM';
        else bram = 'distributed RAM';
        end

        if strcmp(misc, 'on') || strcmp(async, 'on'), cosin_misc = 'on';
        else, cosin_misc = 'off';
        end

        clog(['adding cosin block to ',blk], 'coeff_gen_init_debug');
        clog(['output0 = ',output0], 'coeff_gen_init_debug');
        clog(['output1 = ',output1], 'coeff_gen_init_debug');
        clog(['initial phase offset ',num2str(phase_offset)], 'coeff_gen_init_debug');
        clog(['outputting 2^',num2str(table_bits),' points across 1/2^',num2str(multiple_bits),' of a cycle'], 'coeff_gen_init_debug');
        clog(['storing 1/2^',num2str(store),' of a cycle in ',num2str(n_brams),' ',bram,'/s'], 'coeff_gen_init_debug');
        if strcmp(pack, 'on') clog(['packing coefficients'], 'coeff_gen_init_debug');
        end
        if strcmp(pack, 'off') clog(['not packing coefficients'], 'coeff_gen_init_debug');
        end

        if inorder == 1,
          %bit reverse block
          reuse_block(blk, 'bit_reverse', 'casper_library_misc/bit_reverse', ...
            'n_bits', num2str(log2(vlen)), ...
            'Position', [205 44 260 66]);
          add_line(blk, 'Slice/1', 'bit_reverse/1');
        end

        %cosin block
        reuse_block(blk, 'cosin', 'casper_library_downconverter/cosin', ...
          'output0', output0, 'output1', output1, ...
          'phase', sprintf('%.17g', phase_offset), ...
          'fraction', num2str(multiple_bits), ...
          'table_bits', num2str(table_bits), ...
          'n_bits', num2str(coeff_bit_width), 'bin_pt', num2str(coeff_bit_width-1), ...
          'floating_point', float_enable, ...
          'float_type', float_type_sel, ...
          'exp_width', num2str(exp_width), ...
          'frac_width', num2str(frac_width), ...
          'bram_latency', num2str(bram_latency), 'add_latency', num2str(add_latency), ...
          'mux_latency', '1', 'neg_latency', '0', 'conv_latency', num2str(conv_latency), ...
          'store', num2str(store), 'pack', pack, 'bram', bram, 'misc', cosin_misc, ...
          'Position', [280 23 345 147]);

        if inorder == 1, add_line(blk, 'bit_reverse/1', 'cosin/1');
        else, add_line(blk, 'Slice/1', 'cosin/1');
        end

        add_line(blk, 'cosin/1', 'ri_to_c/1');
        add_line(blk, 'cosin/2', 'ri_to_c/2');
        if ~isempty(lookup_misc_in)
          add_line(blk, lookup_misc_in, 'cosin/2');
        end
        lookup_misc = 'cosin/3';
      end

      if strcmp(async, 'on') && strcmp(misc, 'on'), 

        %separate data valid from misco
        reuse_block(blk, 'Slice1', 'xbsIndex_r4/Slice', ...
            'nbits', '1', ...
            'mode', 'Upper Bit Location + Width', ...
            'bit1', '0', 'base1', 'MSB of Input', ...
            'Position', [395 191 440 219]);
        add_line(blk, lookup_misc, 'Slice1/1');
        add_line(blk, 'Slice1/1', 'dvalid/1');

        reuse_block(blk, 'Slice2', 'xbsIndex_r4/Slice', ...
            'mode', 'Two Bit Locations', ...
            'bit1', '-1', 'base1', 'MSB of Input', ...
            'bit0', '0', 'base0', 'LSB of Input', ...
            'Position', [395 241 440 269]);
        add_line(blk, lookup_misc, 'Slice2/1');
        add_line(blk, 'Slice2/1', 'misco/1');

      elseif strcmp(async, 'on') && strcmp(misc, 'off'),
        add_line(blk, lookup_misc, 'dvalid/1');
      elseif strcmp(async, 'off') && strcmp(misc, 'on'),
        add_line(blk, lookup_misc, 'misco/1');
      end 
     
    %%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%% 
    % if coefficient indices are bit_reversed (values in order) and allowed to generate %
    % then generate using feedback oscillator using multipliers                         %
    %%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%

    else
      cal_bits = max(1, double(cal_bits));
      osc_coeff_bit_width = double(osc_coeff_bit_width);

      %concat enable and misc inputs 
      if (strcmp(async, 'on') && strcmp(misc, 'on')),
        reuse_block(blk, 'Concat', 'xbsIndex_r4/Concat', 'num_inputs', '2', 'Position', [90 182 115 278]);
        
        add_line(blk, 'en/1', 'Concat/1');
        add_line(blk, 'misci/1', 'Concat/2');
      end

      coeffs_volume = 2^(pipeline_delay_bits+cal_bits) * osc_coeff_bit_width * 2;
      if bram_latency > 0 && coeffs_volume > 2^coeffs_bit_limit, coeffs_bram = 'on';
      else, coeffs_bram = 'off';
      end
  
      clog(['pipeline required based on latencies = ',num2str(2^pipeline_delay_bits)],'coeff_gen_init_desperate_debug');
      clog(['calibration points = ',num2str(2^cal_bits)],'coeff_gen_init_desperate_debug');
      clog(['total coeffs volume = ',num2str(coeffs_volume),' bits'],'coeff_gen_init_desperate_debug');
      clog(['coeffs limit = ',num2str(2^coeffs_bit_limit),' bits'],'coeff_gen_init_desperate_debug');

      if strcmp(coeffs_bram, 'on'), bram = 'Block RAM';
      else bram = 'Distributed memory';
      end

      %if we have to use a Block RAM, then increase the number of calibration points to the maximum supported
      %TODO

      phase_step_bits = multiple_bits + phase_steps_bits;

      clog(['adding feedback oscillator block to ',blk], 'coeff_gen_init_debug');
      clog(['initial phase is ',num2str(phase_offset_fraction),' * 2*pi stored in ',bram], 'coeff_gen_init_debug');
      clog(['outputting 2^',num2str(phase_steps_bits),' steps of size 1/2^',num2str(phase_step_bits),' of a cycle'], 'coeff_gen_init_debug');

      %feedback oscillator
      reuse_block(blk, 'feedback_osc', 'casper_library_downconverter/feedback_osc', ...
        'n_bits', num2str(osc_coeff_bit_width), ...
        'n_bits_rotation', 'n_bits_rotation', ...           
        'phase_initial', sprintf('%.17g', phase_offset_fraction), ...
        'phase_step_bits', num2str(phase_step_bits), ...
        'phase_steps_bits', num2str(phase_steps_bits), ...
        'ref_values_bits', num2str(cal_bits), ...
        'bram_latency', num2str(bram_latency), ...
        'mult_latency', num2str(mult_latency), ...              
        'add_latency', num2str(add_latency), ...               
        'conv_latency', num2str(conv_latency), ...              
        'bram', bram, ...
        'quantization', quantization, ... 
        'Position', [280 23 345 147]);

      %generate counter to slow enable if required
      if StepPeriod ~= 0,
        reuse_block(blk, 'counter', 'xbsIndex_r4/Counter', ...
            'cnt_type', 'Free Running', 'start_count', '0', 'cnt_by_val', '1', ...
            'arith_type', 'Unsigned', 'n_bits', num2str(StepPeriod), ...
            'implementation', 'Fabric', 'use_behavioral_HDL', 'on', ...
            'bin_pt', '0', 'rst', 'on', 'en', async, 'Position', [80 45 120 85]);
        add_line(blk, 'rst/1', 'counter/1');

        if strcmp(async, 'on'), add_line(blk, 'en/1', 'counter/2');
        end

        reuse_block(blk, 'relational', 'xbsIndex_r4/Relational', ...
          'mode', 'a=b', 'latency', '0', 'Position', [225 56 255 134]);
        add_line(blk, 'relational/1', 'feedback_osc/2');

        if strcmp(async, 'on'),
          reuse_block(blk, 'concat1', 'xbsIndex_r4/Concat', ...
            'num_inputs', '2', 'Position', [155 55 185 90]);
          add_line(blk, 'counter/1', 'concat1/1');
          add_line(blk, 'en/1', 'concat1/2');
          add_line(blk, 'concat1/1', 'relational/1');
        else
          add_line(blk, 'counter/1','relational/1');
        end
        len = StepPeriod + strcmp(async, 'on');
        reuse_block(blk, 'constant', 'xbsIndex_r4/Constant', ...
          'gui_display_data_type', 'Fixed-point', ...
          'const', num2str(2^len - 1), 'arith_type', 'Unsigned', ...
          'n_bits', num2str(len), 'bin_pt', '0', ...
          'Position', [145 102 200 128]);
        add_line(blk, 'constant/1', 'relational/2');

      else, 
        if strcmp(async, 'off'), %if StepPeriod 0 but no enable, then create constant to enable always
          reuse_block(blk, 'en', 'xbsIndex_r4/Constant', ...
            'gui_display_data_type', 'Boolean', 'arith_type', 'Boolean', ...
            'const', '1', 'explicit_period', 'on', 'period', '1', ...
            'Position', [205 44 260 66]);
        end        

        add_line(blk, 'en/1', 'feedback_osc/2'); 
      end %if StepPeriod ~= 0

      add_line(blk, 'rst/1', 'feedback_osc/1', 'autorouting', 'on');  

      reuse_block(blk, 't0', 'built-in/Terminator', 'Position', [370 25 390 45]);
      add_line(blk, 'feedback_osc/1', 't0/1');
      reuse_block(blk, 't1', 'built-in/Terminator', 'Position', [370 100 390 120]);
      add_line(blk, 'feedback_osc/4', 't1/1');

      osc_misc = 'feedback_osc/5';
      if floating_point
        % Convert the signed oscillator values numerically before ri_to_c packs them.
        for component = 1:2
          converter = ['osc_float', num2str(component)];
          y = 43 + 40*(component-1);
          reuse_block(blk, converter, 'xbsIndex_r4/Convert', ...
              'gui_display_data_type', 'Floating-point', 'arith_type', 'Floating-point', ...
              'float_type', float_precision, ...
              'exp_bits', num2str(exp_width), 'fraction_bits', num2str(frac_width), ...
              'latency', num2str(conv_latency), 'Position', [350 y 380 y+24]);
          add_line(blk, ['feedback_osc/', num2str(component+1)], [converter, '/1']);
          add_line(blk, [converter, '/1'], ['ri_to_c/', num2str(component)]);
        end
        if conv_latency > 0 && (strcmp(async, 'on') || strcmp(misc, 'on'))
          reuse_block(blk, 'osc_misc_delay', 'xbsIndex_r4/Delay', ...
              'latency', num2str(conv_latency), 'reg_retiming', 'on', 'Position', [355 230 385 248]);
          add_line(blk, osc_misc, 'osc_misc_delay/1');
          osc_misc = 'osc_misc_delay/1';
        end
      else
        add_line(blk, 'feedback_osc/2', 'ri_to_c/1');
        add_line(blk, 'feedback_osc/3', 'ri_to_c/2');
      end

      if strcmp(async, 'on') && strcmp(misc, 'on'), 
        add_line(blk, 'Concat/1', 'feedback_osc/3');

        %separate data valid from misco
        reuse_block(blk, 'Slice1', 'xbsIndex_r4/Slice', ...
            'nbits', '1', ...
            'mode', 'Upper Bit Location + Width', ...
            'bit1', '0', 'base1', 'MSB of Input', ...
            'Position', [395 191 440 219]);
        add_line(blk, osc_misc, 'Slice1/1');
        add_line(blk, 'Slice1/1', 'dvalid/1');

        reuse_block(blk, 'Slice2', 'xbsIndex_r4/Slice', ...
            'mode', 'Two Bit Locations', ...
            'bit1', '-1', 'base1', 'MSB of Input', ...
            'bit0', '0', 'base0', 'LSB of Input', ...
            'Position', [395 241 440 269]);
        add_line(blk, osc_misc, 'Slice2/1');
        add_line(blk, 'Slice2/1', 'misco/1');

      elseif strcmp(async, 'on') && strcmp(misc, 'off'),
        add_line(blk, 'en/1', 'feedback_osc/3');
        add_line(blk, osc_misc, 'dvalid/1');
      elseif strcmp(async, 'off') && strcmp(misc, 'on'),
        add_line(blk, 'misci/1', 'feedback_osc/3');
        add_line(blk, osc_misc, 'misco/1');
      else
        add_line(blk, 'rst/1', 'feedback_osc/3', 'autorouting', 'on');
        reuse_block(blk, 't2', 'built-in/Terminator', 'Position', [370 125 390 145]);
        add_line(blk, osc_misc, 't2/1');
      end 

    end %if inorder
  end %if vlen

  add_line(blk, coefficient_src, 'w/1');
  clean_blocks(blk);

  fmtstr = sprintf('%d @ (%d,%d)', vlen, coeff_bit_width, coeff_bit_width-1);
  set_param(blk, 'AttributesFormatString', fmtstr);
  save_state(blk, state_args{:});
  clog('exiting coeff_gen_init',{'trace', 'coeff_gen_init_debug'});

end %coeff_gen_init

function values = coefficient_values(phases)
  % A residual at an axis can span hundreds of Q1.63 codes.
  values = exp(-2*pi*1j*phases);
  values(phases == 0) = 1;
  values(phases == 1/4) = -1j;
  values(phases == 1/2) = -1;
  values(phases == 3/4) = 1j;
end

function draw_wide_constant(blk, name, value, width, port)
  % Keep the saturated bit pattern exact all the way to the complex bus.
  word = doubles2unsigned(value, width, width-1, width);
  parts = [bitshift(word, -32), bitand(word, uint64(intmax('uint32')))];
  widths = [width-32, 32];
  y = 25 + 75*(port-1);
  reuse_block(blk, name, 'xbsIndex_r4/Concat', ...
      'num_inputs', '2', 'Position', [310 y 335 y+55]);
  for k = 1:2
    part = [name, '_part', num2str(k)];
    top = y + 30*(k-1);
    reuse_block(blk, part, 'xbsIndex_r4/Constant', ...
        'gui_display_data_type', 'Fixed-point', 'arith_type', 'Unsigned', ...
        'n_bits', num2str(widths(k)), 'bin_pt', '0', 'const', sprintf('%.17g', double(parts(k))), ...
        'explicit_period', 'on', 'period', '1', 'Position', [180 top 280 top+20]);
    add_line(blk, [part, '/1'], [name, '/', num2str(k)]);
  end
  add_line(blk, [name, '/1'], ['ri_to_c/', num2str(port)]);
end

function [misc_src, coefficient_src] = draw_explicit_lookup(blk, phases, n_bits, ...
    float_format, can_pack, bram_latency, lookup_latency, use_bram, misc_in)
  if use_bram
    memory = 'Block RAM';
  else
    memory = 'Distributed memory';
  end

  % Match the regular lookup path, including its address and output mux padding.
  reuse_block(blk, 'lookup_address', 'xbsIndex_r4/Delay', ...
      'latency', num2str(lookup_latency-bram_latency), ...
      'reg_retiming', 'on', 'Position', [205 41 235 69]);
  add_line(blk, 'Slice/1', 'lookup_address/1');

  point = n_bits-1;
  floating_point = ~isempty(float_format);
  coefficients = coefficient_values(phases);
  values = [real(coefficients); imag(coefficients)];
  memory_params = {'depth', num2str(numel(phases)), 'latency', num2str(bram_latency), ...
      'distributed_mem', memory, 'optimize', 'Speed'};

  if ~floating_point && can_pack
    % The ROM already emits the complex bus, real above imaginary.
    reuse_block(blk, 'packed_coefficients', 'xbsIndex_r4/ROM', memory_params{:}, ...
        'initVector', packed_rom_init_vector(values.', n_bits, point), ...
        'arith_type', 'Unsigned', 'n_bits', num2str(2*n_bits), 'bin_pt', '0', ...
        'Position', [255 40 295 75]);
    add_line(blk, 'lookup_address/1', 'packed_coefficients/1');
    coefficient_src = 'packed_coefficients/1';
  elseif ~floating_point && n_bits > 53
    % Split each component before the ROM mask converts its literals to double.
    for component = 1:2
      suffix = num2str(component);
      words = doubles2unsigned(values(component,:).', n_bits, point, n_bits);
      y = 40 + 110*(component-1);
      src = unsigned_coeff_rom(blk, ['coefficient_rom', suffix], words, n_bits, ...
          num2str(bram_latency), memory, 'lookup_address/1', [245 y 285 y+40]);
      add_line(blk, src, ['ri_to_c/', suffix]);
    end
    coefficient_src = 'ri_to_c/1';
  else
    if floating_point
      % A RAM inherits its format from din. Disable writes and let it round
      % the initial values in the same floating format as the singleton.
      memory_block = 'xbsIndex_r4/Single Port RAM';
      data_format = {'en', 'off'};
      reuse_block(blk, 'lookup_din', 'xbsIndex_r4/Constant', float_format{:}, ...
          'const', '0', 'explicit_period', 'on', 'period', '1', 'Position', [195 105 230 125]);
      reuse_block(blk, 'lookup_we', 'xbsIndex_r4/Constant', ...
          'gui_display_data_type', 'Boolean', 'arith_type', 'Boolean', ...
          'const', '0', 'explicit_period', 'on', 'period', '1', 'Position', [195 140 230 160]);
    else
      memory_block = 'xbsIndex_r4/ROM';
      data_format = {'arith_type', 'Signed  (2''s comp)', 'n_bits', num2str(n_bits), ...
          'bin_pt', num2str(point)};
      grid = 2^point;
      values = max(-1, min(1-1/grid, round(values*grid)/grid));
    end

    for component = 1:2
      suffix = num2str(component);
      rom = ['coefficient_rom', suffix];
      y = 40 + 60*(component-1);
      reuse_block(blk, rom, memory_block, memory_params{:}, data_format{:}, ...
          'initVector', mat2str(values(component,:), 17), 'Position', [255 y 295 y+40]);
      add_line(blk, 'lookup_address/1', [rom, '/1']);
      if floating_point
        add_line(blk, 'lookup_din/1', [rom, '/2']);
        add_line(blk, 'lookup_we/1', [rom, '/3']);
      end
      add_line(blk, [rom, '/1'], ['ri_to_c/', suffix]);
    end
    coefficient_src = 'ri_to_c/1';
  end

  misc_src = '';
  if ~isempty(misc_in)
    reuse_block(blk, 'lookup_misc_delay', 'xbsIndex_r4/Delay', ...
        'latency', num2str(lookup_latency), 'reg_retiming', 'on', 'Position', [300 210 340 235]);
    add_line(blk, misc_in, 'lookup_misc_delay/1');
    misc_src = 'lookup_misc_delay/1';
  end
end
