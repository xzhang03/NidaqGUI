function nidaqpreview(data, timestamps, npts)
% Preview loaded nidaq data, in the style of picodaq_testpanel
% Left: 4 analog channels (Ch1-4, AI0-3). Right: 8 digital channels (Ch5-12, DI0-7)
% data: channels x samples. timestamps: 1 x samples in s. Both are saved in the nidaq .mat
% timestamps (optional): if missing or empty, the x axis is the sample index
% npts (optional): only plot the first npts samples, e.g. nidaqpreview(data, timestamps, 1e4)
% With no inputs (e.g. F5), data and timestamps are taken from the base workspace
nai = 4;
ndi = 8;

if nargin < 2
    timestamps = [];
end
if nargin < 1
    if ~evalin('base', 'exist(''data'', ''var'')')
        error('nidaqpreview:nodata', 'No data in the base workspace. Load a nidaq .mat first.');
    end
    data = evalin('base', 'data');
    if evalin('base', 'exist(''timestamps'', ''var'')')
        timestamps = evalin('base', 'timestamps');
    end
end

if isempty(timestamps)
    timestamps = 1 : size(data, 2);
    xlab = 'Sample';
else
    timestamps = timestamps(:)';
    xlab = 'Time (s)';
end
if nargin < 3 || isempty(npts)
    npts = size(data, 2);
end
npts = min(npts, size(data, 2));
timestamps = timestamps(1 : npts);

% Only plot what exists
nch = min(size(data, 1), nai + ndi);

% Plot
maxpts = 40000; % Points per trace
figure('Position', [50 50 900 600])
ax = zeros(1, nch);
for i = 1 : nch
    y = data(i, 1 : npts);
    [tt, yy] = decimateminmax(timestamps, y, maxpts);
    if i <= nai
        % Analog on the left
        ax(i) = subplot(nai, 2, (i-1) * 2 + 1);
        plot(tt, yy);
        title(sprintf('Ch%i: AI%i, std = %0.3f', i, i-1, std(y)));
        ylabel('V')
        if i == nai
            xlabel(xlab)
        end
    else
        % Digital on the right
        j = i - nai;
        ax(i) = subplot(ndi, 2, j * 2);
        plot(tt, yy);
        title(sprintf('Ch%i: DI%i, std = %0.3f', i, j-1, std(y)));
        if j == ndi
            xlabel(xlab)
        else
            % Only show the x axis on the bottom row
            set(ax(i), 'XTickLabel', []);
        end
    end
    xlim([timestamps(1) timestamps(end)]);
end
linkaxes(ax, 'x');
end

% Min and max of each block of samples, so short pulses survive the downsampling
function [tt, yy] = decimateminmax(t, y, maxpts)
nb = floor(maxpts / 2);
bs = floor(numel(y) / nb);
if bs < 2
    tt = t;
    yy = y;
    return;
end
m = nb * bs;
yb = reshape(y(1:m), bs, nb);
tb = reshape(t(1:m), bs, nb);
tt = reshape([tb(1, :); tb(end, :)], 1, []);
yy = reshape([min(yb, [], 1); max(yb, [], 1)], 1, []);
end
