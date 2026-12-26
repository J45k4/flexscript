# Bounded MP4 recording

One producer submits frames while a worker encodes and writes them in
order. Use [an export session](export.md) for all codecs and live sound
or the compact video-only [MP4 writer](mp4_encode.flex) for Baseline AVC.
Configure encoder threads before handing off the writer.

## Export sessions

```flex
import "libs/video.flex";

fn save_queue(path,wav,w,h,frames,count) {
    let x=video_export_create(VIDEO_HIGH,w,h,24,1,48,count,21,2);
    if !x || !video_export_wav(x,wav,192000) || !video_export_file(x,path,0) {
        return video_export_abort(x);
    }
    let a=video_export_queue(x,3);
    if !a {return video_export_abort(x);}
    let i=0;
    while i<count {
        if video_async_frame_wait(a,frames+i*w*h*4)!=1 {
            video_async_abort(a);return video_export_abort(x);
        }
        i=i+1;
    }
    if !video_async_close(a) {return video_export_abort(x);}
    return video_export_close(x);
}
```

`video_export_queue(x,capacity)` borrows the export until the producer
joins the worker. A WAV advances with the video clock. For a live game
mixer see [queued PCM](export.md#supplying-live-pcm). Flush before
changing the bitrate target or saving a replay. Close the queue before
finishing the export. An error or abort on the queue also invalidates the
export. A second queue or synchronous submission while borrowed fails.

Choose an [encoder backend](encoder.md) with `VIDEO_CAP_SURFACE` to use
`video_async_surface` or `video_async_surface_wait`. A driver with
`VIDEO_CAP_TARGET` can also lend the renderer a writable slot. Match
`video_export_surface_type(x)` to the renderer's memory domain first.
The [RDNA encoder](rdna-encode.md) and [VCN driver](vcn.md) use a separate
ROCr queue and a system thread with its own driver state so the renderer can keep
using its original queue. GPU slots are allocated on the first surface
submission or target request, using another `4*w*h*capacity` bytes of VRAM
for RGBA8 or `8*w*h*capacity` for [linear Q12](hdr10.md).
For [direct rendering](rdna-encode.md#recording-from-a-game), call
`video_async_target(a)` or `video_async_target_wait(a)` to borrow the next
device slot. Submit that address with `video_async_surface` to hand
it to the worker without copying. A target request alone leaves the
timeline unchanged. A nonblocking request on a full queue counts as a
full return, even if the caller retries later.

## Compact MP4 writer

```flex
import "libs/video/async.flex";

fn save_rgba(path,w,h,frames,count) {
    let movie=video_mp4_open(path,w,h,24,1,48,count,21);
    if !movie {return 0;}
    let a=video_async_open(movie,3);
    if !a {return video_mp4_abort(movie);}
    let i=0;
    while i<count {
        if video_async_frame_wait(a,frames+i*w*h*4)!=1 {return video_async_abort(a);}
        i=i+1;
    }
    return video_async_close(a);
}
```

For live capture, wrap a `video_mp4_record` handle and use
`video_async_frame(a,rgba)` or `video_async_yuv(a,yuv)`. Check the exact result.

| Result | Meaning |
| --- | --- |
| `1` | The queue owns a copy. The producer can reuse or release the source immediately. |
| `0` | All slots are busy. Retry or skip this input. No frame or timestamp is added. |
| `-1` | Fatal error. Finish with abort or close. The destination will stay unchanged. |

`video_async_frame_wait` and `video_async_yuv_wait` wait for space and return
`1` or `-1`. Both formats can share a queue. Pass tightly packed top-down RGBA8
or limited-range BT.709 YUV420p8 in Y, Cb, Cr order. A mapped GPU buffer must
be synchronized and CPU-readable throughout these host input calls.
The worker reads only its own copy.

On an export advertising `VIDEO_CAP_YUV10`, use `video_async_yuv10(a,p)`
or `video_async_yuv10_wait(a,p)` for the [Main 10](hdr10.md) path. Each
slot holds a copy of the `3*w*h` source bytes, aligned to eight bytes.
Submitting an incompatible pixel format fails the recording.

- `video_async_open(movie,capacity)` takes exclusive ownership on success.
  Zero leaves the movie with the caller. Capacity is 1–64 including the
  in-flight frame. The queue reserves `4*w*h*capacity` bytes for pixels,
  capped at 512 MiB, plus a 256-byte header and the native thread resources.
- Use `video_async_width(a)` and `video_async_height(a)` for the exact
  dimensions of the input and any borrowed render target.
- The producer can read `video_async_accepted(a)`, `video_async_written(a)`,
  `video_async_pending(a)` and `video_async_dropped(a)`. Pending is accepted
  minus successfully written. Dropped counts every full return, including
  retries. These counters exclude any synchronous prefix.
- `video_async_failed(a)` reports a sticky failure, including a null source,
  movie frame limit overrun or worker error. `video_async_flush(a)` waits for
  all accepted frames and returns 1 on success. It leaves the movie open.
- Call `video_async_close(a)` or `video_async_abort(a)` exactly once from the
  producer. Close drains, joins and returns 1 only when publication succeeds.
  Abort discards the backlog, waits for any active call and returns 0. Both
  release the handle. An empty recording or incomplete fixed-length movie fails.

For a custom CPU sink use
`video_async_open_callback(w,h,capacity,native_callback(consume),ctx)`.
`consume(ctx,pixels,planar,index,w,h)` receives a borrowed frame and must
return 1 before the slot can be reused. `planar` is 0 for RGBA and 1 for YUV.
Indices start at zero and the queue accepts up to 268,435,455 frames.
The caller owns `ctx` through close or abort and handles finalization.
Use [worker-safe Flexscript](../thread/README.md) and raw syscalls. The
callback must return without calling back into the queue or waiting for the
producer. Abort cannot interrupt an active callback or undo its side effects.
