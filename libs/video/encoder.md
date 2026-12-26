# Video encoder backends

Pick a picture encoder for each recording. The [export session](export.md)
owns audio, timestamps, MP4, Annex B, IVF, streaming, replay and atomic file
publication. The backend owns codec headers, picture encoding and device
resources. Two recordings can use different backends in the same process.

| Backend | Device argument | Codecs | Inputs |
| --- | --- | --- | --- |
| [`video_encoder_cpu()`](encoder_cpu.flex) | `0` | AVC Baseline, AVC High, HEVC Main, AV1 Main | RGBA8, YUV420p8 |
| [`video_encoder_cpu()`](hdr10.md) | `0` | HEVC Main 10 HDR10 | YUV420p10le |
| [`video_encoder_rdna()`](rdna_export.flex) | Kernel directory with HSA already open | AVC Baseline | RGBA8, YUV420p8, HSA RGBA8 surfaces |
| [`video_encoder_vcn()`](vcn.md) | Handle from `video_vcn_open(node,dir)` | AVC Baseline, AVC High, HEVC Main, AV1 Main | RGBA8, YUV420p8, optional HSA RGBA8 surfaces |
| [`video_encoder_vcn()`](vcn.md) | Same device, with P010 support | HEVC Main 10 HDR10 | YUV420p10le, optional HSA linear Q12 surfaces |

RDNA uses compute kernels on gfx1201. VCN uses the dedicated AMD video
engine via VA-API. Other drivers can use the callback contract below.
The CPU import graph has no dependency on a GPU runtime.

## Choose a backend

`video_export_create(...)` selects the CPU. Use
`video_export_open(backend,device,codec,w,h,rate,scale,interval,frames,qp,bframes)`
to pass a driver explicitly. Zero means setup failed. The export never switches
encoders after submission starts. An application can try another driver
before opening the output.

```flex
import "libs/video.flex";

fn save_picture(backend,device,path,rgba,w,h) {
    let caps=video_encoder_caps(backend,device,VIDEO_AVC);
    if !(caps&VIDEO_CAP_RGBA) {return 0;}
    let x=video_export_open(backend,device,VIDEO_AVC,w,h,60,1,60,1,22,0);
    if !x || !video_export_file(x,path,0) || !video_export_frame(x,rgba) {
        return video_export_abort(x);
    }
    return video_export_close(x);
}
```

Pass `video_encoder_cpu(),0` or import [rdna_export.flex](rdna_export.flex)
and pass `video_encoder_rdna(),dir`. Keep the device alive until the export
has closed. The capability query checks the codec and device. Opening also
checks dimensions, timing, actual kernel files and resource allocation.

For a live session, `video_export_backend(x)` returns a borrowed name such as
`"rdna"`, `video_export_caps(x)` returns the capability mask, and
`video_export_surface_type(x)` identifies the device memory contract. Check
the surface type before handing a target to a renderer. A handle from a
different device or memory domain may look like an ordinary address.

| Capability | What the application can do |
| --- | --- |
| `VIDEO_CAP_RGBA` | Submit tightly packed host RGBA8 |
| `VIDEO_CAP_YUV` | Submit host Y, Cb, Cr planes in limited-range BT.709 4:2:0 |
| `VIDEO_CAP_YUV10` | Submit host 10-bit 4:2:0 in little-endian 16-bit words through `video_export_yuv10` |
| `VIDEO_CAP_SURFACE` | Submit a backend-specific surface with `video_export_surface` or its queued counterpart |
| `VIDEO_CAP_TARGET` | Borrow a render target with `video_async_target` or `video_async_target_wait` |
| `VIDEO_CAP_ASYNC` | Create a bounded [recording queue](async.md) |
| `VIDEO_CAP_BFRAMES` | Request B pictures and reordered output |
| `VIDEO_CAP_THREADS` | Apply a CPU thread limit |
| `VIDEO_CAP_DRIVER_BITRATE` | Send bitrate changes to the driver. Other drivers use the shared QP controller |

## Implement a driver

Import [encoder.flex](encoder.flex). Expose a six-word Flexscript function
through `native_callback`. A caller supplies the callback directly, with no
global registration. This is the native Linux x86-64 callback interface.
Only use trusted, compiled callback addresses. The compiler can emit
different trampolines for the same function, so identify a session by name.

Here is a complete synchronous driver using the existing packet encoder.
It accepts RGBA and sends one packet per call. A hardware implementation
can replace the handle, configuration and packet calls independently.

```flex
import "libs/video/encoder.flex";
import "libs/video/avc_encode.flex";

fn example_driver(s,op,p,kind,pts,qp) {
    if op==VIDEO_ENC_CAPS {
        if kind==VIDEO_AVC {return VIDEO_CAP_RGBA;}
        return 0;
    }
    if op==VIDEO_ENC_OPEN {
        let e=video_h264_open(video_encoder_width(s),video_encoder_height(s),
                              video_encoder_rate(s),video_encoder_scale(s),
                              video_encoder_interval(s),video_encoder_qp(s));
        if !e || !video_encoder_bind(s,"example",e,video_h264_config(e),
                                     video_h264_config_size(e),0,0) {
            return video_h264_close(e);
        }
        return 1;
    }
    let e=video_encoder_context(s);
    if op==VIDEO_ENC_SUBMIT {
        if !video_h264_qp(e,qp) {return 0;}
        let packet=video_h264_frame(e,p);
        return video_encoder_packet(s,packet,video_h264_size(e),video_h264_is_key(e),pts);
    }
    if op==VIDEO_ENC_CLOSE {return video_h264_close(e);}
    return op==VIDEO_ENC_FINISH;
}
fn example_encoder() {return native_callback(example_driver);}
```

