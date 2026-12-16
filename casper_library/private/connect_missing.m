function connect_missing(blk, source, out, destination, in)
if block_input_matches(source, out, destination, in)
    return;
end

src = get_param(source, 'PortHandles');
dst = get_param(destination, 'PortHandles');
src = src.Outport(out);
dst = dst.Inport(in);
% Delete only the wrong branch or dangling stub at this input.
stub = get_param(dst, 'Line');
if stub ~= -1, delete_line(stub); end
try
    add_line(blk, src, dst, 'autorouting', 'on');
catch ex
    % A line left hanging from the output can prevent attachment. Keep
    % existing fanout intact and retry only if the line has no destinations.
    line = get_param(src, 'Line');
    if line == -1 || any(get_param(line, 'DstPortHandle') ~= -1), rethrow(ex); end
    delete_line(line);
    add_line(blk, src, dst, 'autorouting', 'on');
end
end
