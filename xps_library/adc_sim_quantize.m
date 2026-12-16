function code = adc_sim_quantize(raw, bit_width)
% Quantize a downsampled ADC code, retaining lane types that can carry whole codes.
%#codegen

if isa(raw, 'double') || isa(raw, 'single')
    if isa(raw, 'single')
        precision = 24;
    else
        precision = 53;
    end
    % At wide code widths the predecessor of 2^bit_width is more than
    % one code away. Use that spacing before converting to the lane type.
    upper = pow2(bit_width) * (1 - pow2(-min(bit_width, precision)));
    upper = min(realmax(class(raw)), cast(upper, 'like', raw));
    raw(raw < 0) = 0;
    raw(raw > upper) = upper;
    code = round(raw);
elseif isfi(raw)
    % An unsigned, integer-scaled intermediate has the exact code rails.
    % Nearest resolves ties toward positive infinity.
    adc_type = numerictype(0, bit_width, 0);
    quantized = cast_nearest(raw, adc_type);
    lane_type = numerictype(raw);
    % A generated port has one type across all samples.
    if coder.const(@lane_holds_codes, lane_type, adc_type)
        code = cast_nearest(quantized, lane_type);
    else
        code = quantized;
    end
else
    % Native integer lanes already contain whole codes.
    upper = intmax(class(raw));
    if bit_width < 64
        upper = cast(bitshift(uint64(1), bit_width) - uint64(1), 'like', raw);
    end
    code = min(max(raw, cast(0, 'like', raw)), upper);
end
end

function out = cast_nearest(value, target_type)
out = removefimath(fi(value, target_type, 'RoundingMethod', 'Nearest', 'OverflowAction', 'Saturate'));
end

function fits = lane_holds_codes(lane_type, adc_type)
% On a whole-code grid, rounding preserves every unclipped sample. On a
% unit-aligned fractional grid, every integer within the lane range fits.
step = lane_type.Slope;
bias = lane_type.Bias;
whole_grid = step == fix(step) && bias == fix(bias);
unit_aligned = lane_type.SlopeAdjustmentFactor == 1 && step <= 1 && rem(bias, step) == 0;
if ~(whole_grid || unit_aligned)
    fits = false;
    return
end
% Rounding and clipping are monotone. Both extreme output codes must also
% survive the cast, including a rounded code just beyond a fractional rail.
lane = fi(0, lane_type);
codes = cast_nearest([lowerbound(lane), upperbound(lane)], adc_type);
projected = cast_nearest(codes, lane_type);
% The signed high word is zero exactly in [0, 2^bit_width). Within that
% interval, floor and ceiling have the same low bits only at a whole code.
% Wrapping the ceiling also distinguishes the top code from a fraction
% just above it. All code comparisons then use the same unbiased ADC type.
high_type = numerictype(1, 2, -adc_type.WordLength);
high = fi(projected, high_type, 'RoundingMethod', 'Floor', 'OverflowAction', 'Saturate');
lo_floor = fi(projected, adc_type, 'RoundingMethod', 'Floor', 'OverflowAction', 'Wrap');
lo_ceil = fi(projected, adc_type, 'RoundingMethod', 'Ceiling', 'OverflowAction', 'Wrap');
fits = all((storedInteger(high) == 0) & (lo_floor == codes) & (lo_ceil == codes));
end
