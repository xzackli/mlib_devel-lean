function [enabled, mode, format, exp_width, frac_width] = fft_float_format(enabled, format, exp_width, frac_width)
% Resolve the evaluated mask values or literal settings from direct callers.
enabled = ((isnumeric(enabled) || islogical(enabled)) && isscalar(enabled) && enabled == 1) || ...
    ((ischar(enabled) || isstring(enabled)) && strcmpi(enabled, 'on'));
if enabled
  mode = 'on';
else
  mode = 'off';
end

if (isnumeric(format) && isscalar(format) && format == 2) || ...
    ((ischar(format) || isstring(format)) && strcmpi(format, 'custom'))
  format = 'custom';
  if enabled
    exp_width = positive_dimension(exp_width, mfilename, 'exp_width');
    frac_width = positive_dimension(frac_width, mfilename, 'frac_width');
  end
else
  format = 'single';
  exp_width = 8;
  frac_width = 24;
end
end
