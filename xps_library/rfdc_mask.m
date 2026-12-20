% Known work to do and issues to fix:

% TODO: Sanitize and validate NCO freq range for fine mixer mode

% TODO: there is only a specific range of suggested tested frequencies for
% the fbdiv parameter that is tested within the specification given on
% DS926. These should be the ones that Vivado displays a warning when
% selected. Extend the same warning here. Need to figure out that range.

% NOTE: Only maxis_tdata field implemented. The ADC ignores tready and it is
% reasonably accurate to assume that the data will be valid before the user
% design is ready. Also, problems are typically handled and reported through
% the IRQ.

function [] = rfdc_mask(gcb,force)
  if strcmp(bdroot, 'xps_library')
    % exit early as to not run initialization for building out xps_library models
    return
  end

  % Disable link
  set_param(gcb, 'LinkStatus', 'inactive');

  msk = Simulink.Mask.get(gcb);

  [gen, adc_tile_arch, dac_tile_arch, adc_num_tile, dac_num_tile, fs_max, fs_min] = get_rfsoc_properties(gcb);

  adcbits = 16;
  gw_arith_type = 'Unsigned';
  gw_bin_pt = 0;

  % gateway name for the block
  base_gw_name = clear_name(gcb);
  adc_gate = 1;
  dac_gate = 0;

  maxis_template = 'm%d%d_axis_tdata';
  saxis_template = 's%d%d_axis_tdata';

  max_tiles = 8;
  num_tiles = adc_num_tile + dac_num_tile;
  lastTile = 224+num_tiles-1;

  % ADC tile/slices configuration
  if strcmp(adc_tile_arch, 'quad')
    adc_prefix = 'QT';
    num_adc_slices = 4;
    adc_slices = zeros(adc_num_tile, 4);
  elseif strcmp(adc_tile_arch, 'dual')
    adc_prefix = 'DT';
    num_adc_slices = 2;
    adc_slices = zeros(adc_num_tile, 2);
  end

  % DAC tiles/slices configuration
  if strcmp(dac_tile_arch, 'quad')
    dac_prefix = 'QT';
    num_dac_slices = 4;
    dac_slices = zeros(dac_num_tile, 4);
  elseif strcmp(dac_tile_arch, 'dual')
    dac_prefix = 'DT';
    num_dac_slices = 2;
    dac_slices = zeros(dac_num_tile, 2);
  end

  % check which tiles are enabled
  %`tiles` represents all `max_tiles` in order; 1 is 'enabled', 0 is 'disabled'
  tiles = zeros(max_tiles, 1);
  for t = 224:lastTile % Xilinx tile mapping PG269 (v2.4, pg.11)
    if chk_mask_param(msk, ['Tile', num2str(t), '_enable'], 'on')
      tiles(t-223) = 1;
    end
  end

  % enforce that at least one tile is enabled
  if (max(tiles) == 0)
    error('At least one ADC or DAC tile must be enabled');
    return
  end

  % Collect the slice settings used to draw the interfaces and compare state.
  adc_data_mode = cell(size(adc_slices));
  adc_mixer_type = cell(size(adc_slices));
  adc_mixer_mode = cell(size(adc_slices));
  adc_widths = zeros(size(adc_slices));
  dac_data_mode = cell(size(dac_slices));
  dac_mixer_type = cell(size(dac_slices));
  dac_mixer_mode = cell(size(dac_slices));
  dac_widths = zeros(size(dac_slices));
  for t = 224:lastTile
    if t < 228
      row = t-223;
      for a = 0:(num_adc_slices-1)
        slice = sprintf('t%d_%s_adc%d_', t, adc_prefix, a);
        adc_slices(row, a+1) = chk_mask_param(msk, [slice, 'enable'], 'on');
        if tiles(row)
          dec_interp_opts(gcb, t, a, gen, adc_prefix);
        end
        adc_data_mode{row, a+1} = get_param(gcb, [slice, 'digital_output']);
        adc_mixer_type{row, a+1} = get_param(gcb, [slice, 'mixer_type']);
        if tiles(row) && adc_slices(row, a+1) && strcmp(adc_mixer_type{row, a+1}, 'Fine')
          validate_nco_phase(gcb, msk, slice);
        end
        adc_mixer_mode{row, a+1} = get_param(gcb, [slice, 'mixer_mode']);
        adc_widths(row, a+1) = str2double(get_param(gcb, [slice, 'sample_per_cycle']));
      end
      if tiles(row) && ~any(adc_slices(row,:))
        error('At least one ADC slice must be enabled on each enabled ADC tile');
      end

    else
      row = t-227;
      if tiles(t-223)
        for d = 0:(num_dac_slices-1)
          dec_interp_opts(gcb, t, d, gen, dac_prefix);
        end
        update_axis_clk_label(gcb, t);
      end
      for d = 0:(num_dac_slices-1)
        slice = sprintf('t%d_%s_dac%d_', t, dac_prefix, d);
        dac_slices(row, d+1) = chk_mask_param(msk, [slice, 'enable'], 'on');
        dac_data_mode{row, d+1} = get_param(gcb, [slice, 'analog_output']);
        dac_mixer_type{row, d+1} = get_param(gcb, [slice, 'mixer_type']);
        dac_mixer_mode{row, d+1} = get_param(gcb, [slice, 'mixer_mode']);
        dac_widths(row, d+1) = str2double(get_param(gcb, [slice, 'sample_per_cycle']));
        if tiles(t-223) && dac_slices(row, d+1)
          if ~isfinite(dac_widths(row, d+1))
            error('casper:RFDCInvalidDACWidth', ...
              '%s: tile %d DAC slice %d has no legal AXIS width. Check the sample rate and interpolation.', ...
              gcb, t, d);
          end
          if strcmp(dac_mixer_type{row, d+1}, 'Fine')
            validate_nco_phase(gcb, msk, slice);
          end
        end
      end
      if tiles(t-223) && ~any(dac_slices(row,:))
        error('At least one DAC slice must be enabled on each enabled DAC tile');
      end
    end
  end

  % get ADC and DAC MTS selection
  mts_adc = zeros(adc_num_tile,1);
  for t = 224:227
    mts_adc(t-223) = chk_mask_param(msk, ['t',num2str(t),'_enable_mts'], 'on');
  end
  mts_adc_enabled = mts_adc(1);

  mts_dac = zeros(dac_num_tile,1);
  for t = 228:lastTile
    mts_dac(t-227) = chk_mask_param(msk, ['t',num2str(t),'_enable_mts'], 'on');
  end

  % get Real-time status port selection
  if chk_param(gcb, 'ADCRTS', 'on')
    rts_ports = 1;
  else
    rts_ports = 0;
  end

  for tile = 224:231
    QTConf = msk.getDialogControl(sprintf('t%d_QuadTileConfig', tile));
    DTConf = msk.getDialogControl(sprintf('t%d_DualTileConfig', tile));
    if tile < 228 % adc
      if strcmp(adc_tile_arch, 'quad')
        QTConf.Visible = 'on';
        DTConf.Visible = 'off';
      else
        QTConf.Visible = 'off';
        DTConf.Visible = 'on';
      end
    else % dac
      if strcmp(dac_tile_arch, 'quad')
        QTConf.Visible = 'on';
        DTConf.Visible = 'off';
      else
        QTConf.Visible = 'off';
        DTConf.Visible = 'on';
      end
    end

    % disable/enable tile configuration tabs in mask
    tileContainer = msk.getDialogControl(sprintf('Tile%d_container', tile));
    if tile > lastTile
      tileContainer.Visible = 'off';
    else
      tileContainer.Visible = 'on';
    end
  end % tile = 224:231

  % enable 'System Clocking' configuration tab for gen3 silicon
  SystemClocking = msk.getDialogControl('SystemClocking');
  if gen > 1
      SystemClocking.Visible = 'on';
  else
      SystemClocking.Visible = 'off';
  end

  % validate MTS across all enabled ADC and DAC tiles (PG269 master Tiles 224 and 228)
  if (mts_adc(1) && ~tiles(1)) || ...
      (any(tiles(2:adc_num_tile) & mts_adc(2:end)) && ~(tiles(1) && mts_adc(1)))
    error('Tile 224 must be enabled with Multi-Tile Synchronization on when using MTS on ADC tiles');
    return
  end

  if (mts_dac(1) && ~tiles(5)) || ...
      (any(tiles(6:num_tiles) & mts_dac(2:end)) && ~(tiles(5) && mts_dac(1)))
    error('Tile 228 must be enabled with Multi-Tile Synchronization on when using MTS on DAC tiles');
    return
  end

  % Dialog updates and validation also run when the drawing is current.
  rfdc_system_clocking_config(gcb);
  plat_blk = find_system(gcs, 'SearchDepth', 1, 'FollowLinks', 'on', ...
    'LookUnderMasks', 'all', 'Tag', 'xps:xsg');
  platform = get_param(plat_blk{1}, 'hw_sys');

  % flatstrcell hashes only length(c) elements of each cell array.
  state_args = {'DrawingVersion', 1, 'Platform', platform, 'Generation', gen, ...
    'Tiles', tiles, 'ADCSlices', adc_slices, 'DACSlices', dac_slices, ...
    'ADCTileArch', adc_tile_arch, 'DACTileArch', dac_tile_arch, ...
    'ADCDigitalData', adc_data_mode(:), 'DACAnalogData', dac_data_mode(:), ...
    'ADCMixerType', adc_mixer_type(:), 'DACMixerType', dac_mixer_type(:), ...
    'ADCMixerMode', adc_mixer_mode(:), 'DACMixerMode', dac_mixer_mode(:), ...
    'ADCWidths', adc_widths, 'DACWidths', dac_widths, ...
    'ADCEnableMTS', mts_adc, 'DACEnableMTS', mts_dac, ...
    'RTSPorts', rts_ports, 'ModelName', base_gw_name};

  if force || ~same_state_exact(gcb, state_args{:})
    check_legacy_rts_wiring(gcb);

    % initial position offsets for drawing
    xpos = 0;
    ypos = 40;
    port_num = 1;

    invalidate_state(gcb);
    delete_lines(gcb);

    % update ADC tile interfaces for enabled tiles, interface name mXY_axis: X-Tile index, Y-ADC index
    for t = 224:227
      if tiles(t-223) % check if the tile is enabled
        for a = 0:(num_adc_slices-1)
          if adc_slices(t-223,a+1) % check if the slice is on
            n_bits = adc_widths(t-223,a+1)*adcbits;

            if strcmp(adc_tile_arch, 'quad')
              %only draw the gw if this is not an odd tile configured in IQ->IQ mode
              mixertype = adc_mixer_type{t-223,a+1};
              if ~strcmp(mixertype,'Off')
                maxis = sprintf(maxis_template, t-224, a);
                [ypos, port_num] = add_gw(gcb, base_gw_name, gw_arith_type, n_bits, gw_bin_pt, maxis, port_num, xpos, ypos, adc_gate);
              end
            else
              % If not a quad tile we need to look at the mixer/digital output to determine what ports to activate.
              % The quad tile outputs IQ on the same stream. The Dual tile uses the alternate adc path
              mixer_mode = adc_mixer_mode{t-223,a+1};
              if strcmpi(adc_data_mode{t-223,a+1}, 'Real')
                maxis = sprintf(maxis_template, t-224, 2*a);
                [ypos, port_num] = add_gw(gcb, base_gw_name, gw_arith_type, n_bits, gw_bin_pt, maxis, port_num, xpos, ypos, adc_gate);

              else % digital mode is I/Q
                if strcmpi(mixer_mode, 'Real -> I/Q')
                  %only need to draw the one port, not two at a time
                  maxis = sprintf(maxis_template, t-224, 2*a);
                  [ypos, port_num] = add_gw(gcb, base_gw_name, gw_arith_type, n_bits, gw_bin_pt, maxis, port_num, xpos, ypos, adc_gate);

                  maxis = sprintf(maxis_template, t-224, 2*a+1);
                  [ypos, port_num] = add_gw(gcb, base_gw_name, gw_arith_type, n_bits, gw_bin_pt, maxis, port_num, xpos, ypos, adc_gate);

                elseif strcmpi(mixer_mode, 'I/Q -> I/Q')
                  % In this case ADC 1 must be enabled so here we are assuming that the gui logic has been
                  % correct to pass adc = [0 ,1] and the both interfaces will be subsequently created
                  maxis = sprintf(maxis_template, t-224, a);
                  [ypos, port_num] = add_gw(gcb, base_gw_name, gw_arith_type, n_bits, gw_bin_pt, maxis, port_num, xpos, ypos, adc_gate);

                else
                  if mod(a,2) %if odd slice, might have mixer mode mode 'off'
                    if strcmpi(adc_mixer_mode{t-223,a}, 'I/Q -> I/Q')
                        %good to go, don't need to make a gw for this
                    else
                      errstr = 'Unexpected value %s for Odd Slice Mixer Mode detected when ADC Ditital Ouput is I/Q mode, this is a bug';
                      error(sprintf(errstr, mixer_mode));
                    end
                  else
                    errstr = 'Unexpected value %s for Even Slice Mixer Mode detected when ADC Ditital Ouput is I/Q mode, this is a bug';
                    error(sprintf(errstr, mixer_mode));
                  end
                end
              end
            end % strcmp(adc_tile_arc, 'qaud')
          end
        end % a = adcs
      end
    end % t = tiles

    % update DAC tiles
    for t = 228:lastTile
      if tiles(t-223) % check if the tile is on
        for a = 0:(num_dac_slices-1)
          if dac_slices(t-227,a+1) % check if the slice is on
            n_bits = dac_widths(t-227,a+1)*adcbits;

            if strcmp(dac_tile_arch, 'quad')
              % only make port if this is not a odd slice used in IQ->IQ
              mixertype = dac_mixer_type{t-227,a+1};
              if ~strcmp(mixertype,'Off')
                maxis = sprintf(saxis_template, t-228, a);
                [ypos, port_num] = add_gw(gcb, base_gw_name, gw_arith_type, n_bits, gw_bin_pt, maxis, port_num, xpos, ypos, dac_gate);
              end

            else % dac dual-tile stuff
              if strcmpi(dac_data_mode{t-227,a+1}, 'Real')
                maxis = sprintf(saxis_template, t-228, a);
                [ypos, port_num] = add_gw(gcb, base_gw_name, gw_arith_type, n_bits, gw_bin_pt, maxis, port_num, xpos, ypos, dac_gate);

              else % dac analog mode is I/Q
                % only the base slice (0 or 2) gets created
                if (a == 0 || a == 2)
                  maxis = sprintf(saxis_template, t-228, a);
                  [ypos, port_num] = add_gw(gcb, base_gw_name, gw_arith_type, n_bits, gw_bin_pt, maxis, port_num, xpos, ypos, dac_gate);
                end
              end
            end % strcmp(dac_tile_arch, 'quad')
          end
        end % a = dacs
      end
    end % t = tiles

    if rts_ports
      % Append the RTS inport and outport pairs after all converter data pairs.
      add_rts_ports(gcb, gen, mts_adc_enabled, adc_tile_arch, num_adc_slices, tiles, adc_slices, port_num);
    end

    clean_blocks(gcb);
    save_state(gcb, state_args{:});
  end % ~same_state

