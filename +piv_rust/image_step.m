function result = image_step(step, varargin)
%IMAGE_STEP Fast version of a step of reading or pre-processing (Rust).
%   limits = piv_rust.image_step('limits', image)               same as stretchlim(image)
%   image  = piv_rust.image_step('clahe', image, limits, tile)  same as imadjust and adapthisteq in preproc.PIVlab_preproc
%   image  = piv_rust.image_step('rectify', image, x, y)        same as interp2 in stereo.rectify_map, result uint16
%   image  = piv_rust.image_step('tiff', filename, rows)        same as imread, rows: [first last] or []
%   The result is [] if it is not possible, then the calling function uses MATLAB: the Rust version does not run on this
%   computer, the image is not uint8 or uint16, or the TIFF file is e.g. compressed.
result = [];
if ~piv_rust.available
    return
end
try
    result = piv_rust.rust_mex(step, varargin{:}, maxNumCompThreads);
catch % MATLAB does it, and shows an error if there is something wrong with the image
end
end
