%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%
%                                                                             %
%   Karoo Array Telesope                                                      %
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

function [dout, result] = doubles2unsigned(din, n_bits, bin_pt, max_word_size)
% Quantize signed lanes and pack them into uint64 words, most significant first.
  validateattributes(din, {'numeric', 'logical'}, {'real', '2d'});
  validateattributes(n_bits, {'numeric', 'logical'}, {'real', 'finite', 'integer', 'nonnegative'});
  validateattributes(bin_pt, {'numeric', 'logical'}, {'real', 'finite', 'integer'});
  if islogical(max_word_size), max_word_size = double(max_word_size); end
  validateattributes(max_word_size, {'numeric'}, {'scalar', 'integer', '>=', 1, '<=', 64});

  [rows, columns] = size(din);
  if ~isequal(size(n_bits), size(bin_pt)) || ...
      ~(isscalar(n_bits) || isequal(size(n_bits), [1, columns]))
    error('casper:InvalidLaneDimensions', ...
      'Provide one width and binary point per data column, or scalars for all columns.');
  end

  % Only the widths, shifts and offsets are represented as doubles.
  n_bits = double(n_bits);
  bin_pt = double(bin_pt);
  max_word_size = double(max_word_size);
  if isscalar(n_bits)
    n_bits = repmat(n_bits, 1, columns);
    bin_pt = repmat(bin_pt, 1, columns);
  end
  total_bits = sum(n_bits);
  if total_bits >= flintmax || any(abs(bin_pt) >= flintmax)
    error('casper:UnsupportedFixedPointFormat', ...
      'Lane widths and binary points must permit exact bit offsets.');
  end

  words_required = ceil(total_bits / max_word_size);
  dout = zeros(rows, words_required, 'uint64');
  result = 0;
  if rows == 0 || words_required == 0
    return;
  end

  % Fill each physical word from its low end, starting with the rightmost lane.
  dest = words_required;
  used = 0;
  for column = columns:-1:1
    width = n_bits(column);
    if width == 0
      continue;
    end
    values = full(din(:, column));
    [magnitude, shift] = quantized_magnitude(values, bin_pt(column), width);
    negative = values < 0 & magnitude ~= 0;
    % Any magnitude bit at or above the sign position reaches a signed limit.
    overflow = bitshift(magnitude, -min(64, max(0, width - 1 - shift))) ~= 0;
    positive_max = overflow & ~negative;

    % Saturating negative values have only the sign bit set.
    magnitude(overflow & negative) = uint64(1);
    shift(overflow & negative) = width - 1;

    % A negative code is the complement of its scaled magnitude minus one.
    % Subtract from the significand and fill the bits below the shift with ones.
    magnitude(negative) = magnitude(negative) - uint64(1);
    offset = 0;
    while offset < width
      take = min(width - offset, max_word_size - used);
      relative_shift = shift - offset;
      chunk = bitshift(magnitude, max(-64, min(64, relative_shift)));
      if any(negative)
        chunk(negative) = bitcmp(bitor(chunk(negative), low_bits_mask(relative_shift(negative))));
      end
      chunk = bitand(chunk, low_bits_mask(take));
      chunk(positive_max) = low_bits_mask(min(take, width - 1 - offset));
      dout(:, dest) = bitor(dout(:, dest), bitshift(chunk, used));

      offset = offset + take;
      used = used + take;
      if used == max_word_size
        dest = dest - 1;
        used = 0;
      end
    end
  end
end

function [magnitude, shift] = quantized_magnitude(values, bin_pt, width)
  if isinteger(values)
    magnitude = uint64(values);
    negative = values < 0;
    % Add one before negation so the minimum signed integer is representable.
    if any(negative)
      magnitude(negative) = uint64(-(values(negative) + 1)) + uint64(1);
    end
    shift = repmat(bin_pt, size(values));
  else
    % A NaN padding cell contributes zero bits to its lane.
    values(isnan(values)) = 0;
    % Infinity reaches the sign bit for any binary point. The caller clamps
    % this magnitude to the appropriate signed endpoint using the input sign.
    finite = ~isinf(values);
    magnitude = ones(size(values), 'uint64');
    shift = repmat(width - 1, size(values));
    % Keep each finite significand and its scale separate to avoid overflow.
    [fraction, exponent] = log2(abs(double(values(finite))));
    magnitude(finite) = uint64(fraction .* 2^53);
    shift(finite) = exponent + bin_pt - 53;
  end

  % A right shift rounds away from zero when the highest discarded bit is set.
  down = shift < 0;
  if any(down)
    discard = -shift(down);
    unrounded = magnitude(down);
    half_bit = bitand(bitshift(unrounded, -min(discard - 1, 64)), uint64(1));
    magnitude(down) = bitshift(unrounded, -min(discard, 64)) + half_bit;
    shift(down) = 0;
  end
end

function mask = low_bits_mask(width)
  mask = bitshift(intmax('uint64'), min(64, max(0, width)) - 64);
end
