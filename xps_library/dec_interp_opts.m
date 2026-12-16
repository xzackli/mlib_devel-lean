function dec_interp_opts(gcb, tile, slice, gen, prefix)

  if nargin < 5  % Mask callbacks only pass block, tile and slice.
    [gen, adc_tile_arch, dac_tile_arch] = get_rfsoc_properties(gcb);
    if (tile < 228 && strcmp(adc_tile_arch, 'quad')) || (tile >= 228 && strcmp(dac_tile_arch, 'quad'))
      prefix = 'QT';
    else
      prefix = 'DT';
    end
  end

  switch gen
    case 1
      opts = {'1x', '2x', '4x', '8x'};
    case 2
      opts = {};
    case 3
      opts = {'1x', '2x', '3x', '4x', '5x', '6x', '8x', '10x', '12x', '16x', '20x', '24x', '40x'};
  end

  msk = Simulink.Mask.get(gcb);
  if tile < 228
    param = ['t', num2str(tile), '_', prefix, '_adc', num2str(slice), '_dec_mode'];
  else % is dac
    param  = ['t', num2str(tile), '_', prefix, '_dac', num2str(slice), '_inter_mode'];
    mixer_mode_param  = ['t', num2str(tile), '_', prefix, '_dac', num2str(slice), '_mixer_mode'];
    if ~chk_param(gcb, mixer_mode_param, 'Real -> Real')
      opts = opts(2:end);
    end
  end
  % Replacing TypeOptions can reset a legal saved factor on either converter.
  selection = get_param(gcb, param);
  popup = msk.getParameter(param);
  if ~isequal(popup.TypeOptions(:), opts(:))
    popup.TypeOptions = opts;
    if any(strcmp(opts, selection)) && ~strcmp(get_param(gcb, param), selection)
      set_param(gcb, param, selection);
    end
  end
end
