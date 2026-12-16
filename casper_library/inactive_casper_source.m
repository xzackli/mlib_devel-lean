function source = inactive_casper_source(blk, ancestor, reference, saved_source)
% Agree on one forwarded source across the link fields Simulink exposes.
% Callers can supply fields they have already read, including empty strings.
source = '';
status = get_param(blk, 'StaticLinkStatus');
if strcmp(status, 'none'), return, end
if nargin < 2 || isnumeric(ancestor), ancestor = get_param(blk, 'AncestorBlock'); end
if nargin < 3 || isnumeric(reference), reference = get_param(blk, 'ReferenceBlock'); end
if nargin < 4 || isnumeric(saved_source)
    saved_source = '';
    if strcmp(status, 'unresolved') || isfield(get_param(blk, 'ObjectParameters'), 'SourceBlock')
        try
            saved_source = get_param(blk, 'SourceBlock');
        catch ex
            if ~strcmp(ex.identifier, 'Simulink:Commands:ParamUnknown'), rethrow(ex); end
        end
    end
end
links = {reference, ancestor, saved_source};
links = links(~cellfun(@isempty, links));
links = unique(cellfun(@casper_library_forwarding_table, links, 'UniformOutput', false));
if numel(links) == 1, source = links{1}; end
end
