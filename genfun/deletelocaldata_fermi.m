function deletelocaldata_fermi(varargin)
% deletelocaldata for Fermi, whose data goes to server\2p in no fixed folder
% structure. All of serverpath is searched, and local *nidaq.mat and
% *running.mat files are matched to server files by name.
%   Identical copy anywhere in serverpath: deleted.
%   Also deleted, without checking the server: test mouse files, and nidaq
%   files of szthresh bytes or less.
%   No file of that name (missing), or none identical (differs): copied to
%   orphanpath\rig\missing\mouse or orphanpath\rig\differs\mouse, and the
%   local copy is kept.
% Log files (*-log.bin) still on the disk were never converted to .mat. They
% are moved to orphanpath\rig\unconverted\mouse, test mice included. Do not
% run this while a recording is going.
% Nothing is deleted until you confirm.
%
% deletelocaldata_fermi(fp, serverpath, orphanpath, rig, genpath, szthresh, testmice)
% All inputs are optional. Without fp (or with ''), you are asked for the folder.

p = inputParser;
addOptional(p, 'fp', '', @ischar); % Local data folder
addOptional(p, 'serverpath', '\\zhanglab.cns.nyu.edu\server\2p', @ischar);
addOptional(p, 'orphanpath', '\\zhanglab.cns.nyu.edu\server\photometry\_orphan_2026', @ischar);
addOptional(p, 'rig', 'Fermi', @ischar);
addOptional(p, 'genpath', 'C:\Users\zhanglab\Documents\MATLAB', @ischar); % Where the folder dialog opens
addOptional(p, 'szthresh', 1e7, @(x) isnumeric(x) && isscalar(x)); % nidaq files this size or smaller are junk recordings
addOptional(p, 'testmice', {'SZ00', 'SZ000', 'SZ0'}, @iscellstr);
parse(p, varargin{:});

fp = p.Results.fp;
serverpath = p.Results.serverpath;
orphanpath = p.Results.orphanpath;
rig = p.Results.rig;
szthresh = p.Results.szthresh;
testmice = p.Results.testmice;

if isempty(fp)
    fp = uigetdir(p.Results.genpath);
end
if isequal(fp, 0)
    return;
end
if ~exist(serverpath, 'dir')
    error('Server path %s not found. Is the server reachable?', serverpath);
end

flist = [dir(fullfile(fp, '*nidaq.mat')); dir(fullfile(fp, '*running.mat'));...
    dir(fullfile(fp, '*-log.bin'))];
if isempty(flist)
    disp('No data files in this folder.');
    return;
end

%% List the server
fprintf('Searching %s for nidaq and running files. This can take a while...\n', serverpath);
tic;
% One top folder at a time, so you can see how far it has got
top = dir(serverpath);
top = top([top.isdir] & ~ismember({top.name}, {'.', '..'}));
parts = cell(length(top) + 1, 1);
parts{1} = datafiles(dir(fullfile(serverpath, '*.mat'))); % Files not in any folder
for i = 1 : length(top)
    fprintf('  %i/%i %s ... ', i, length(top), top(i).name);
    tfolder = tic;
    parts{i+1} = datafiles(dir(fullfile(serverpath, top(i).name, '**', '*.mat')));
    fprintf('%i files, %.0f s\n', length(parts{i+1}), toc(tfolder));
end
slist = vertcat(parts{:});
fprintf('Found %i files in %.0f s.\n', length(slist), toc);
if isempty(slist)
    error('No nidaq or running files found in %s. Check the path.', serverpath);
end
snames = {slist.name};

%% Scan
status = cell(length(flist), 1);
found = cell(length(flist), 1); % Server files with the same name
hwait = waitbar(0);
for i = 1 : length(flist)
    waitbar(i/length(flist), hwait, sprintf('Comparing %i/%i', i, length(flist)));

    % Mouse-Date-Run-type.mat or Mouse-Date-Run-type-log.bin
    name = flist(i).name;
    tok = regexp(name, '^([^-]+)-([^-]+)-.*(nidaq|running)(\.mat|-log\.bin)$', 'tokens', 'once', 'ignorecase');
    if isempty(tok)
        status{i} = 'badname';
        continue;
    end
    [mouse, ~, type, ext] = tok{:};

    % Logs are deleted after a good save, so these were never converted
    if strcmpi(ext, '-log.bin')
        status{i} = 'unconverted';
        continue;
    end

    if any(strcmpi(mouse, testmice))
        status{i} = 'test';
        continue;
    end

    % Running files are always small, so the size rule is for nidaq only
    if strcmpi(type, 'nidaq') && flist(i).bytes <= szthresh
        status{i} = 'small';
        continue;
    end

    localfile = fullfile(flist(i).folder, name);
    ind = find(strcmpi(snames, name));
    found{i} = arrayfun(@(k) fullfile(slist(k).folder, slist(k).name), ind, 'UniformOutput', false);
    if isempty(ind)
        status{i} = 'missing';
    elseif any(cellfun(@(f) samecontent(localfile, f), found{i}))
        status{i} = 'verified';
    else
        status{i} = 'differs';
    end
