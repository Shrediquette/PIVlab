function camera_times = chunk_timestamps(metadata)
%Camera timestamps (s) of frames from getdata(vid,n): [data,times,metadata], or [] if the camera did not send
%them. The camera writes the timestamp (ns) into every frame when its chunk mode is on (ChunkModeActive,
%ChunkSelector 'Timestamp'); MATLAB delivers it in metadata(k).ChunkData.Timestamp.
camera_times = [];
if isempty(metadata) || ~isfield(metadata,'ChunkData')
	return
end
n = numel(metadata);
camera_times = zeros(n,1);
for k = 1:n
	chunk = metadata(k).ChunkData;
	if ~isstruct(chunk) || ~isfield(chunk,'Timestamp') || isempty(chunk.Timestamp)
		camera_times = [];
		return
	end
	camera_times(k) = double(chunk.Timestamp)/1e9;
end
