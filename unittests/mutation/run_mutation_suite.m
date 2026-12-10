function results = run_mutation_suite(logfile)
%RUN_MUTATION_SUITE Mutation-test the core PIVlab algorithms and write a report.
%   results = run_mutation_suite()
%   results = run_mutation_suite(logfile)   also writes a markdown report there
%
%   Following the "core business logic, not everywhere" rule, this covers the
%   small, pure, heavily used functions where a mutation is meaningful and the
%   test is fast and GUI-free:
%
%     calibrate.uncalibrated_factors       sign of the axis directions
%     plot.rescale_map_core                derived-map rescaling and border
%     validate.filtervectors_all_parallel  outlier filters + second-peak substitution
%     piv.piv_FFTmulti                      the FFT cross-correlation itself
%
%   Each is run against the command-line (non-GUI) test file(s) that exercise
%   it. Surviving mutants are collected into a report: they are the places
%   where a real code change is NOT caught by the current tests.
%
%   Run detached (the whole suite takes a while):
%     matlab -batch "cd('.../PIVlab_source'); addpath('unittests'); addpath('unittests/mutation'); run_mutation_suite('mutation_report.md')"

% target, covering test file(s), max mutants (inf = all; a cap samples at random over the function).
% A target must be run against EVERY test file that exercises it, or the score is only a lower bound:
% e.g. validate.filtervectors_all_parallel needs the filter tests too, not just the second-peak ones.
% Note: test_truth_filter / piv_FFTmulti can start a parallel pool; on this i9 that has crashed a
% -batch MATLAB mid-run (the source is still safe - run_mutation_test restores it on the next start).
targets = {
    'calibrate.uncalibrated_factors',      {'test_core_coordinate_system.m'},                                 inf
    'plot.rescale_map_core',               {'test_core_rescale_map.m'},                                       inf
    'validate.filtervectors_all_parallel', {'test_core_second_peak.m','test_truth_filter.m','test_api_results.m'}, inf
    'piv.piv_FFTmulti',                    {'test_core_piv_fftmulti.m'},                                      150
    };

results = struct('target', {}, 'total', {}, 'killed', {}, 'survived', {}, 'score', {}, ...
    'mutations', {}, 'status', {});
for t = 1:size(targets, 1)
    r = run_mutation_test(targets{t, 1}, targets{t, 2}, targets{t, 3});
    results(end + 1) = rmfield(r, 'testfiles'); %#ok<AGROW>
end

% console summary
fprintf('\n================ MUTATION SUITE SUMMARY ================\n');
for t = 1:numel(results)
    fprintf('%-38s %3d/%-3d killed  score %.2f\n', results(t).target, ...
        results(t).killed, results(t).total, results(t).score);
end

if nargin >= 1 && ~isempty(logfile)
    local_write_report(logfile, results);
    fprintf('Report written to %s\n', logfile);
end
end

function local_write_report(logfile, results)
fid = fopen(logfile, 'w');
if fid < 0
    warning('run_mutation_suite:report', 'Cannot write %s', logfile);
    return
end
fprintf(fid, '# PIVlab core mutation-testing report\n\n');
fprintf(fid, 'Generated %s\n\n', datestr(now)); %#ok<TNOW1,DATST>
fprintf(fid, '| Target | Killed | Total | Score | Survived |\n');
fprintf(fid, '|---|---|---|---|---|\n');
for t = 1:numel(results)
    fprintf(fid, '| `%s` | %d | %d | %.2f | %d |\n', results(t).target, ...
        results(t).killed, results(t).total, results(t).score, results(t).survived);
end
fprintf(fid, '\n## Surviving mutants (tests do NOT catch these)\n\n');
any_survived = false;
for t = 1:numel(results)
    surv = find(results(t).status == "survived");
    if isempty(surv)
        continue
    end
    any_survived = true;
    fprintf(fid, '### `%s`\n\n', results(t).target);
    for s = 1:numel(surv)
        m = results(t).mutations(surv(s));
        fprintf(fid, '- line %d: `%s` -> `%s`  (%s)\n', m.line, m.oldtok, m.newtok, m.op);
    end
    fprintf(fid, '\n');
end
if ~any_survived
    fprintf(fid, 'None - every mutant was killed by the tests.\n');
end
fclose(fid);
end
