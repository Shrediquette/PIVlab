function frames = turbulence_frames
%TURBULENCE_FRAMES Numbers of the frames that were made by "Turbulence statistics" (row vector).
%   They have the covariances of the velocity fluctuations in resultslist row 18.
frames=[];
resultslist=gui.retr('resultslist');
if size(resultslist,1)>=18
	frames=find(~cellfun('isempty',resultslist(18,:)));
end
end
