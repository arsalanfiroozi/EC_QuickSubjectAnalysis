function C=tmul (A, U, n);
% Currently 3dim * 2dim

An=unfold(A,n);
% An=prestd(An);
B=U*An;
C=fold(B,A,n);
