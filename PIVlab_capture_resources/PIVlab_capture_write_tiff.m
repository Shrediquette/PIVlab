function PIVlab_capture_write_tiff(img, filename)
%PIVlab_capture_write_tiff  Save a greyscale camera frame as an uncompressed TIFF, fast.
%
%   PIVlab_capture_write_tiff(img, filename)
%
%   img       2-D uint8 or uint16 image
%   filename  full path of the .tif file
%
%   The same file content as imwrite(img, filename, 'compression', 'none') for imread, but about 3 times
%   faster (1920 x 1080 x 8 bit on an NVMe disk: about 1.3 ms instead of 4.5 ms): the header is built in
%   memory and written together with the image data, one strip, little endian. Saving the recordings of
%   high-speed cameras is limited by the time per file (thousands of files per recording).
persistent header_key header_bytes % the header is the same for all images of a recording: built once
[rows, cols] = size(img);
if isa(img, 'uint16')
    bits = 16;
else
    bits = 8;
    img = uint8(img);
end
if isequal(header_key, [rows cols bits])
    header = header_bytes;
else
    header = build_header(rows, cols, bits);
    header_key = [rows cols bits];
    header_bytes = header;
end
fid = fopen(filename, 'w', 'ieee-le');
if fid < 0
    error('PIVlab_capture_write_tiff: cannot write %s', filename);
end
fwrite(fid, header, 'uint8');
if bits == 16
    fwrite(fid, img.', 'uint16'); % TIFF stores row by row
else
    fwrite(fid, img.', 'uint8');
end
fclose(fid);
end

function header = build_header(rows, cols, bits)
%TIFF header + one image file directory (10 tags), the image data follow directly
n_tags = 10;
ifd_offset = 8;
data_offset = ifd_offset + 2 + n_tags*12 + 4;
data_bytes = rows*cols*bits/8;
% tag, type (3 = 16 bit, 4 = 32 bit), value
tags = [256 4 cols; ...        % ImageWidth
        257 4 rows; ...        % ImageLength
        258 3 bits; ...        % BitsPerSample
        259 3 1; ...           % Compression: none
        262 3 1; ...           % PhotometricInterpretation: black is zero
        273 4 data_offset; ... % StripOffsets
        277 3 1; ...           % SamplesPerPixel
        278 4 rows; ...        % RowsPerStrip
        279 4 data_bytes; ...  % StripByteCounts
        284 3 1];              % PlanarConfiguration: contiguous
header = zeros(1, data_offset, 'uint8');
header(1:8) = [uint8('II') typecast(uint16(42), 'uint8') typecast(uint32(ifd_offset), 'uint8')];
header(9:10) = typecast(uint16(n_tags), 'uint8');
for i = 1:n_tags
    entry = zeros(1, 12, 'uint8');
    entry(1:2) = typecast(uint16(tags(i,1)), 'uint8');
    entry(3:4) = typecast(uint16(tags(i,2)), 'uint8');
    entry(5:8) = typecast(uint32(1), 'uint8'); % count
    if tags(i,2) == 3
        entry(9:10) = typecast(uint16(tags(i,3)), 'uint8');
    else
        entry(9:12) = typecast(uint32(tags(i,3)), 'uint8');
    end
    header(11 + (i-1)*12 : 10 + i*12) = entry;
end
% the 4 bytes after the tags stay 0: no next image in this file
end
