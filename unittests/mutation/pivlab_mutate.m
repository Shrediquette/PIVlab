function mut = pivlab_mutate(srctext)
%PIVLAB_MUTATE Generate single-point mutations of MATLAB source text.
%   mut = pivlab_mutate(srctext) returns a struct array. Each element is ONE
%   mutation: a single operator or constant in one line is changed. Fields:
%     line    line number (1-based)
%     col     column of the change in that line
%     op      name of the mutation operator
%     oldtok  the original token
%     newtok  the replacement token
%     newline the full mutated line (ready to splice back in)
%
%   Lines that contain a ' or " are skipped entirely so that char arrays,
%   strings and transposes are never mutated. On every other line, anything
%   after the first % (a comment) is left untouched. This is deliberately
%   conservative: it generates fewer mutants but never mutates comments or
%   string literals. Mutation operators: relational and logical operators,
%   true/false, and integer constants (+1 / -1, the classic boundary test).
%
%   See run_mutation_test for how the mutants are run against a test file.

lines = regexp(srctext, '\r\n|\n|\r', 'split');
mut = struct('line', {}, 'col', {}, 'op', {}, 'oldtok', {}, 'newtok', {}, 'newline', {});
rules = local_rules();

for li = 1:numel(lines)
    ln = lines{li};
    if contains(ln, '''') || contains(ln, '"')
        continue   % keep away from string literals and transposes
    end
    commentpos = strfind(ln, '%');
    if isempty(commentpos)
        code = ln;
        tail = '';
    else
        code = ln(1:commentpos(1) - 1);
        tail = ln(commentpos(1):end);
    end
    for ri = 1:numel(rules)
        rule = rules(ri);
        [starts, ends] = regexp(code, rule.pat, 'start', 'end');
        for mi = 1:numel(starts)
            matched = code(starts(mi):ends(mi));
            newtok = local_replace(matched, rule);
            if strcmp(newtok, matched)
                continue
            end
            newcode = [code(1:starts(mi) - 1) newtok code(ends(mi) + 1:end)];
            entry.line = li;
            entry.col = starts(mi);
            entry.op = rule.name;
            entry.oldtok = matched;
            entry.newtok = newtok;
            entry.newline = [newcode tail];
            mut(end + 1) = entry; %#ok<AGROW>
        end
    end
end
end

function rules = local_rules()
% Each rule: pat (regexp on the code part), kind, repl (for 'map'), name.
rules = struct('pat', {}, 'kind', {}, 'repl', {}, 'name', {});
rules(end + 1) = local_rule('<=', 'map', '<', 'rel <= to <');
rules(end + 1) = local_rule('>=', 'map', '>', 'rel >= to >');
rules(end + 1) = local_rule('==', 'map', '~=', 'rel == to ~=');
rules(end + 1) = local_rule('~=', 'map', '==', 'rel ~= to ==');
rules(end + 1) = local_rule('<(?!=)', 'map', '<=', 'rel < to <=');
rules(end + 1) = local_rule('>(?!=)', 'map', '>=', 'rel > to >=');
rules(end + 1) = local_rule('&&', 'map', '||', 'log && to ||');
rules(end + 1) = local_rule('\|\|', 'map', '&&', 'log || to &&');
rules(end + 1) = local_rule('\<true\>', 'map', 'false', 'bool true to false');
rules(end + 1) = local_rule('\<false\>', 'map', 'true', 'bool false to true');
rules(end + 1) = local_rule('(?<![\w.])\d+(?![\w.])', 'intinc', '', 'int +1');
rules(end + 1) = local_rule('(?<![\w.])\d+(?![\w.])', 'intdec', '', 'int -1');
end

function r = local_rule(pat, kind, repl, name)
r.pat = pat;
r.kind = kind;
r.repl = repl;
r.name = name;
end

function out = local_replace(tok, rule)
switch rule.kind
    case 'map'
        out = rule.repl;
    case 'intinc'
        out = num2str(str2double(tok) + 1);
    case 'intdec'
        out = num2str(str2double(tok) - 1);
    otherwise
        out = tok;
end
end
