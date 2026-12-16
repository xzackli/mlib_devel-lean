function [type, names, values, readable] = unresolved_casper_mask(blk)
% An unresolved library reference can retain the type and raw dialog values
% in saved instance data while exposing no live mask workspace.
type = get_param(blk, 'MaskType');
names = {};
values = {};
readable = true;
if ~strcmp(get_param(blk, 'StaticLinkStatus'), 'unresolved'), return, end
% R2025a can read these properties even when ObjectParameters omits them.
if isempty(type)
    try
        type = get_param(blk, 'SourceType');
    catch ex
        if ~strcmp(ex.identifier, 'Simulink:Commands:ParamUnknown'), rethrow(ex); end
    end
end
if nargout > 1
    try
        data = get_param(blk, 'InstanceData');
    catch ex
        if ~strcmp(ex.identifier, 'Simulink:Commands:ParamUnknown'), rethrow(ex); end
        readable = false;
        return
    end
    % An empty array is Simulink's representation of no saved overrides.
    if isequal(data, []) || (isstruct(data) && isempty(data)), return, end
    if ~isstruct(data) || ~all(isfield(data, {'Name', 'Value'}))
        error('casper:unreadableInstanceData', 'Cannot read saved mask parameters for %s.', getfullname(blk));
    end
    names = {data.Name};
    values = {data.Value};
    if ~all(cellfun(@(name) ischar(name) && isrow(name) && isvarname(name), names)) || ...
            numel(unique(names)) ~= numel(names) || ...
            ~all(cellfun(@(value) ischar(value) && (isrow(value) || isempty(value)), values))
        error('casper:unreadableInstanceData', 'Invalid saved mask parameters for %s.', getfullname(blk));
    end
end
end
