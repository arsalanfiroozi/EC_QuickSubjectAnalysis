function An=unfoldn (A,n)
% An=unfoldn (A,n)
% unfoldn: Tensor unfolding along 'n'th dimension.
% A: input tensor
% n: unfolding dimension

% Nima Mesgarani (mnima@glue.umd.edu), NSL, UMD
% v1.00: 01-Feb-2004
% v1.10: 08-Aug-2004

if length(size(A))<n error('Invalid dimension');end
temp=shiftdim(A,n-1);
An=temp(:,:);