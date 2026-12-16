function upgrade_convert_bias(blk)
% Prepare the stock convert source for mask initialization inside library links.
% With the defining library unlocked, run e.g.
%   upgrade_convert_bias('casper_library_misc/convert')
% Save that library, refresh its links, and update the consuming diagram.
% This migration is also required for linked BP-54 nearest-even conversions.
% Editable sources and older editable model instances also migrate on redraw.

check_mask_type(blk, 'convert');
editable_link = any(strcmp(get_param(blk, 'StaticLinkStatus'), {'none', 'inactive'}));
if is_library_block(blk)
    if strcmp(get_param(bdroot(blk), 'Lock'), 'on') || ~editable_link
        error('casper:convert:UpgradeLibrary', ...
            'Unlock the defining library, run upgrade_convert_bias on the source convert, and refresh its links.');
    end
    if strcmp(get_param(blk, 'MaskSelfModifiable'), 'off')
        set_param(blk, 'MaskSelfModifiable', 'on');
    end
elseif ~editable_link
    error('casper:convert:EditableDefinition', 'Select the editable source convert definition.');
end

% Preserve the current raw bias and binary point when upgrading a saved graph.
width = sprintf('max(1, %s)', get_param([blk '/force1'], 'bin_pt'));
reuse_block(blk, 'bias_unsigned', 'xbsIndex_r4/Reinterpret', ...
    'force_arith_type', 'on', 'arith_type', 'Unsigned', ...
    'force_bin_pt', 'on', 'bin_pt', '0', 'Position', [325 120 365 138]);
reuse_block(blk, 'bias_widen', 'xbsIndex_r4/Convert', ...
    'arith_type', 'Unsigned', 'n_bits', width, 'bin_pt', '0', ...
    'quantization', 'Truncate', 'overflow', 'Wrap', 'latency', '0', ...
    'Position', [390 120 430 138]);
connect(blk, 'almost_half', 'bias_unsigned', 1);
connect(blk, 'bias_unsigned', 'bias_widen', 1);
connect(blk, 'bias_widen', 'force2', 1);

% Duplicate the sign only on the selection path. All existing bit offsets
% remain valid, including MSB-relative sign tests and LSB-relative parity.
reuse_block(blk, 'parity_sign', 'xbsIndex_r4/Slice', ...
    'mode', 'Upper Bit Location + Width', 'bit1', '0', 'base1', 'MSB of Input', ...
    'nbits', '1', 'boolean_output', 'off', 'Position', [55 145 95 163]);
reuse_block(blk, 'parity_input', 'xbsIndex_r4/Concat', ...
    'num_inputs', '2', 'Position', [125 145 165 185]);
connect(blk, 'Reinterpret', 'parity_sign', 1);
connect(blk, 'parity_sign', 'parity_input', 1);
connect(blk, 'Reinterpret', 'parity_input', 2);
connect(blk, 'parity_input', 'bit', 1);
end

function connect(blk, source, dest, input)
dst = sprintf('%s/%d', dest, input);
ports = get_param([blk '/' dest], 'PortConnectivity');
prev = ports(input);
if prev.SrcBlock ~= -1
    if prev.SrcBlock == get_param([blk '/' source], 'Handle') && prev.SrcPort == 0
        return;
    end
    % Remove only this destination from an existing branch.
    old = sprintf('%s/%d', get_param(prev.SrcBlock, 'Name'), prev.SrcPort+1);
    delete_line(blk, old, dst);
end
add_line(blk, [source '/1'], dst, 'autorouting', 'on');
end
