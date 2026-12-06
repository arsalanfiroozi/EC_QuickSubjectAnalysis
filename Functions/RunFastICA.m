function ica = RunFastICA(X, ncomp, maxfit, seed)
% ica = RunFastICA(X, ncomp, maxfit, seed)
%
% FastICA (symmetric, tanh contrast) after PCA whitening. Uses only base MATLAB.
%
% Inputs:
%   X       [channels x samples] data (single or double)
%   ncomp   number of components to keep (PCA reduction before ICA; default 30)
%   maxfit  max number of samples used to fit the unmixing matrix; a random
%           subset is drawn if X is longer (default 200000). ICA ignores time
%           order, so a subset gives the same solution much faster.
%   seed    random seed, for reproducible components (default 0)
%
% Output struct:
%   ica.S        [ncomp x samples] component time courses (unit variance), single
%   ica.A        [channels x ncomp] mixing matrix: column i = channel weights
%                of component i (X ~ A*S + mean)
%   ica.W        [ncomp x channels] unmixing matrix (S = W*(X - mean))
%   ica.mu       [channels x 1] channel means removed before ICA
%   ica.varexp   [1 x ncomp] fraction of data variance carried by each component
%   ica.kurt     [1 x ncomp] excess kurtosis (blinks / spiky artifacts are high)
%   ica.order    components sorted by varexp, largest first
%   ica.converged, ica.iterations

if ~exist('ncomp', 'var') || isempty(ncomp), ncomp = 30; end
if ~exist('maxfit', 'var') || isempty(maxfit), maxfit = 200000; end
if ~exist('seed', 'var') || isempty(seed), seed = 0; end

[nch, T] = size(X);
rng(seed);

% Channel means and covariance (in double, chunked to limit memory)
mu = zeros(nch, 1);
chunk = 100000;
for s = 1:chunk:T
    e = min(s + chunk - 1, T);
    mu = mu + sum(double(X(:, s:e)), 2);
end
mu = mu / T;

C = zeros(nch);
for s = 1:chunk:T
    e = min(s + chunk - 1, T);
    xc = double(X(:, s:e)) - mu;
    C = C + xc * xc';
end
C = C / (T - 1);
totalvar = trace(C);

% PCA whitening, keeping the ncomp largest (non-degenerate) components
[E, D] = eig((C + C') / 2);
[d, idx] = sort(diag(D), 'descend');
E = E(:, idx);
rankC = sum(d > max(d) * 1e-10);
ncomp = min([ncomp, rankC, nch]);
E = E(:, 1:ncomp);
d = d(1:ncomp);
whiten = diag(1 ./ sqrt(d)) * E';      % ncomp x nch
dewhiten = E * diag(sqrt(d));          % nch x ncomp

% Fitting subset
if T > maxfit
    fitidx = sort(randperm(T, maxfit));
else
    fitidx = 1:T;
end
Z = whiten * (double(X(:, fitidx)) - mu);   % ncomp x nfit
nfit = size(Z, 2);

% Symmetric FastICA with g = tanh. A row counts as non-Gaussian if its
% negentropy term is well above what a Gaussian row gives by chance.
EG = 0.3746;                          % E[log cosh(v)] for v ~ N(0,1)
VG = 0.1897;                          % var[log cosh(v)] for v ~ N(0,1)
gaussthr = 20 * VG / nfit;            % negentropy term of a Gaussian row is ~ chi2(1)*VG/nfit
tol = 1e-6;                           % 1-|cos(angle)| of each row between iterations

% Stage 1: all components together (stops early if everything converges)
B = orth(randn(ncomp));
[B, converged, it1] = fastica_sym(B, Z, 200, tol);

% Stage 2: only the non-Gaussian components, until they converge. The
% Gaussian ones would keep rotating and nudging them through the
% decorrelation step; they are filled in afterwards as the orthogonal
% complement (any rotation of pure noise is as good as another).
it2 = 0;
if ~converged
    nongauss = (mean(log(cosh(B * Z)), 2) - EG).^2 > gaussthr;
    Bng = B(nongauss, :);
    if ~isempty(Bng)
        [Bng, converged, it2] = fastica_sym(Bng, Z, 1000, tol);
    else
        converged = true;
    end
    B = [Bng; null(Bng)'];
end
it = it1 + it2;
if ~converged
    warning('RunFastICA:noConvergence', 'FastICA did not converge (%d iterations).', it);
end

W = B * whiten;          % ncomp x nch
A = dewhiten * B';       % nch x ncomp

% Component time courses for all samples (chunked)
S = zeros(ncomp, T, 'single');
for s = 1:chunk:T
    e = min(s + chunk - 1, T);
    S(:, s:e) = single(W * (double(X(:, s:e)) - mu));
end

% Variance carried by each component and excess kurtosis
sv = var(double(S), 0, 2)';
varexp = sum(A.^2, 1) .* sv / totalvar;
kurt = zeros(1, ncomp);
for i = 1:ncomp
    z = double(S(i, :));
    z = (z - mean(z)) / std(z);
    kurt(i) = mean(z.^4) - 3;
end
[~, order] = sort(varexp, 'descend');

ica = struct('S', S, 'A', A, 'W', W, 'mu', mu, 'varexp', varexp, 'kurt', kurt, ...
    'order', order, 'converged', converged, 'iterations', it);
end

function [B, converged, it] = fastica_sym(B, Z, maxiter, tol)
% Symmetric FastICA fixed-point iterations (g = tanh) on the rows of B
% (orthonormal rows, k x ncomp) for whitened data Z (ncomp x samples).
nfit = size(Z, 2);
converged = false;
for it = 1:maxiter
    G = tanh(B * Z);
    Bnew = (G * Z') / nfit - diag(mean(1 - G.^2, 2)) * B;
    [U, ~, V] = svd(Bnew, 'econ');    % symmetric decorrelation: (BB')^(-1/2) B
    Bnew = U * V';
    rowchange = 1 - abs(sum(Bnew .* B, 2));
    B = Bnew;
    if all(rowchange < tol)
        converged = true;
        return
    end
end
end
