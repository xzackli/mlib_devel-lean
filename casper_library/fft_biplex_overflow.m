function output = fft_biplex_overflow(blk, source, n_streams, lanes_per_stream, lanes_per_group, position)
% Map contiguous biplex group flags to the streams that use their lanes.
n_streams = double(n_streams);
lanes_per_stream = double(lanes_per_stream);
lanes_per_group = double(lanes_per_group);
if lanes_per_stream == lanes_per_group
  output = source;
  return;
end

n_groups = n_streams*lanes_per_stream/lanes_per_group;
reuse_block(blk, 'biplex_of_expand', 'casper_library_flow_control/bus_expand', ...
    'mode', 'divisions of equal size', 'outputNum', num2str(n_groups), ...
    'outputWidth', '1', 'outputBinaryPt', '0', 'outputArithmeticType', '2', ...
    'Position', position);
add_line(blk, source, 'biplex_of_expand/1');

reuse_block(blk, 'biplex_of_pack', 'casper_library_flow_control/bus_create', ...
    'inputNum', num2str(n_streams), 'Position', position + [110 0 110 0]);
for stream = 0:n_streams-1
  first_group = floor(stream*lanes_per_stream/lanes_per_group) + 1;
  last_group = ceil((stream+1)*lanes_per_stream/lanes_per_group);
  group_count = last_group-first_group+1;
  if group_count == 1
    flag = ['biplex_of_expand/', num2str(first_group)];
  else
    reduction = ['biplex_of_stream', num2str(stream)];
    reuse_block(blk, reduction, 'xbsIndex_r4/Logical', 'logical_function', 'OR', ...
        'inputs', num2str(group_count), 'latency', '0', ...
        'Position', position + [55 30*stream 55 30*stream]);
    for group = 1:group_count
      add_line(blk, ['biplex_of_expand/', num2str(first_group+group-1)], ...
          [reduction, '/', num2str(group)]);
    end
    flag = [reduction, '/1'];
  end
  add_line(blk, flag, ['biplex_of_pack/', num2str(stream+1)]);
end
output = 'biplex_of_pack/1';
end
