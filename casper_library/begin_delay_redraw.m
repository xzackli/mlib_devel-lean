function guard = begin_delay_redraw(block, release)
% Child parameter evaluation can re-enter the same structural mask.
persistent active
guard = [];
if nargin == 2 && release
    active(active == block) = [];
elseif ~ismember(block, active)
    guard = onCleanup(@() begin_delay_redraw(block, true));
    active(end+1) = block;
end
end
