function match = is_unlinked_legacy_pipeline(blk)
% Only the complete, single-parameter CASPER mask identifies a broken link.
match = false;
if ~strcmp(get_param(blk, 'StaticLinkStatus'), 'none') || ...
        ~strcmp(get_param(blk, 'MaskType'), 'pipeline') || ...
        ~isequal(get_param(blk, 'MaskNames'), {'latency'}) || ...
        ~strcmp(get_param(blk, 'MaskVariables'), 'latency=@1;')
    return
end
mask = Simulink.Mask.get(blk);
param = mask.getParameter('latency');
callback = strtrim(get_param(blk, 'MaskInitialization'));
match = strcmp(param.Type, 'edit') && strcmp(param.Evaluate, 'on') && ...
    ~isempty(regexp(callback, '^pipeline_init\s*\(\s*gcb(?:\s*\(\s*\))?\s*,\s*''latency''\s*,\s*latency\s*\)\s*;?$', 'once'));
end
