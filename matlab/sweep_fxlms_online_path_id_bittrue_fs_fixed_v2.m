function results = sweep_fxlms_online_path_id_bittrue_fs_fixed_v2(root_outdir, use_nfxx)
% Sweep 8/16/24/48 kHz using the fixed-v2 model.
if nargin < 1 || isempty(root_outdir)
    root_outdir = 'sweep_out_fixed_v2';
end
if nargin < 2 || isempty(use_nfxx)
    use_nfxx = false;
end

Fs_list = [8000 16000 24000];
if ~exist(root_outdir, 'dir')
    mkdir(root_outdir);
end

results = struct([]);
for i = 1:numel(Fs_list)
    Fs = Fs_list(i);
    outdir = fullfile(root_outdir, sprintf('%dk', round(Fs/1000)));
    stats = gen_fxlms_online_path_id_bittrue_fs_fixed_v2(Fs, outdir, false, use_nfxx);
    results = [results; stats]; %#ok<AGROW>
end

T = struct2table(results);
writetable(T, fullfile(root_outdir, 'sweep_summary.csv'));

figure('Name','Fixed-v2 ANC sweep','Color','w');
subplot(2,2,1);
plot(T.Fs/1000, T.noise_reduction_db, '-o', 'LineWidth', 1.2); grid on;
xlabel('Fs (kHz)'); ylabel('dB'); title('Noise reduction');

subplot(2,2,2);
plot(T.Fs/1000, T.shat_rms_err, '-o', 'LineWidth', 1.2); grid on;
xlabel('Fs (kHz)'); ylabel('RMS err'); title('S-hat error');

subplot(2,2,3);
plot(T.Fs/1000, T.mean_abs_xf, '-o', 'LineWidth', 1.2); grid on;
xlabel('Fs (kHz)'); ylabel('mean |xf|'); title('Filtered-x magnitude');

subplot(2,2,4);
plot(T.Fs/1000, T.sat_dot + T.sat_mul + T.sat_anc, '-o', 'LineWidth', 1.2); grid on;
xlabel('Fs (kHz)'); ylabel('count'); title('Saturation proxy');

save(fullfile(root_outdir, 'sweep_results.mat'), 'results');
end
