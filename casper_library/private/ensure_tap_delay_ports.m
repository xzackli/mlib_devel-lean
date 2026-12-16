function ensure_tap_delay_ports(delay, delay_len, bram_latency, use_bram_delay)
if delay_len <= 0
    error('casper:tapDelayLength', '%s requires a positive delay length.', delay);
end
uncomment_tap_delay(delay, use_bram_delay, false);
ports = get_param(delay, 'PortHandles');
if isscalar(ports.Inport) && isscalar(ports.Outport) && ~has_execution_control_ports(ports) && ...
        tap_delay_parameters_intact(delay, delay_len, bram_latency, use_bram_delay)
    return;
end

% Mask initialization can be deferred, or the child can have a stale cache.
if use_bram_delay
    parameters = {'DelayLen', num2str(delay_len), 'bram_latency', num2str(bram_latency)};
    restore_numeric_bindings(delay, parameters, [delay_len, bram_latency]);
    set_param(delay, parameters{:});
    use_dsp48 = 'off';
    if any(strcmp('use_dsp48', get_param(delay, 'MaskNames')))
        use_dsp48 = get_param(delay, 'use_dsp48');
    end
    set_param(delay, 'UserData', []);
    delay_bram_init(delay, 'DelayLen', delay_len, 'bram_latency', bram_latency, ...
        'use_dsp48', use_dsp48, 'async', 'off');
else
    remove_incompatible_slr_delay(delay);
    restore_numeric_bindings(delay, {'DelayLen', num2str(delay_len)}, delay_len);
    set_param(delay, 'DelayLen', num2str(delay_len), 'UserData', []);
    delay_slr_init(delay, 'DelayLen', delay_len, 'async', 'off');
end
uncomment_tap_delay(delay, use_bram_delay, false);
ports = get_param(delay, 'PortHandles');
if ~isscalar(ports.Inport) || ~isscalar(ports.Outport) || has_execution_control_ports(ports)
    error('casper:tapDelayPorts', '%s must have one data input, one data output, and no control ports.', delay);
end
if ~tap_delay_parameters_intact(delay, delay_len, bram_latency, use_bram_delay)
    error('casper:tapDelayConfiguration', '%s does not have the requested delay parameters and wiring.', delay);
end
end