end
close(hwait)

%% Report
groups = {'missing',  'KEEP (orphan): no server copy';...
          'differs',  'KEEP (orphan): server copy is different';...
          'unconverted', 'MOVE (orphan): log file never converted';...
          'badname',  'KEEP: unrecognized file name';...
          'verified', 'DELETE: identical copy on server';...
          'test',     'DELETE: test mouse (server not checked)';...
          'small',    'DELETE: nidaq 10 MB or smaller (server not checked)'};
for ig = 1 : size(groups, 1)
    ind = find(strcmp(status, groups{ig, 1}));
    if isempty(ind)
        continue;
    end
    fprintf('\n%s (%i files)\n', groups{ig, 2}, length(ind));
    for i = ind'
        fprintf('  %8.1f MB  %s\n', flist(i).bytes / 1e6, flist(i).name);
        if strcmp(status{i}, 'differs')
            fprintf('               server: %s\n', found{i}{:});
        end
    end
end

%% Upload orphans
orphans = find(ismember(status, {'missing', 'differs', 'unconverted'}));
nnew = 0;
nthere = 0;
failed = {};
hwait = waitbar(0);
for j = 1 : length(orphans)
    name = flist(orphans(j)).name;
    waitbar(j/length(orphans), hwait, sprintf('Uploading orphan %i/%i', j, length(orphans)));

    localfile = fullfile(flist(orphans(j)).folder, name);
    % rig\missing\mouse, rig\differs\mouse or rig\unconverted\mouse
    destdir = fullfile(orphanpath, rig, status{orphans(j)}, strtok(name, '-'));
    dest = fullfile(destdir, name);

    if exist(dest, 'file')
        % Never overwrite what is already in the orphan folder
        if samecontent(localfile, dest)
            nthere = nthere + 1;
        else
            failed{end+1} = sprintf('%s: a different file is already there', name); %#ok<AGROW>
            continue;
        end
    else
        [~, ~] = mkdir(destdir);
        [ok, msg] = copyfile(localfile, dest);
        if ok && samecontent(localfile, dest)
            nnew = nnew + 1;
        else
            failed{end+1} = sprintf('%s: %s', name, msg); %#ok<AGROW>
            continue;
        end
    end

    % The orphan folder now has the log, so the local file can go
    if strcmp(status{orphans(j)}, 'unconverted')
        status{orphans(j)} = 'logmoved';
    end
end
close(hwait)

if ~isempty(orphans)
    fprintf('\nOrphans in %s: %i uploaded, %i already there, %i failed\n',...
        fullfile(orphanpath, rig), nnew, nthere, length(failed));
    if ~isempty(failed)
        fprintf('  FAILED %s\n', failed{:});
    end
end

%% Delete
deletelist = flist(ismember(status, {'verified', 'logmoved', 'test', 'small'}));
if isempty(deletelist)
    disp('Nothing to delete.');
    return;
end

nunchecked = sum(ismember(status, {'test', 'small'}));
fprintf('\n%i files (%.1f MB) to delete, %i of them not checked against the server.\n',...
    length(deletelist), sum([deletelist.bytes]) / 1e6, nunchecked);
answer = input('Delete them? (1 = Yes, 0 = No): ');
if ~isequal(answer, 1)
    disp('Cancelled. Nothing was deleted.');
    return;
end

for i = 1 : length(deletelist)
    delete(fullfile(deletelist(i).folder, deletelist(i).name))
end
fprintf('Deleted %i files.\n', length(deletelist));
end

% Keep only the *nidaq.mat and *running.mat files of a dir listing
function list = datafiles(list)
keep = ~cellfun(@isempty, regexpi({list.name}, '(nidaq|running)\.mat$', 'once'));
list = list(keep(:) & ~reshape([list.isdir], [], 1));
end

% Same size, same first 1 MB and same last 1 MB
function same = samecontent(file1, file2)
d1 = dir(file1);
d2 = dir(file2);
same = d1.bytes == d2.bytes;
if ~same
    return;
end

nbytes = 2^20; % 1 MB
f1 = fopen(file1, 'r');
f2 = fopen(file2, 'r');
same = f1 > 0 && f2 > 0;
if same
    same = isequal(fread(f1, nbytes, '*uint8'), fread(f2, nbytes, '*uint8'));
end
if same && d1.bytes > nbytes
    fseek(f1, -nbytes, 'eof');
    fseek(f2, -nbytes, 'eof');
    same = isequal(fread(f1, nbytes, '*uint8'), fread(f2, nbytes, '*uint8'));
end
if f1 > 0
    fclose(f1);
end
if f2 > 0
    fclose(f2);
end
end
