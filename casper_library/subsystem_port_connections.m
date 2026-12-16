function [disconnect, reconnect, check_ports, restore_signals] = subsystem_port_connections(blk, match_names, boundary)
% Keep the branches incident on this subsystem, including both ends of a
% self-loop. Named delay ports may change ordinal during mask initialization.
if nargin < 2, match_names = false; end
if nargin < 3, boundary = false; end
[original, keys, outputs] = port_map(blk, match_names, boundary);
parent = get_param(blk, 'Parent');
pairs = zeros(0, 2);
for port = original
    line = root_line(get_param(port, 'Line'));
    if line == -1, continue, end
    src = get_param(line, 'SrcPortHandle');
    destinations = get_param(line, 'DstPortHandle');
    for dst = destinations(:).'
        if src ~= -1 && dst ~= -1 && (src == port || dst == port)
            pairs(end+1, :) = [src dst];
        end
    end
end
pairs = unique(pairs, 'rows', 'stable');
[local, indices] = ismember(pairs, original);
line_names = cell(1, numel(original));
for k = setdiff(1:numel(original), outputs)
    line = root_line(get_param(original(k), 'Line'));
    if line ~= -1, line_names{k} = get_param(line, 'Name'); end
end
signals = arrayfun(@saved_output_signal, original(outputs), 'UniformOutput', false);
disconnect = @disconnect_original;
reconnect = @connect_to;
check_ports = @mapped_ports;
restore_signals = @apply_signals;

    function mapped = mapped_ports(target)
        [handles, target_keys] = port_map(target, match_names, boundary);
        [found, index] = ismember(keys, target_keys);
        connected = indices(local);
        required = [connected(:); outputs(:)];
        if any(~found(required))
            error('casper:missingDelayPort', 'Replacement %s is missing a saved port.', getfullname(target));
        end
        mapped = zeros(size(original));
        mapped(found) = handles(index(found));
    end

    function disconnect_original()
        for j = 1:size(pairs, 1)
            branch = get_param(pairs(j, 2), 'Line');
            if branch ~= -1 && get_param(root_line(branch), 'SrcPortHandle') == pairs(j, 1)
                delete_line(branch);
            end
        end
    end

    function connect_to(target)
        mapped = mapped_ports(target);
        edges = pairs;
        edges(local) = mapped(indices(local));
        for j = 1:size(edges, 1)
            line = root_line(get_param(edges(j, 2), 'Line'));
            if line == -1 || get_param(line, 'SrcPortHandle') ~= edges(j, 1)
                add_line(parent, edges(j, 1), edges(j, 2), 'autorouting', 'on');
            end
        end
        apply_signals(target);
    end

    function apply_signals(target)
        mapped = mapped_ports(target);
        for j = find(~cellfun(@isempty, line_names))
            line = root_line(get_param(mapped(j), 'Line'));
            if line ~= -1, set_param(line, 'Name', line_names{j}); end
        end
        for j = 1:numel(outputs)
            port = mapped(outputs(j));
            restore = signals{j};
            restore(port);
        end
    end
end

function [handles, keys, outputs] = port_map(blk, match_names, boundary)
ports = get_param(blk, 'PortHandles');
handles = [];
keys = {};
outputs = [];
for field = fieldnames(ports).'
    kind = field{1};
    group = ports.(kind);
    if isempty(group), continue, end
    if ~boundary && ~ismember(kind, {'Inport', 'Outport'})
        error('casper:unsupportedDelayPort', 'Cannot migrate %s with a %s port.', getfullname(blk), kind);
    end
    labels = arrayfun(@num2str, 1:numel(group), 'UniformOutput', false);
    if match_names
        labels = cell(1, numel(group));
        children = find_system(getfullname(blk), 'SearchDepth', 1, 'LookUnderMasks', 'all', ...
            'FollowLinks', 'on', 'IncludeCommented', 'on', 'BlockType', kind);
        for j = 1:numel(children)
            index = str2double(get_param(children{j}, 'Port'));
            if index > numel(group) || ~isempty(labels{index})
                error('casper:missingDelayPort', 'Ambiguous %s numbering on %s.', kind, getfullname(blk));
            end
            labels{index} = get_param(children{j}, 'Name');
        end
        if any(cellfun(@isempty, labels))
            error('casper:missingDelayPort', 'Could not identify every %s on %s.', kind, getfullname(blk));
        end
    end
    if strcmp(kind, 'Outport'), outputs = numel(handles) + (1:numel(group)); end
    handles = [handles group(:).'];
    keys = [keys strcat([kind '/'], labels)];
end
end

function line = root_line(line)
while line ~= -1
    ancestor = get_param(line, 'LineParent');
    if ancestor == -1, return, end
    line = ancestor;
end
end
