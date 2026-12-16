function invalidate_state(blk)
% Force the next draw while keeping long mask values in UserData.parameters.
  ud = get_param(blk, 'UserData');
  if isstruct(ud) && isscalar(ud) && isfield(ud, 'state') && ...
      isfield(ud, 'parameters') && ~isempty(ud.state)
    ud.state = [];
    set_param(blk, 'UserData', ud);
  end
end
