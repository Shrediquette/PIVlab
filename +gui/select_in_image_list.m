function select_in_image_list()
%SELECT_IN_IMAGE_LIST Selects the image shown (frame slider, A/B toggle) in the image list of the "Load images"
%panel (multip01, handles.filenamebox).
%   gui.select_in_image_list
%   Moving the selection deep into a long list takes seconds in MATLAB's web graphics (12000 images: up to
%   10 s per change), also when the panel is hidden. So nothing is done while the panel is hidden: gui.switchui
%   calls this when the panel is shown.
handles = gui.gethand;
if ~strcmp(get(handles.multip01, 'Visible'), 'on')
    return
end
if gui.retr('video_selection_done') == 1
    selected = 1;
else
    toggler = gui.retr('toggler');
    if isempty(toggler)
        toggler = 0;
    end
    selected = 2*floor(get(handles.fileselector, 'Value')) - (1 - toggler);
end
if isequal(get(handles.filenamebox, 'Value'), selected) || selected < 1
    return
end
if numel(gui.retr('filename')) >= selected % the list shows gui.retr('filename')
    set(handles.filenamebox, 'Value', selected);
end
end
