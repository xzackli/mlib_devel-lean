function [width, exp_width, frac_width, float_type] = bus_float_format(float_type, exp_width, frac_width)
  if isequal(float_type, 2) || strcmp(float_type, 'custom')
    float_type = 'custom';
    validateattributes(exp_width, {'numeric', 'logical'}, {'scalar', 'real', 'finite', 'integer', 'positive'}, ...
      mfilename, 'exp_width');
    validateattributes(frac_width, {'numeric', 'logical'}, {'scalar', 'real', 'finite', 'integer', 'positive'}, ...
      mfilename, 'frac_width');
    exp_width = double(exp_width);
    frac_width = double(frac_width);
  else
    float_type = 'single';
    exp_width = 8;
    frac_width = 24;
  end
  width = exp_width + frac_width;
end
