function value = xilinx_counter_explicit_period()
% Newer Counter masks use a sample-period menu instead of a checkbox.
persistent cached
if isempty(cached)
    if ~bdIsLoaded('xbsIndex_r4'), load_system('xbsIndex_r4'); end
    source = 'xbsIndex_r4/Counter';
    counter = source;
    try
        default_value = get_param(counter, 'explicit_period');
    catch
        % add_block resolves forwarding links even if the index has no block at source.
        scratch = new_system;
        cleanup = onCleanup(@() close_system(scratch, 0));
        counter = add_block(source, [getfullname(scratch) '/c']);
        default_value = get_param(counter, 'explicit_period');
    end
    params = get_param(counter, 'ObjectParameters');
    supports_explicit = isfield(params, 'explicit_period') && isfield(params.explicit_period, 'Enum') && ...
        any(strcmpi(params.explicit_period.Enum, 'Explicit'));
    if supports_explicit || ~ismember(default_value, {'on', 'off'})
        cached = 'Explicit';
    else
        cached = 'on';
    end
end
value = cached;
end
