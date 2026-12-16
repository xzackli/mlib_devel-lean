function [restore, settings] = saved_output_signal(port)
% Signal logging, test points and explicit resolution belong to the producer.
names = {'TestPoint', 'DataLogging', 'DataLoggingNameMode', 'DataLoggingName', ...
    'DataLoggingLimitDataPoints', 'DataLoggingMaxPoints', 'DataLoggingDecimateData', ...
    'DataLoggingDecimation', 'DataLoggingSampleTime', 'MustResolveToSignalObject', ...
    'RTWStorageClass', 'RTWStorageTypeQualifier'};
info = get_param(port, 'ObjectParameters');
params = {};
for k = 1:numel(names)
    name = names{k};
    if isfield(info, name) && ~any(strcmpi(info.(name).Attributes, 'read-only'))
        params(end+1:end+2) = {name, get_param(port, name)};
    end
end

line = get_param(port, 'Line');
signal_name = '';
if line ~= -1, signal_name = get_param(line, 'Name'); end
settings = struct('name', signal_name, 'params', {params});
restore = @(target) restore_output_signal(target, settings);
end
