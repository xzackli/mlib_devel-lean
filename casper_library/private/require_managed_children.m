function require_managed_children(blk, names, diagnostic)
missing = names(~ismember(names, get_param(blk, 'Blocks')));
if ~isempty(missing)
    error(diagnostic, '%s is missing required blocks: %s.', blk, strjoin(missing, ', '));
end
end
