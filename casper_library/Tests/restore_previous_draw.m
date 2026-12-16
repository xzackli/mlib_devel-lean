function mask_args = restore_previous_draw(blk, version)
% Reproduce save_state's UserData for an older drawing in memory.
% Most blocks save 'draw_version' as a top-level key after their defaults.
% bus_mult keeps it inside defaults. Without a version, drop the key.
saved = get_param(blk, 'UserData');
params = saved.parameters;
keys = fieldnames(params);
assert(strcmp(keys{1}, 'defaults'));
if isfield(params, 'draw_version')
    old = rmfield(params, 'draw_version');
    keys = fieldnames(old);
    values = struct2cell(old);
    args = reshape([keys.'; values.'], 1, []);
    mask_args = args(3:end);
    if nargin == 2
        args = [args(1:2), {'draw_version', version}, mask_args];
    end
else
    values = struct2cell(params);
    args = reshape([keys.'; values.'], 1, []);
    mask_args = args(3:end);
    defaults = params.defaults;
    slot = 2*find(strcmp(defaults(1:2:end), 'draw_version'));
    assert(isscalar(slot));
    if nargin == 2
        defaults{slot} = version;
    else
        defaults(slot-1:slot) = [];
    end
    args = [{'defaults', defaults}, mask_args];
end
save_state(blk, args{:});
assert(same_state(blk, args{:}));
end