### Session lifetime

The callback is `driver(s,op,a,b,c,d)`. Unused arguments are zero.
The operations below use the `VIDEO_ENC_` prefix.

1. `CAPS(device,codec)` runs with `s=0`. Return a mask with at least one
   input type, or zero for unsupported configurations. A target requires
   both surface input and async support.
2. `OPEN(device)` runs on the owner thread. Read the request with
   `video_encoder_codec`, `video_encoder_width`, `video_encoder_height`,
   `video_encoder_rate`, `video_encoder_scale`, `video_encoder_interval`,
   `video_encoder_qp` and `video_encoder_bframes`. Reject unsupported settings.
   Call `video_encoder_bind(s,name,context,config,length,lead,surface_type)`
   and return 1. Supply a positive context, a stable name, and a complete
   avcC or hvcC record with four-byte NAL lengths, or av1C including a
   sequence OBU. HEVC Main 10 must signal [HDR10](hdr10.md) in the SPS.
   Keep these valid until
   close. The mux copies and validates the headers before opening a sink.
   External parameter sets are preserved in recordings and replays.
3. `THREADS(limit)` and `BITRATE(bps)` are called only for advertised
   capabilities. Return 1 to accept a setting. A driver controlling bitrate
   receives QP `-1` after the first successful bitrate request.
4. `CLOSE()` runs exactly once after a successful bind, including on setup
   failure, submission error or abort. Release driver state here. Free
   anything allocated before a failed bind in the open function itself.

### Pictures and delayed output

- `SUBMIT(input,kind,pts,qp)` gets one display-order input. Kinds are
  `VIDEO_INPUT_RGBA`, `VIDEO_INPUT_YUV`, `VIDEO_INPUT_YUV10` and `VIDEO_INPUT_SURFACE`.
  Return 1 on acceptance. To produce a packet immediately, return
  `video_encoder_packet(s,data,bytes,key,pts)` directly.
- When pictures are outstanding, `RECEIVE(next_dts)` returns a packet
  using the same helper, zero when more input is needed, or `-1` on error.
  The export consumes packets in decode order and calls again while
  pictures remain outstanding. Packet storage must stay readable until
  the next encoding call. Send one complete access unit per packet, with
  each NAL preceded by a four-byte big-endian length. Supply static parameter
  sets in the configuration. The Annex B writer repeats them at each IDR,
  after any leading access unit delimiter. Set `key=1` only on an IDR.
  For AV1, supply [one temporal unit](av1-encoding.md) per call with a
  matching sequence header at every shown key picture and no delimiter.
- Finish reading the borrowed input before returning an immediate packet
  or returning from the first receive, including when delaying output. Make
  a private copy if the encoder will keep reading it. A failed submit must
  release the input itself. This lets the worker encode audio between
  dispatch and completion.
- `FINISH()` ends input. Return 1 on success. Subsequent receives must
  deliver every remaining packet. A failed operation or incomplete drain
  prevents publication. Abort goes straight to cleanup.
- PTS and DTS count pictures from zero. Give the mux the maximum value of
  `DTS - PTS` as `lead` at bind time, zero for display-order packets.
  The mux supports a decode lead of up to 16. The shared bitrate controller
  retains the most recent 16 input QPs. Drivers with longer lookahead
  should own rate control.

### Queues and surfaces

`QUEUE(capacity)` prepares worker resources on the owner thread. Return 1
on success. The default worker is a native Flexscript thread. If the driver
needs libc thread-local storage, call `video_encoder_worker(s,create,join)`
during preparation with the two pthread function addresses. `UNQUEUE()`
runs after the worker joins, or to unwind any attempted preparation that
failed. Release slot resources then. The session can continue synchronously
and must retain delayed output until finish.

The producer can call the following operations while the worker is encoding.
Keep producer-owned resources separate from worker scratch memory.

- `TARGET(slot,capacity)` returns a positive, writable handle. Repeated
  queries return the same handle until the producer submits a picture or
  closes the queue. Complete any render writes before submission.
- `SURFACE(input,bytes,slot,capacity)` validates an input and returns the
  handle for `SUBMIT`. Slot `-1` means synchronous use. For queued input
  stage a copy or acquire ownership before returning. A submitted target
  can pass through directly. Reject incompatible sizes, stale slots and
  partial overlaps. Return zero on error.
- Use surface type zero for host-only drivers. [HSA surface types](hsa_surface.flex)
  include `VIDEO_SURFACE_HSA_RGBA8` for packed RGBA8 and
  `VIDEO_SURFACE_HSA_SCENE` for linear Rec.709 RGB in the low three
  unsigned Q12 lanes of an eight-byte pixel. Give other layouts or
  memory domains their own positive type and document how to interpret the
  handle and byte count. The generic queue performs no device address
  arithmetic. A surface-only queue stores one word per picture.

See the [independent test driver](../../tests/video/encoder.flex) for
opaque handles, delayed HEVC packets, replay and failure injection.
[Hardware checks](../../tests/video/rdna_export.flex) exercise the
[RDNA driver](rdna_export.flex) with direct rendering and copied inputs.
