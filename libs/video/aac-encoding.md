# Native AAC-LC encoding

Import [aac_encode.flex](aac_encode.flex) for MPEG-4 AAC Low Complexity
packets. For MP4 recording, [pcm.flex](pcm.flex) handles variable-size
chunks, WAV input, priming and the final partial packet for you.

## Packet API

Open one encoder per stream with `video_aac_open(rate,channels,bitrate_bps)`.
The result is a handle, or zero for unsupported parameters or allocation
failure. Mono and stereo are supported at the standard MPEG-4 rates from
7,350 to 96,000 Hz, including 44,100 and 48,000 Hz.

The bitrate is a target for the entire stream in bits per second. Its valid
range is `8000*channels` through `6*rate*channels`. For 48 kHz stereo try
192000 or 256000. Access units vary in size, up to 768 bytes per channel.
The controller can spend extra bits on attacks and dense passages. Short
clips can differ from the target and silence takes only a few bytes.

| Call | Result |
| --- | --- |
| `video_aac_config(e)` | Borrowed AudioSpecificConfig, valid until close |
| `video_aac_config_size(e)` | Two bytes |
| `video_aac_frame(e,pcm)` | One borrowed AAC raw access unit without ADTS headers, or zero on failure |
| `video_aac_size(e)` | Bytes in the last successful packet, zero before the first frame or on error |
| `video_aac_delay(e)` | 1024 samples per channel |
| `video_aac_close(e)` | Release the handle and return zero |

Supply exactly 1024 samples per channel per call, as tightly packed signed
16-bit little-endian PCM. Stereo order is L, R, L, R. The input buffer can
be reused immediately after the call. Consume the packet before the next
call or close. On error, close the handle and discard the incomplete stream.

## Timing

1. Retain the original sample count per channel. Zero-pad any partial final
   block to 1024 samples per channel.
2. Encode every block, then submit **one additional all-zero block**, even
   for an exact multiple of 1024. Close does not emit a packet.
3. Keep the first packet. Decoding it initializes the overlap for the first
   audible samples. Skip the first 1024 decoded samples per channel and
   present exactly the original sample count.

At 48 kHz, a 25-second clip has 1,200,000 samples per channel. It needs
1,172 input blocks and one drain block. After priming, the final packet
contributes 896 samples. Raw AAC carries no edit list, so the caller or
container must preserve this timing.

## Implementation and checks

The frame path does no allocation or file I/O. It uses the decoder's
binary64 DCT-IV, band offsets, inverse quantization values and canonical
Huffman tables. Window switching, grouped short transforms, temporal
noise shaping and per-band mid/side coding precede a search over gains
and codebook sections. The emitter checks the final byte count against
the bit allocation for each packet.

Run the standalone checks from the repository root.

```sh
out=build/video/audio-dev
mkdir -p "$out"
build/video/rdna/flexscript tests/video/aac_encode.flex -o "$out/aac_encode"
"$out/aac_encode"
python3 tests/video/aac_encode.py "$out"
```

The native test checks the bit writer and decoder directly. The Python
test wraps the same packets in ADTS for independent FFmpeg decoding and
ffprobe identification. Pass `--wav path/to/input.wav` to also measure
bitrate and waveform SNR on an existing 16-bit or 24-bit PCM WAV. For
24-bit input the reference is the rounded, saturated 16-bit encoder input.
