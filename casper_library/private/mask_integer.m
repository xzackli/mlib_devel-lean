function value = mask_integer(value, name, varargin)
% Return an evaluated integer mask edit as a double for block parameters.
validateattributes(value, {'numeric', 'logical'}, {'scalar', 'real'}, '', name);
value = double(value);
validateattributes(value, {'double'}, [{'finite', 'integer'}, varargin], '', name);
end
