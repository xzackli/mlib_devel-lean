function source = unsigned_coeff_rom(blk, name, words, width, latency, memory, address, position)
% Draw a ROM for uint64 words without passing inexact literals to its mask.
  if width <= 53
    draw_rom(blk, name, words, width, latency, memory, address, position);
    source = [name,'/1'];
    return;
  end

  % Every word in either ROM fits exactly in a double. Concatenate the two
  % reads in MSB-first order without adding a pipeline stage.
  low_name = [name,'_low'];
  high_name = [name,'_high'];
  low = bitand(words, uint64(intmax('uint32')));
  high = bitshift(words, -32);
  draw_rom(blk, low_name, low, 32, latency, memory, address, position + [0 50 0 50]);
  draw_rom(blk, high_name, high, width - 32, latency, memory, address, position);
  reuse_block(blk, name, 'xbsIndex_r4/Concat', ...
    'num_inputs', '2', 'Position', position + [100 0 60 50]);
  add_line(blk, [high_name,'/1'], [name,'/1']);
  add_line(blk, [low_name,'/1'], [name,'/2']);
  source = [name,'/1'];
end

function draw_rom(blk, name, words, width, latency, memory, address, position)
  reuse_block(blk, name, 'xbsIndex_r4/ROM', ...
    'depth', num2str(numel(words)), 'latency', latency, ...
    'arith_type', 'Unsigned', 'n_bits', num2str(width), 'bin_pt', '0', ...
    'initVector', mat2str(double(words(:).'), 17), ...
    'optimize', 'Speed', 'distributed_mem', memory, 'Position', position);
  add_line(blk, address, [name,'/1']);
end
