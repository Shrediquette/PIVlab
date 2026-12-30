function update_gpu_status(handles)
% Text in the PIV settings panel: will the selected algorithm use the graphics card on this computer?
if nargin < 1
    handles = gui.gethand;
end
algorithms = piv.algorithm_names;
[~, text] = piv.gpu_status(char(algorithms(get(handles.algorithm_selection, 'Value'))), gui.retr('expected_image_size'));
set(handles.gpu_status, 'String', text);
end
