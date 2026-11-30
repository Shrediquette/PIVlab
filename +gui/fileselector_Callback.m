function fileselector_Callback(~, ~, ~)
filepath=gui.retr('filepath');
if size(filepath,1) > 1 || gui.retr('video_selection_done') == 1
	try
		gui.sliderdisp(gui.retr('pivlab_axis'))
	catch
	end
	gui.select_in_image_list %slow for long lists: only while the list is shown
end