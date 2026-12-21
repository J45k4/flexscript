# Shared by the two film finishes. Source this with set -euo pipefail.
# Every input is a closed FFV1 section. Decode to a byte stream to avoid
# accumulating rounded Matroska timestamps or inheriting a stale edit list.
function film_read_sections {
    local dir=$1 width=$2 height=$3 frames=$4 length=$5 format=$6 increment=$7
    local start stem file info
    for ((start=0; start<frames; start+=length)); do
        printf -v stem "$format" "$((start/length*increment))"
        file="$dir/negative/$stem.mkv"
        [[ -s "$file" ]] || { echo "Missing camera negative $file" >&2; return 1; }
        info=$(ffprobe -v error -count_packets -select_streams v:0 \
            -show_entries stream=codec_name,width,height,pix_fmt,r_frame_rate,nb_read_packets -of csv=p=0 "$file") || return 1
        [[ "$info" == "ffv1,$width,$height,gbrp16le,24/1,$length" ]] || {
            echo "Invalid section $stem ($info)" >&2; return 1;
        }
        ffmpeg -v error -xerror -nostdin -threads 5 -i "$file" -map 0:v:0 -fps_mode passthrough \
            -pix_fmt rgba64le -f rawvideo - || return 1
    done
}

# These functions take an output directory private to one finish. Never
# publish a partial master or replace playback copies before validation.
function film_write_master {
    local work=$1 width=$2 height=$3 name=$4 track=$5
    # Raw frames carry no color description. Set it on the frames themselves
    # so FFmpeg 9 also passes the primaries and transfer to both encoders.
    ffmpeg -nostdin -v error -xerror -y -f rawvideo -video_size "${width}x$height" \
        -framerate 24 -pixel_format rgba64le -i - -i "$work/$track.wav" \
        -map 0:v:0 -map 1:a:0 -fps_mode passthrough -c:v ffv1 -threads 6 -level 3 -coder 1 -slicecrc 1 \
        -vf setparams=color_primaries=bt709:color_trc=bt709 \
        -pix_fmt gbrp16le -color_range pc -color_primaries bt709 -color_trc bt709 -colorspace rgb \
        -c:a pcm_s24le -metadata title="$name" "$work/$name-master.mkv"
}

function film_deliver {
    local work=$1 dir=$2 width=$3 height=$4 frames=$5 name=$6 track=$7
    local small=iw:ih transform file info codec count
    local -a audio
    echo 'Encoding 10-bit HEVC and H.264 playback copies'
    if (( width>1920 )); then small=1920:-2; fi
    transform="in_range=pc:out_range=tv:out_color_matrix=bt709:flags=lanczos+accurate_rnd+full_chroma_int"
    audio=(-map 0:a:0 -c:a aac -b:a 320k -movflags +faststart -color_range tv -colorspace bt709 -color_trc bt709 -color_primaries bt709)
    ffmpeg -v error -nostdin -xerror -y -threads 4 -i "$work/$name-master.mkv" \
        -map 0:v:0 -vf "scale=iw:ih:$transform,format=yuv420p10le" -fps_mode passthrough -c:v libx265 \
        -x265-params 'log-level=error:pools=6:frame-threads=3:keyint=48' -preset medium -crf 13 -tag:v hvc1 \
        "${audio[@]}" "$work/$name-10bit.mp4" \
        -map 0:v:0 -vf "scale=${small}:${transform},format=yuv420p" -fps_mode passthrough -c:v libx264 -preset slow \
        -threads 4 -g 48 -crf 15 "${audio[@]}" "$work/$name.mp4"
    for file in "$work/$name-master.mkv" "$work/$name-10bit.mp4" "$work/$name.mp4"; do
        info=$(ffprobe -v error -threads 4 -count_frames -select_streams v:0 \
            -show_entries stream=codec_name,width,height,pix_fmt,r_frame_rate,nb_read_frames -of csv=p=0 "$file")
        codec=aac
        case "$file" in
            *-master.mkv) codec=pcm_s24le; [[ "$info" == "ffv1,$width,$height,gbrp16le,24/1,$frames" ]] ;;
            *-10bit.mp4) [[ "$info" == "hevc,$width,$height,yuv420p10le,24/1,$frames" ]] ;;
            *.mp4) [[ "$info" == "h264,"*,"yuv420p,24/1,$frames" ]] ;;
        esac || { echo "Unexpected video format $info in $file" >&2; return 1; }
        info=$(ffprobe -v error -select_streams a:0 -show_entries stream=codec_name,sample_rate,channels -of csv=p=0 "$file")
        [[ "$info" == "$codec,48000,2" ]] || { echo "Unexpected sound format $info in $file" >&2; return 1; }
        if [[ "$codec" == pcm_s24le ]]; then
            # The native RIFF writer emits a 44-byte header with no metadata.
            ffmpeg -v error -xerror -nostdin -i "$file" -map 0:a:0 -f s24le - | cmp - <(tail -c +45 "$work/$track.wav")
            [[ $(stat --format=%s "$work/$track.wav") == $((44+frames*2000*6)) ]]
        else
            # AAC packets contain 1,024 samples and may include final padding.
            count=$(ffmpeg -v error -xerror -nostdin -i "$file" -map 0:a:0 -f s16le - | wc -c)
            (( count >= frames*2000*4 && count < (frames*2000+1024)*4 )) || {
                echo "Unexpected decoded audio length $count in $file" >&2; return 1;
            }
        fi
    done
    mv -f "$work/$track.wav" "$work/$name-master.mkv" "$work/$name-10bit.mp4" "$work/$name.mp4" "$dir/"
    printf 'Finished %s/%s.mp4\n' "$dir" "$name"
}
