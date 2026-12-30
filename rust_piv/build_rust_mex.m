% Build piv_rust.rust_mex (used by piv_rust.piv_FFTmulti and piv_rust.piv_FFTlsm) from the Rust code, for all processors with AVX2.
% Needs Rust (https://rustup.rs) and, on Windows, the Microsoft C++ build tools.
here = fileparts(mfilename('fullpath'));
clear mex %#ok<CLMEX>
setenv('MATLAB_LIB', fullfile(matlabroot, 'extern', 'lib', 'win64', 'microsoft'));
cargo = fullfile(getenv('USERPROFILE'), '.cargo', 'bin', 'cargo.exe');
build_folder = fullfile(tempdir, 'pivlab_rust_build'); % large, must not get into the PIVlab package
% compiler settings: AVX2 processors, and no user folder names inside the MEX file
setenv('CARGO_ENCODED_RUSTFLAGS', ['-C' char(31) 'target-cpu=x86-64-v3' char(31) '--remap-path-prefix=' getenv('USERPROFILE') '=.']);
old = cd(here);
status = system(['"' cargo '" build --release --lib --features mex --target-dir "' build_folder '"']);
cd(old);
setenv('CARGO_ENCODED_RUSTFLAGS', '');
if status ~= 0
    error('The Rust compiler reported an error.')
end
copyfile(fullfile(build_folder, 'release', 'rust_piv.dll'), fullfile(fileparts(here), '+piv_rust', ['rust_mex.' mexext]));
disp('piv_rust.rust_mex is ready.')
