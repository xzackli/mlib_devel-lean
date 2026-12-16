function legacy = is_legacy_bram_delay_mask(mask_names)
legacy = numel(mask_names) == 2 && all(ismember({'DelayLen', 'bram_latency'}, mask_names));
end
