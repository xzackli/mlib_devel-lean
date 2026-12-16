function [] = update_axis_clk_label(gcb, tile)
  [gen, adc_tile_arch, dac_tile_arch, adc_num_tile, dac_num_tile, fs_max, fs_min] = get_rfsoc_properties(gcb);

  if tile < 228
    tile_arch = adc_tile_arch;
  else
    tile_arch = dac_tile_arch;
  end

  if strcmp(tile_arch, 'quad')
    n_slices = 0:3;
    prefix = 'QT';
    QuadTile = 1;
  elseif strcmp(tile_arch, 'dual')
    n_slices = 0:1;
    prefix = 'DT';
    QuadTile = 0;
  end

  sample_rate_mhz = str2double(get_param(gcb, ['t', num2str(tile), '_', 'sample_rate']));

  if tile < 228 % adc
    for a = n_slices
      decmode_str = get_param(gcb, ['t', num2str(tile), '_', prefix, '_adc', num2str(a), '_dec_mode']);
      dec_match = regexp(decmode_str, '([0-9]*)x', 'tokens');
      % do not check if empty match, assuming a valid factor will be matched
      factor  = str2double(dec_match{1}{1});

      axisamp_str = get_param(gcb, ['t', num2str(tile), '_', prefix, '_adc', num2str(a), '_sample_per_cycle']);
      axisamp = str2double(axisamp_str);

      sys_clk_mhz = sample_rate_mhz/factor/axisamp;
      if QuadTile
        if chk_param(gcb, ['t', num2str(tile), '_', prefix, '_adc', num2str(a), '_digital_output'], 'I/Q')
          sys_clk_mhz = 2*sys_clk_mhz;
        end
      end
      sys_clk_mhz = round(sys_clk_mhz, 3);

      % only update label if new axis clk different than current one
      clk_label = ['t', num2str(tile), '_', prefix, '_adc', num2str(a), '_req_axis_clk'];
      if ~strcmp(get_param(gcb, clk_label), num2str(sys_clk_mhz))
        set_param(gcb, ['t', num2str(tile), '_', prefix, '_adc', num2str(a), '_req_axis_clk'], num2str(sys_clk_mhz));
      end
    end

  else % dac
    msk = Simulink.Mask.get(gcb);

    for a = n_slices
      slice = sprintf('t%d_%s_dac%d_', tile, prefix, a);
      intermode_str = get_param(gcb, [slice, 'inter_mode']);
      inter_match = regexp(intermode_str, '([0-9]*)x', 'tokens');
      factor = str2double(inter_match{1}{1});

      % Both DAC architectures pack I and Q on the same AXIS beat.
      % The analog I/Q setting also identifies the paired slice in saved models.
      mixer_mode = get_param(gcb, [slice, 'mixer_mode']);
      iq_input = strcmpi(mixer_mode, 'I/Q -> Real') || strcmpi(mixer_mode, 'I/Q -> I/Q') || ...
                 chk_param(gcb, [slice, 'analog_output'], 'I/Q');
      components = 1 + iq_input;
      widths = components:components:16;
      rates = round((sample_rate_mhz/factor)./widths * components, 3);
      legal = isfinite(rates) & rates > 0 & rates <= 512.0;
      options = arrayfun(@num2str, widths(legal), 'UniformOutput', false);
      width_param = [slice, 'sample_per_cycle'];
      clk_label = [slice, 'req_axis_clk'];
      selection = get_param(gcb, width_param);
      selected = str2double(selection);
      selected_rate = rates(legal & widths == selected);

      if isempty(options)
        label = 'NaN';
        if ~strcmp(get_param(gcb, clk_label), label) && ...
            chk_param(gcb, sprintf('Tile%d_enable', tile), 'on') && chk_param(gcb, [slice, 'enable'], 'on')
          warning('casper:RFDCInvalidDACWidth', ...
            'RFDC tile %d DAC slice %d: %s samples per cycle is invalid and no width meets the AXIS clock limit.', ...
            tile, a, selection);
        end
        % NaN is also a valid expression for evaluated popup parameters.
        options = {'NaN'};
        selection = options{1};
        enabled = 'off';
      else
        if isempty(selected_rate)
          % TypeOptions can overwrite the current selection. Report it first.
          if chk_param(gcb, sprintf('Tile%d_enable', tile), 'on') && chk_param(gcb, [slice, 'enable'], 'on')
            warning('casper:RFDCInvalidDACWidth', ...
              'RFDC tile %d DAC slice %d: %s samples per cycle is invalid for the selected mixer and clock settings. Using %s.', ...
              tile, a, selection, options{1});
          end
          selection = options{1};
          selected_rate = rates(find(legal, 1));
        end
        label = num2str(selected_rate);
        enabled = 'on';
      end
      popup = msk.getParameter(width_param);
      if ~isequal(popup.TypeOptions(:), options(:))
        popup.TypeOptions = options;
      end
      if ~strcmp(get_param(gcb, width_param), selection)
        set_param(gcb, width_param, selection);
      end
      if ~strcmp(popup.Enabled, enabled)
        popup.Enabled = enabled;
      end
      if ~strcmp(get_param(gcb, clk_label), label)
        set_param(gcb, clk_label, label);
      end
    end
  end
  axis_clks_valid = validate_tile_clocking(gcb, tile);

end

