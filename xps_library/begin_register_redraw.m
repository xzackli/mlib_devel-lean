function guard = begin_register_redraw(handle, release)
% Mask evaluation during a graph edit can call the initializer again.
persistent active
guard = [];
if nargin == 2 && release
    active(active == handle) = [];
elseif ~ismember(handle, active)
    guard = onCleanup(@() begin_register_redraw(handle, true));
    active(end+1) = handle;
end
end
