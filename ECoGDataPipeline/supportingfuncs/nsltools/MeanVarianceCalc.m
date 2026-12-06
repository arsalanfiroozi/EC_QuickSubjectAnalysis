fpath = '~/Documents/matlab/database/TimitAllWav/train/';
d = dir([fpath '*.wav'])
aud = [];
fs = 16000;
for cnt1 = 1:length(d)
    disp(cnt1);
    w = wavread([fpath d(cnt1).name]);
    [~,tmp] = AUDwrapper(w,fs,0,0);
    aud = cat(2,aud,tmp);
end