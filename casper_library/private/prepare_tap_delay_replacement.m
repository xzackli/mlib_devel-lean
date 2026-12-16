function prepare_tap_delay_replacement(delay)
load_system('casper_library_delays');
if ~strcmp(get_param(delay, 'Commented'), 'off')
    set_param(delay, 'Commented', 'off');
end
% Leave the data edges and other branches of the controls' nets in place.
[~, controls] = has_execution_control_ports(get_param(delay, 'PortHandles'));
for port = controls
    line = get_param(port, 'Line');
    if line ~= -1, delete_line(line); end
end
end
