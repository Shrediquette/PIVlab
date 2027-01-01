function versions = speed_versions(algorithm)
%SPEED_VERSIONS The versions of an algorithm that run on this computer, for misc.speed_test.
%   The last one is the version that PIVlab uses automatically.
card = gui.get_preference('always_processor', 0) == 0 && ismember(algorithm, piv.fast_algorithms);
versions = {'MATLAB'};
if card && piv.gpu_available
    versions{end + 1} = 'MATLAB, graphics card';
end
if piv_rust.available && ismember(algorithm, piv.fast_algorithms)
    versions{end + 1} = 'Compiled Rust';
    if card && piv_rust.gpu_available
        versions{end + 1} = 'Compiled Rust, graphics card';
    end
end
end
