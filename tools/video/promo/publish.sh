#!/bin/bash
# Makes the small copy for the web (under 10 MB, the limit of GitHub's editor), and its cover picture with a play button.
#   publish.sh <master.mp4> <folder>
set -euo pipefail
taskpolicy -b ffmpeg -v error -y -threads 2 -i "$1" -vf scale=out_range=tv:out_color_matrix=bt709,format=yuv420p -af volume=-3.2dB -c:v libx264 -preset medium -color_range tv -colorspace bt709 -color_primaries bt709 -color_trc bt709 -crf 25 -maxrate 1750k -bufsize 3500k -c:a aac -b:a 160k -movflags +faststart "$2/promo.mp4"
# Second 7.6: the name and the slogan, with photos still flying.
taskpolicy -b ffmpeg -v error -y -ss 7.6 -i "$1" -frames:v 1 -filter_complex "scale=1280:-1,format=rgb24,geq=\
r='if(lt(hypot(X-640,Y-618),72),if(gt(X,618)*lt(X,674)*lt(abs(Y-618),(674-X)*0.62),20,255),r(X,Y))':\
g='if(lt(hypot(X-640,Y-618),72),if(gt(X,618)*lt(X,674)*lt(abs(Y-618),(674-X)*0.62),20,255),g(X,Y))':\
b='if(lt(hypot(X-640,Y-618),72),if(gt(X,618)*lt(X,674)*lt(abs(Y-618),(674-X)*0.62),20,255),b(X,Y))'" -q:v 3 "$2/promo.jpg"
