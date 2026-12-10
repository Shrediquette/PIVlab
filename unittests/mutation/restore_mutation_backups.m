function restored = restore_mutation_backups()
%RESTORE_MUTATION_BACKUPS Undo any source file left mutated by a crashed run.
%   restored = restore_mutation_backups() searches the PIVlab source tree for
%   <file>.mutbak files (made by run_mutation_test), copies each back over its
%   source file and deletes the backup. Returns the list of restored files.
%   Run this if a mutation run was interrupted (e.g. a MATLAB crash) and you
%   want to be sure no source file is still holding a mutant.

here = fileparts(fileparts(mfilename('fullpath')));   % PIVlab_source
root = fileparts(here);
baks = dir(fullfile(root, '**', '*.mutbak'));
restored = {};
for i = 1:numel(baks)
    bak = fullfile(baks(i).folder, baks(i).name);
    src = bak(1:end - numel('.mutbak'));
    copyfile(bak, src);
    delete(bak);
    restored{end + 1} = src; %#ok<AGROW>
    fprintf('restored %s\n', src);
end
if isempty(restored)
    fprintf('No .mutbak files found - nothing to restore.\n');
end
end
