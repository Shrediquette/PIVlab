function release_all_cards
%RELEASE_ALL_CARDS Give back the graphics memory that PIVlab keeps for the next analysis, when PIVlab is closed.
%   Rust version and MATLAB version in this MATLAB, and the Rust version in the workers of an open parallel pool (they
%   normally give it back after the analysis, but not if it was stopped by an error).
%   MATLAB itself still needs about 0.2 GB until it is closed: gpuDevice([]) would give it back, but it would also delete
%   the variables that the user has on the graphics card.
try
    piv_rust.release_gpu
    piv.release_matlab_card;
catch
end
try
    if ~isempty(gcp('nocreate'))
        piv_rust.release_workers; % does not wait for the workers
    end
catch % no Parallel Computing Toolbox
end
end
