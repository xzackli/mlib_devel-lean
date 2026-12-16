function begin_bus_redraw(blk, varargin)
  % An interrupted redraw must not leave a success marker for the old wiring.
  user_data = get_param(blk, 'UserData');
  if isstruct(user_data) && isfield(user_data, 'state')
    user_data.state = [];
    set_param(blk, 'UserData', user_data);
  end
  munge_block(blk, varargin{:});
  delete_lines(blk);
end
