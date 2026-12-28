function tests = test_core_overlay_text
%TEST_CORE_OVERLAY_TEXT Texts on top of the images: plot.overlay_text, plot.overlay_layout, plot.overlay_style.
tests = functiontests(localfunctions);
end

function setupOnce(testCase)
testCase.applyFixture(matlab.unittest.fixtures.PathFixture(fileparts(fileparts(mfilename('fullpath')))));
end

function setup(testCase)
fig = figure('Visible', 'off', 'Units', 'pixels', 'Position', [50 50 1000 700]);
testCase.addTeardown(@close, fig);
ax = axes(fig, 'Units', 'pixels', 'Position', [20 20 900 600]);
image(ax, zeros(600, 900), 'CDataMapping', 'scaled');
axis(ax, 'image');
testCase.TestData.ax = ax;
end

function test_stack_with_common_box(testCase)
% the texts of one place are below each other, in one common box; a coloured box is kept
ax = testCase.TestData.ax;
label = plot.overlay_text(ax, 'label', ' CAMERA 1 ', 'top left', 'normal', [], 'camera 1');
first = plot.overlay_text(ax, 'first', 'Live image', 'top left', 'normal');
second = plot.overlay_text(ax, 'second', {'a', 'long second text'}, 'top left', 'small', [], 'note');
verifyLessThanOrEqual(testCase, first.Extent(2) + first.Extent(4), label.Extent(2));
verifyLessThanOrEqual(testCase, second.Extent(2) + second.Extent(4), first.Extent(2));
verifyEqual(testCase, label.BackgroundColor, stereo.camera_colors(1), 'AbsTol', 1e-6);
verifyEqual(testCase, first.BackgroundColor, 'none');
verifyEqual(testCase, second.Color, [1 1 0]);
box = findobj(ax, 'Tag', 'overlay_box');
verifyNumElements(testCase, box, 1);
second.Units = 'data';
verifyGreaterThanOrEqual(testCase, max(box.XData), second.Extent(1) + second.Extent(3));
second.Units = 'normalized';
delete(second)
plot.overlay_layout(ax)
verifyEmpty(testCase, findobj(ax, 'Tag', 'overlay_box'), 'one text: its own box');
verifyNotEqual(testCase, first.BackgroundColor, 'none');
end

function test_two_cameras(testCase)
% each camera has its own stack; the texts of a camera that is not in the view are hidden
ax = testCase.TestData.ax;
left = plot.overlay_text(ax, 't1', 'camera 1', 'top left', 'normal', plot.overlay_image_area(0, [600 440]));
right = plot.overlay_text(ax, 't2', 'camera 2', 'top left', 'normal', plot.overlay_image_area(460, [600 440]));
verifyEqual(testCase, right.Position(2), left.Position(2), 'AbsTol', 1e-6);
verifyGreaterThan(testCase, right.Position(1), 0.5);
ax.XLim = [460.5 900.5];
plot.overlay_layout(ax)
verifyEqual(testCase, char(left.Visible), 'off');
verifyEqual(testCase, char(right.Visible), 'on');
end

function test_long_text_fits(testCase)
% a text that is wider than the image gets smaller; the right corner gets the width that is left
ax = testCase.TestData.ax;
long = plot.overlay_text(ax, 'long', repmat('long text ', 1, 30), 'bottom left', 'normal');
verifyLessThanOrEqual(testCase, long.Extent(1) + long.Extent(3), 1);
left = plot.overlay_text(ax, 'left', repmat('text ', 1, 6), 'top left', 'large');
right = plot.overlay_text(ax, 'right', 'Sharpness: 12345', 'top right', 'sharpness');
verifyLessThanOrEqual(testCase, left.Extent(1) + left.Extent(3), right.Extent(1));
end
