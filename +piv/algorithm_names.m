function names = algorithm_names
%ALGORITHM_NAMES Short names of the PIV algorithms, in the order of the list in the PIVlab window.
%   The list itself (algorithm_selection) is in gui.generateUI. New algorithms must be added at the end of both,
%   because saved settings contain the number of the list entry.
names = ["fft","ensemble","dcc","ofv","lsm","lsm_rust","fft_rust"];
end
