function helper_setup_once(testCase)
%HELPER_SETUP_ONCE Common start of a test file (call it in setupOnce).
%   - PIVlab folder on the path, testCase.TestData.Root
%   - an empty temporary folder testCase.TestData.Dir (removed by helper_teardown_once)
%   - PIVlabTestMode: message boxes of PIVlab return their default answer
%   - the warning state of MATLAB is kept (PIVlab_GUI switches all warnings off;
%     helper_close_pivlab switches them back)
%   - the PIVlab preferences of the tests are only in the memory of this MATLAB (gui.get_preference): the user's
%     preferences are never touched. The tests start like a first start of PIVlab. Only the graphics card
%     is switched off: the same results on every computer
root = helper_root();
addpath(root);
testCase.TestData.Root = root;
testCase.TestData.Dir = tempname(tempdir);
mkdir(testCase.TestData.Dir);
setappdata(0, 'PIVlabTestMode', true);
setappdata(0, 'pivlab_test_warning_state', warning);
setappdata(0, 'PIVlab_test_preferences', struct('always_processor', 1));
end
