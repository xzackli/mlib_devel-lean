function finalize_tap_cmac(blk, cmac, sources, position)
check_tap_cmac_ports(cmac);
for k = 1:numel(sources)
    connect_missing(blk, [blk '/' sources{k}], 1, cmac, k);
end
connect_missing(blk, cmac, 1, [blk '/acc_out'], 1);
connect_missing(blk, cmac, 2, [blk '/valid_out'], 1);
if ~isempty(position)
    set_param(cmac, 'Position', position);
end
if ~cmac_wiring_intact(blk, cmac, sources)
    error('casper:cmacWiring', '%s dual_pol_cmac connections could not be restored.', blk);
end
end
