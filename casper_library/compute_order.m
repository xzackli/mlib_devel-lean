% Computes the cyclic order of a permutation
function order = compute_order(map)
order = 1;
if isempty(map)
    return;
end

n = numel(map);
if ~(isnumeric(map) || islogical(map)) || ~isreal(map) || ~isvector(map)
    error('compute_order:InvalidPermutation', 'Map must be a permutation of 0 through %d.', n-1);
end
map = double(map(:).');
if ~isequal(sort(map), 0:n-1)
    error('compute_order:InvalidPermutation', 'Map must be a permutation of 0 through %d.', n-1);
end

visited = false(1, n);
for start = 1:n
    if visited(start)
        continue;
    end
    index = start;
    cycle_length = 0;
    while ~visited(index)
        visited(index) = true;
        cycle_length = cycle_length + 1;
        index = map(index) + 1;
    end
    order = lcm(order, cycle_length);
end
end
