function use_gpu_Callback(hObject, ~, ~)
% "Use graphics card": can only be ticked when there is a graphics card that MATLAB can use
if get(hObject,'Value')==1 && ~piv.gpu_available
	set(hObject,'Value',0)
	gui.custom_msgbox('warn',getappdata(0,'hgui'),'No graphics card available','MATLAB cannot use a graphics card on this computer. An NVIDIA graphics card and the Parallel Computing Toolbox are needed. The processor is used instead.','modal');
end
