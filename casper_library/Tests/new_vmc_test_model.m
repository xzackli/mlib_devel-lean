function [mdl, cleanup] = new_vmc_test_model()
% Keep saved VMC fixtures outside the worktree and close them before removal.
tmp_dir = tempname;
[~, mdl] = fileparts(tmp_dir);
mkdir(tmp_dir);
cleanup = onCleanup(@() close_fixture(mdl, tmp_dir));
new_system(mdl);
load_system('vmcUtilities');
hub = [mdl '/Hub'];
add_block('vmcUtilities/Vitis Model Composer Hub', hub);
save_system(mdl, fullfile(tmp_dir, [mdl '.slx']));
vmchub_set_param(hub, mdl, 'SelectHardware', 'xczu48dr-ffvg1517-2-e');
end

function close_fixture(mdl, tmp_dir)
if bdIsLoaded(mdl)
    close_system(mdl, 0);
end
rmdir(tmp_dir, 's');
end
