function [U,Landa]=tsvd(A)
% [U, Landa]=tsvd(A)
% Tensor singular value decomposition 
% U: singular vectors of subspaces of tensor A
% Landa: Singular values of subspaces of tensor A
% A: Tensor

% Nima Mesgarani (mnima@glue.umd.edu), NSL, UMD
% v1.00: 01-Feb-2004
% v1.10: 08-Aug-2004

for cnt=1:length(size(A))
    An=unfoldn(A,cnt);
    [U{cnt} Landa{cnt} junk]=svd(An*An');
end