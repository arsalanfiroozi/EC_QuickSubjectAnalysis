%Multilinear analysis
function An=unfold (A,n)
%An=unfold (A,n)
% tic;
An=[];
if ndims(A)<n
    An=A;
elseif ndims(A)==4
    N=size(A,4);
else
    N=1;
end
for j=1:N
    if N>1 
        At=A(:,:,:,j);
    else
        At=A;
    end
    for i=1:size(At,rem(n,3)+1)
        if n==1
            u=squeeze(At(:,i,:));
            if size(At,1)==1
                u=u';
            end
        elseif n==2
            u=squeeze(At(:,:,i))';
        elseif n==3
            u=squeeze(At(i,:,:))';
            if size(At,2)==1
                u=u';
            end
        end
        An=[An u];
    end
end
% toc;