function restore_output_signal(target, settings)
% Restore saved producer properties after connecting its final output line.
line = get_param(target, 'Line');
if line ~= -1 && ~isempty(settings.name)
    set_param(line, 'Name', settings.name);
end
params = settings.params;
for n = 1:2:numel(params)
    if ~isequaln(get_param(target, params{n}), params{n+1})
        set_param(target, params{n}, params{n+1});
    end
end
end
