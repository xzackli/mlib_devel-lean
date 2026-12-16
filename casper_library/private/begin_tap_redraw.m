function [guard, entered] = begin_tap_redraw(blk)
persistent active
handle = get_param(blk, 'Handle');
if any(active == handle)
    guard = [];
    entered = false;
    return;
end
guard = onCleanup(@() release_tap_redraw(handle));
active(end+1) = handle;
entered = true;

    function release_tap_redraw(target)
        active(active == target) = [];
    end
end