end % function rfdc_mask

%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%

function validate_nco_phase(blk, msk, slice)
  field = [slice, 'nco_phase'];
  if isempty(msk.getParameter(field))
    return  % Older masks use the IP default.
  end
  phase = eval_param(blk, field);
  if ischar(phase)
    phase = str2double(phase);
  end
  if ~isnumeric(phase) || ~isscalar(phase) || ~isreal(phase) || ...
      ~isfinite(phase) || phase ~= fix(phase) || phase < -180 || phase > 180
    error('casper:RFDCInvalidNCOPhase', ...
      '%s: %s must be a whole number of degrees between -180 and 180 (mask value "%s").', ...
      blk, field, get_param(blk, field));
  end
end

function check_legacy_rts_wiring(gcb)
  % A saved RTS port may precede a DAC port because both used the same
  % ordinal. In that case the parent lines alone cannot tell us the intent.
  handles = get_param(gcb, 'PortHandles');
  types = {'Inport', 'Outport'};
  dac_patterns = {'^s[0-3][0-3]_axis_tdata$', '^s[0-3][0-3]_axis_tdata_sim$'};
  rts_patterns = {'^adc[0-3]_rts_in$', '^adc[0-3]_rts_out$'};
  for k = 1:numel(types)
    blocks = find_system(gcb, 'SearchDepth', 1, 'LookUnderMasks', 'all', 'BlockType', types{k});
    if numel(blocks) < 2
      continue
    end
    [ordinals, order] = sort(cellfun(@str2double, get_param(blocks, 'Port')));
    names = get_param(blocks(order), 'Name');
    first_rts = find(~cellfun(@isempty, regexp(names, rts_patterns{k}, 'once')), 1, 'first');
    last_dac = find(~cellfun(@isempty, regexp(names, dac_patterns{k}, 'once')), 1, 'last');
    if ~isempty(first_rts) && ~isempty(last_dac) && first_rts < last_dac
      ports = handles.(types{k});
      for i = first_rts:last_dac
        if get_param(ports(ordinals(i)), 'Line') ~= -1
          error('casper:RFDCWiringMigration', ...
            ['%s has a legacy DAC/RTS port order with a connected parent line at %s. ' ...
             'Record and disconnect the affected parent lines, update the mask, then reconnect by signal name.'], ...
            gcb, names{i});
        end
      end
    end
  end
