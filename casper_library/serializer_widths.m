function [pin_width, sout_width, stages] = serializer_widths(pin_width, sout_width)
% Validate the converter topology before either it or its packetizer is edited.
pin_width = checked_width(pin_width, 'pin_width');
sout_width = checked_width(sout_width, 'sout_width');
if mod(pin_width, sout_width) ~= 0
    error('Parallel input width must be an integer multiple of serial output width');
end
stages = pin_width / sout_width;
% ld drives one select per stage and one additional input on Logical.
if stages > 1023
    error('The load signal supports at most 1023 shifter stages');
end
end

function width = checked_width(width, name)
if islogical(width), width = double(width); end
% Both the parallel bus and the serial filler use Xilinx fixed-point types.
validateattributes(width, {'numeric'}, {'real', 'scalar', 'finite', 'integer', 'positive', '<=', 4096}, ...
    'serializer_widths', name);
width = double(width);
end
