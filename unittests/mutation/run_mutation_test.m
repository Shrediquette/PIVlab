function result = run_mutation_test(target, testfiles, maxmut)
%RUN_MUTATION_TEST Mutation-test one function against one or more test files.
%   result = run_mutation_test(target, testfiles)
%   result = run_mutation_test(target, testfiles, maxmut)
%
%   target     dotted function name, e.g. 'calibrate.uncalibrated_factors'
%   testfiles  one test file name or a cell array, e.g. 'test_core_rescale_map.m'
%   maxmut     optional cap on the number of mutants (default: all)
%
%   For every mutant, the source file of TARGET is changed on disk, the test
%   files are run, and the original is restored. A mutant is "killed" when the
%   tests then fail (good: the tests notice the change) and "survived" when the
%   tests still pass (bad: a real change the tests do not catch). The mutation
%   score is killed / total. Surviving mutants point at code paths that need a
%   stronger test.
%
%   Safety: the original source is copied to <file>.mutbak before the run and
%   restored after every mutant and at the end. If a previous run was killed by
%   a crash, a leftover .mutbak is restored first, so the source is never left
%   mutated. Use the command-line API tests only (no PIVlab window) as TESTFILES
%   so a run is fast and self-contained.
%
%   Example:
%     result = run_mutation_test('calibrate.uncalibrated_factors', 'test_core_coordinate_system.m')

if nargin < 3 || isempty(maxmut)
    maxmut = inf;
end
if ischar(testfiles) || isstring(testfiles)
    testfiles = cellstr(testfiles);
end

src = which(target);
if isempty(src)
    error('run_mutation_test:notfound', 'Cannot find source of "%s".', target);
end
bak = [src '.mutbak'];

% recover from a crashed earlier run before touching anything
if exist(bak, 'file')
    copyfile(bak, src);
    delete(bak);
end
copyfile(src, bak);

orig = fileread(src);
origlines = regexp(orig, '\r\n|\n|\r', 'split');
mut = pivlab_mutate(orig);

% When capping, sample mutants spread over the WHOLE function (a fixed seed keeps it repeatable).
% Taking the first maxmut mutants would only test the top of the file (argument parsing, defaults).
if numel(mut) > maxmut
    rng(1);
    pick = sort(randperm(numel(mut), maxmut));
    mut = mut(pick);
end

fprintf('=== Mutation test: %s (%d mutants) ===\n', target, numel(mut));
fprintf('Baseline (original source must be green)...\n');
base = local_run(testfiles);
if base.errored || base.failed > 0
    copyfile(bak, src);
    delete(bak);
    error('run_mutation_test:baseline', ...
        'Baseline tests are not green (failed=%d, errored=%d). Fix the tests first.', ...
        base.failed, base.errored);
end
fprintf('Baseline green: %d passed.\n', base.passed);

n = min(numel(mut), maxmut);
status = strings(1, n);
for i = 1:n
    lines = origlines;
    lines{mut(i).line} = mut(i).newline;
    local_writelines(src, lines);
    rehash;
    try
        r = local_run(testfiles);
        if r.errored || r.failed > 0
            status(i) = "killed";
        else
            status(i) = "survived";
        end
    catch
        status(i) = "killed";
    end
    copyfile(bak, src);   % restore immediately, before the next mutant
    fprintf('  [%d/%d] line %d  %-18s  "%s" -> "%s"  : %s\n', ...
        i, n, mut(i).line, mut(i).op, mut(i).oldtok, mut(i).newtok, status(i));
end
rehash;
delete(bak);

killed = sum(status == "killed");
result.target = target;
result.testfiles = testfiles;
result.total = n;
result.killed = killed;
result.survived = n - killed;
if n > 0
    result.score = killed / n;
else
    result.score = 1;
end
result.mutations = mut(1:n);
result.status = status;

fprintf('--- %s: %d/%d killed, %d survived, score %.2f ---\n', ...
    target, result.killed, result.total, result.survived, result.score);
for i = 1:n
    if status(i) == "survived"
        fprintf('   SURVIVED  line %d  %s  "%s" -> "%s"\n', ...
            mut(i).line, mut(i).op, mut(i).oldtok, mut(i).newtok);
    end
end
end

function s = local_run(testfiles)
s.failed = 0;
s.passed = 0;
s.errored = false;
try
    res = runtests(testfiles);
    s.failed = nnz([res.Failed]);
    s.passed = nnz([res.Passed]);
catch
    s.errored = true;
end
end

function local_writelines(path, lines)
fid = fopen(path, 'w');
if fid < 0
    error('run_mutation_test:write', 'Cannot write %s', path);
end
for i = 1:numel(lines)
    fprintf(fid, '%s\n', lines{i});
end
fclose(fid);
end
