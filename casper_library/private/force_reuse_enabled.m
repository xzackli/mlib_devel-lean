function enabled = force_reuse_enabled()
% Match reuse_block for a base variable or a zero-argument function.
enabled = evalin('base', 'exist(''casper_force_reuse_block'')') && ...
    evalin('base', 'casper_force_reuse_block');
end
