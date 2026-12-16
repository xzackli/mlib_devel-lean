function remove_incompatible_slr_delay(delay)
% A stock mask callback can run during its outer parameter setter.
dly = getSimulinkBlockHandle([delay '/dly']);
if dly ~= -1 && ~slr_delay_identity_ok(dly)
    delete_block(dly);
end
end
