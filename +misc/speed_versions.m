function versions = speed_versions(algorithm)
%SPEED_VERSIONS The versions of an algorithm that run on this computer, for misc.speed_test.
%   versions   struct array: name, rust, card. The last one is the version that PIVlab uses automatically.
card = gui.get_preference('always_processor', 0) == 0 && ismember(algorithm, piv.fast_algorithms);
versions = struct('name', 'MATLAB', 'rust', 0, 'card', 0);
if card && piv.gpu_available
    versions(end + 1) = struct('name', 'MATLAB, graphics card', 'rust', 0, 'card', 1);
end
if piv_rust.available && ismember(algorithm, piv.fast_algorithms)
    versions(end + 1) = struct('name', 'Compiled Rust', 'rust', 1, 'card', 0);
    if card && piv_rust.gpu_available
        versions(end + 1) = struct('name', 'Compiled Rust, graphics card', 'rust', 1, 'card', 1);
    end
end
end
