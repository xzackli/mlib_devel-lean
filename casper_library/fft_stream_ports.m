function names = fft_stream_ports(blk, block_type, first_port, n_streams, n_lanes, prefix, suffix)
% Reuse the existing block for each surviving (stream, lane). The caller
% assigns its new Port number when drawing the data ports in order.
first_port = double(first_port);
n_streams = double(n_streams);
n_lanes = double(n_lanes);
names = port_names(n_streams, n_lanes, prefix, suffix);
ports = find_system(blk, 'LookUnderMasks', 'all', 'SearchDepth', 1, 'BlockType', block_type);
legacy_pattern = ['^', prefix, '\d+(_\d+)?', suffix, '$'];
old_names = cell(size(ports));
old_indices = zeros(size(ports));
handles = zeros(size(ports));
for k = 1:numel(ports)
  old_names{k} = get_param(ports{k}, 'Name');
  if ~isempty(regexp(old_names{k}, legacy_pattern, 'once'))
    handles(k) = get_param(ports{k}, 'Handle');
    old_indices(k) = str2double(get_param(handles(k), 'Port')) - first_port + 1;
  end
end
data = old_indices > 0;
if ~any(data), return; end
handles = reshape(handles(data), 1, []);
old_names = reshape(old_names(data), 1, []);
old_indices = reshape(old_indices(data), 1, []);

% Stream 1 lane 0 always has the unique two-digit label. Its old number
% gives the stride of the drawn ports, even when the mask has been edited.
old_lanes = max(old_indices);
second_stream = find(strcmp(old_names, [prefix, '10', suffix]), 1);
if ~isempty(second_stream) && old_indices(second_stream) > 1
  old_lanes = old_indices(second_stream) - 1;
end
old_streams = ceil(max(old_indices)/old_lanes);
[old_labels, old_legacy] = port_names(old_streams, old_lanes, prefix, suffix);
[matched, old_coords] = ismember(old_names, old_labels);
% An undelimited collision can only be identified with its old number.
legacy_match = ~matched & strcmp(old_names, old_legacy(old_indices)) & ...
    ~ismember(old_indices, old_coords(matched));
old_coords(legacy_match) = old_indices(legacy_match);

stream = floor((old_coords-1)/old_lanes);
lane = mod(old_coords-1, old_lanes);
keep = old_coords > 0 & stream < n_streams & lane < n_lanes;
new_indices = stream(keep)*n_lanes + lane(keep) + 1;
rename = keep;
rename(keep) = ~strcmp(old_names(keep), names(new_indices));

% Vacate old names first, including any retired port whose name would be
% reused for a different coordinate. The caller cleans up retired blocks.
for k = find(rename | (~keep & ismember(old_names, names)))
  temporary_name = ['old_', old_names{k}];
  while getSimulinkBlockHandle([blk, '/', temporary_name]) ~= -1
    temporary_name = ['old_', temporary_name];
  end
  set_param(handles(k), 'Name', temporary_name);
end
retained = handles(keep);
renamed = rename(keep);
for k = find(renamed)
  set_param(retained(k), 'Name', names{new_indices(k)});
end
end

function [names, legacy] = port_names(n_streams, n_lanes, prefix, suffix)
legacy = cell(1, n_streams*n_lanes);
for stream = 0:n_streams-1
  for lane = 0:n_lanes-1
    legacy{stream*n_lanes+lane+1} = sprintf('%s%d%d%s', prefix, stream, lane, suffix);
  end
end
names = legacy;
if isempty(names), return; end
[~, ~, groups] = unique(legacy);
counts = accumarray(groups(:), 1);
for index = find(reshape(counts(groups), 1, []) > 1)
  stream = floor((index-1)/n_lanes);
  lane = mod(index-1, n_lanes);
  names{index} = sprintf('%s%d_%d%s', prefix, stream, lane, suffix);
end
end
