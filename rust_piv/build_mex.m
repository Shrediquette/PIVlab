% Build piv_rust_mex.mexw64 from the Rust code. Needs Rust (https://rustup.rs) and the Microsoft C++ build tools.
here = fileparts(mfilename('fullpath'));
setenv('MATLAB_LIB', fullfile(matlabroot, 'extern', 'lib', 'win64', 'microsoft'));
cargo = fullfile(getenv('USERPROFILE'), '.cargo', 'bin', 'cargo.exe');
build_folder = fullfile(tempdir, 'pivlab_rust_build'); % large, must not get into the PIVlab package
old = cd(here); % the settings in .cargo are only found from this folder
status = system(['"' cargo '" build --release --lib --features mex --target-dir "' build_folder '"']);
cd(old);
if status ~= 0
    error('The Rust compiler reported an error.')
end
copyfile(fullfile(build_folder, 'release', 'rust_piv.dll'), fullfile(here, ['piv_rust_mex.' mexext]));