end

function [ypos, port_num] = add_gw(gcb, base_gw_name, arith_type, n_bits, bin_pt, maxis, port_num, xpos, ypos, type)
  if type == 1 %1 is adc
    iport = sprintf('%s_sim', maxis);
    oport = sprintf('%s', maxis);
  elseif type == 0
    iport = sprintf('%s', maxis);
    oport = sprintf('%s_sim', maxis);
  end

  gwname = sprintf('%s_%s', base_gw_name, maxis);
  iport_pos = [xpos+ 20, ypos,   xpos+ 20+30, ypos+14];
  oport_pos = [xpos+210, ypos,   xpos+210+30, ypos+14];
  gw_pos    = [xpos+100, ypos-3, xpos+100+70, ypos+17];

  reuse_block(gcb, iport, 'built-in/inport', ...
      'Port', num2str(port_num), ...
      'Position', iport_pos);

  if type == 1
    xil_gate = 'xbsIndex_r4/Gateway In';
    reuse_block(gcb, gwname, xil_gate, ...
      'arith_type', arith_type, ...
      'n_bits', num2str(n_bits), ...
      'bin_pt', num2str(bin_pt), ...
      'Position', gw_pos);
  elseif type == 0
    xil_gate = 'xbsIndex_r4/Gateway Out';
    reuse_block(gcb, gwname, xil_gate, ...
      'Position', gw_pos);
  end


  reuse_block(gcb, oport, 'built-in/outport', ...
    'Port', num2str(port_num), ...
    'Position', oport_pos);

  add_line(gcb, [iport,  '/1'], [gwname, '/1']);
  line_handle = add_line(gcb, [gwname, '/1'], [oport, '/1']);
  set_param(line_handle, 'Name', oport);

  ypos = ypos + 80;
  port_num = port_num+1;
end % function add_gw
