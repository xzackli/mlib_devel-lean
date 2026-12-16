function value = positive_dimension(value, caller, name)
% Return a positive integral mask dimension as a double for drawing arithmetic.
validateattributes(value, {'numeric', 'logical'}, {'scalar', 'real'}, caller, name);
value = double(value);
validateattributes(value, {'double'}, {'finite', 'integer', 'positive'}, caller, name);
end
