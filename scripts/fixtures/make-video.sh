#!/bin/sh
# Rebuild the local, silent five-second PiP test clip using FFmpeg and DejaVu Sans.
set -eu
cd "$(dirname "$0")"
ffmpeg -loglevel error -y -f lavfi -i color=c=0x413375:s=640x360:r=24:d=5 \
  -f lavfi -i color=c=0xadf6dd:s=80x16:r=24:d=5 \
  -filter_complex "overlay=x='112*t':y=248,drawtext=font='DejaVu Sans':text='Kestrel video':fontsize=56:fontcolor=0xadf6dd:x=(w-tw)/2:y=145" \
  -c:v libvpx -threads 1 -b:v 100k -an kestrel.webm
